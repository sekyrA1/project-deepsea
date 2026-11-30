@tool
class_name FPIKAnimationClip
extends Resource
## Clipe de animacao de 1a pessoa baseado em alvos IK (salvo como .tres).
## Contem keyframes ordenados no tempo, curvas de easing, mascara de membros,
## modo aditivo, tempos de blend in/out e marcadores de eventos (ex: hit_frame, sfx).

enum EasingType {
	LINEAR = 0,
	EASE_IN = 1,
	EASE_OUT = 2,
	EASE_IN_OUT = 3,
	BACK_OUT = 4,
	BOUNCE_OUT = 5,
	STEP = 6,
}

@export var clip_name: String = "Nova Animacao FP"
@export_range(0.1, 30.0, 0.05) var duration_sec: float = 1.0
@export_range(12, 120, 1) var fps: int = 30
@export var loop: bool = false
@export_range(0.0, 2.0, 0.02) var default_blend_in: float = 0.14
@export_range(0.0, 2.0, 0.02) var default_blend_out: float = 0.16
@export var is_additive: bool = false
@export_flags("Right Arm", "Left Arm", "Right Fingers", "Left Fingers", "Item", "Camera")
var limb_mask: int = FPIKPoseState.MASK_ALL

## Array de Dictionary: { "time": float, "easing": int, "pose": Dictionary (FPIKPoseState.to_dict()) }
@export var keyframes: Array[Dictionary] = []

## Array de Dictionary: { "time": float, "event_name": StringName, "payload": String }
@export var events: Array[Dictionary] = []


static func evaluate_easing(t: float, easing: int) -> float:
	var u: float = clampf(t, 0.0, 1.0)
	match easing:
		EasingType.LINEAR:
			return u
		EasingType.EASE_IN:
			return u * u * u
		EasingType.EASE_OUT:
			var inv: float = 1.0 - u
			return 1.0 - inv * inv * inv
		EasingType.EASE_IN_OUT:
			if u < 0.5:
				return 4.0 * u * u * u
			var f: float = -2.0 * u + 2.0
			return 1.0 - (f * f * f) * 0.5
		EasingType.BACK_OUT:
			var c1: float = 1.70158
			var c3: float = c1 + 1.0
			return 1.0 + c3 * pow(u - 1.0, 3.0) + c1 * pow(u - 1.0, 2.0)
		EasingType.BOUNCE_OUT:
			var n1: float = 7.5625
			var d1: float = 2.75
			if u < 1.0 / d1:
				return n1 * u * u
			elif u < 2.0 / d1:
				var x: float = u - 1.5 / d1
				return n1 * x * x + 0.75
			elif u < 2.5 / d1:
				var x2: float = u - 2.25 / d1
				return n1 * x2 * x2 + 0.9375
			else:
				var x3: float = u - 2.625 / d1
				return n1 * x3 * x3 + 0.984375
		EasingType.STEP:
			return 0.0 if u < 1.0 else 1.0
		_:
			return u


func sort_tracks() -> void:
	keyframes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("time", 0.0)) < float(b.get("time", 0.0))
	)
	events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("time", 0.0)) < float(b.get("time", 0.0))
	)


func insert_or_update_keyframe(time_sec: float, pose: FPIKPoseState, easing: int = EasingType.EASE_IN_OUT, eps: float = 0.015) -> int:
	var clamped_t: float = clampf(time_sec, 0.0, maxf(duration_sec, 0.05))
	for i: int in range(keyframes.size()):
		if absf(float(keyframes[i].get("time", -999.0)) - clamped_t) <= eps:
			keyframes[i]["time"] = clamped_t
			keyframes[i]["easing"] = easing
			keyframes[i]["pose"] = pose.to_dict()
			emit_changed()
			return i
	keyframes.append({
		"time": clamped_t,
		"easing": easing,
		"pose": pose.to_dict(),
	})
	sort_tracks()
	emit_changed()
	return find_keyframe_near(clamped_t, eps)


func remove_keyframe_index(idx: int) -> void:
	if idx >= 0 and idx < keyframes.size():
		keyframes.remove_at(idx)
		emit_changed()


func find_keyframe_near(time_sec: float, eps: float = 0.025) -> int:
	var best_idx: int = -1
	var best_d: float = eps
	for i: int in range(keyframes.size()):
		var d: float = absf(float(keyframes[i].get("time", -999.0)) - time_sec)
		if d <= best_d:
			best_d = d
			best_idx = i
	return best_idx


func add_event(time_sec: float, event_name: StringName, payload: String = "") -> void:
	events.append({
		"time": clampf(time_sec, 0.0, maxf(duration_sec, 0.05)),
		"event_name": event_name,
		"payload": payload,
	})
	sort_tracks()
	emit_changed()


func remove_event_index(idx: int) -> void:
	if idx >= 0 and idx < events.size():
		events.remove_at(idx)
		emit_changed()


func sample(time_sec: float) -> FPIKPoseState:
	if keyframes.is_empty():
		return FPIKPoseState.create_default_idle()
	var dur: float = maxf(duration_sec, 0.001)
	var t: float = fposmod(time_sec, dur) if loop else clampf(time_sec, 0.0, dur)

	if keyframes.size() == 1:
		return FPIKPoseState.from_dict(keyframes[0].get("pose", {}) as Dictionary)

	var first_t: float = float(keyframes[0].get("time", 0.0))
	var last_idx: int = keyframes.size() - 1
	var last_t: float = float(keyframes[last_idx].get("time", dur))

	if t <= first_t:
		return FPIKPoseState.from_dict(keyframes[0].get("pose", {}) as Dictionary)
	if t >= last_t:
		if loop and dur > last_t + 0.0001:
			var span_wrap: float = (dur - last_t) + first_t
			var u_wrap: float = clampf((t - last_t) / maxf(span_wrap, 0.0001), 0.0, 1.0)
			var e_wrap: float = evaluate_easing(u_wrap, int(keyframes[last_idx].get("easing", EasingType.EASE_IN_OUT)))
			var pa_w: FPIKPoseState = FPIKPoseState.from_dict(keyframes[last_idx].get("pose", {}) as Dictionary)
			var pb_w: FPIKPoseState = FPIKPoseState.from_dict(keyframes[0].get("pose", {}) as Dictionary)
			return pa_w.lerp_to(pb_w, e_wrap)
		return FPIKPoseState.from_dict(keyframes[last_idx].get("pose", {}) as Dictionary)

	for i: int in range(keyframes.size() - 1):
		var ta: float = float(keyframes[i].get("time", 0.0))
		var tb: float = float(keyframes[i + 1].get("time", dur))
		if t >= ta and t <= tb:
			var span: float = maxf(tb - ta, 0.0001)
			var u: float = clampf((t - ta) / span, 0.0, 1.0)
			var easing: int = int(keyframes[i].get("easing", EasingType.EASE_IN_OUT))
			var eased: float = evaluate_easing(u, easing)
			var pa: FPIKPoseState = FPIKPoseState.from_dict(keyframes[i].get("pose", {}) as Dictionary)
			var pb: FPIKPoseState = FPIKPoseState.from_dict(keyframes[i + 1].get("pose", {}) as Dictionary)
			return pa.lerp_to(pb, eased)

	return FPIKPoseState.from_dict(keyframes[last_idx].get("pose", {}) as Dictionary)


func collect_events_between(prev_time: float, next_time: float, wrapped: bool = false) -> Array[Dictionary]:
	var fired: Array[Dictionary] = []
	if events.is_empty():
		return fired
	for ev in events:
		var et: float = float(ev.get("time", -1.0))
		if wrapped:
			if et > prev_time or et <= next_time:
				fired.append(ev)
		else:
			if et > prev_time and et <= next_time:
				fired.append(ev)
			elif prev_time == 0.0 and et == 0.0 and next_time > 0.0:
				fired.append(ev)
	return fired
