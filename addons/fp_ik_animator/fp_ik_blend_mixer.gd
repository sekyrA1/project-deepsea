@tool
class_name FPIKBlendMixer
extends RefCounted
## Mixer de animacoes FP IK em tempo real com crossfade suave, camadas aditivas,
## mascaras por membro e disparo de eventos da timeline.

signal animation_event(event_name: StringName, payload: String, clip: FPIKAnimationClip)

class LayerSlot extends RefCounted:
	var layer_name: StringName = &"base"
	var clip: FPIKAnimationClip = null
	var time: float = 0.0
	var speed: float = 1.0
	var weight: float = 0.0
	var target_weight: float = 1.0
	var blend_in: float = 0.14
	var blend_out: float = 0.16
	var is_additive: bool = false
	var limb_mask: int = FPIKPoseState.MASK_ALL
	var stopping: bool = false
	var finished: bool = false
	var priority: int = 0

var _layers: Array[LayerSlot] = []
var _last_pose: FPIKPoseState = FPIKPoseState.create_default_idle()


func has_active_layers() -> bool:
	return not _layers.is_empty()


func get_active_layer_count() -> int:
	return _layers.size()


func get_total_influence() -> float:
	var best: float = 0.0
	for slot in _layers:
		best = maxf(best, slot.weight)
	return clampf(best, 0.0, 1.0)


func play_clip(
	clip: FPIKAnimationClip,
	layer_name: StringName = &"action",
	blend_in_override: float = -1.0,
	limb_mask_override: int = -1,
	additive_override: int = -1,
	speed: float = 1.0,
	priority: int = 10
) -> void:
	if clip == null:
		return
	var b_in: float = blend_in_override if blend_in_override >= 0.0 else clip.default_blend_in
	var mask: int = limb_mask_override if limb_mask_override >= 0 else clip.limb_mask
	var add_flag: bool = clip.is_additive if additive_override < 0 else (additive_override != 0)

	# Inicia fade-out de slots existentes na mesma camada para crossfade suave
	for existing in _layers:
		if existing.layer_name == layer_name and not existing.stopping:
			existing.stopping = true
			existing.target_weight = 0.0
			existing.blend_out = maxf(0.02, b_in if b_in > 0.0 else existing.blend_out)

	var slot := LayerSlot.new()
	slot.layer_name = layer_name
	slot.clip = clip
	slot.time = 0.0
	slot.speed = maxf(0.05, speed)
	slot.blend_in = maxf(0.0, b_in)
	slot.blend_out = maxf(0.0, clip.default_blend_out)
	slot.weight = 1.0 if slot.blend_in <= 0.001 else 0.0
	slot.target_weight = 1.0
	slot.is_additive = add_flag
	slot.limb_mask = mask
	slot.priority = priority
	_layers.append(slot)
	_layers.sort_custom(func(a: LayerSlot, b: LayerSlot) -> bool:
		return a.priority < b.priority
	)


func stop_layer(layer_name: StringName, blend_out_override: float = -1.0) -> void:
	for slot in _layers:
		if slot.layer_name == layer_name:
			slot.stopping = true
			slot.target_weight = 0.0
			if blend_out_override >= 0.0:
				slot.blend_out = blend_out_override


func clear_all() -> void:
	_layers.clear()


func step(delta: float, base_pose: FPIKPoseState) -> FPIKPoseState:
	var result: FPIKPoseState = base_pose.clone() if base_pose != null else FPIKPoseState.create_default_idle()
	if _layers.is_empty():
		_last_pose = result
		return result

	var remaining: Array[LayerSlot] = []
	for slot in _layers:
		if slot.clip == null:
			continue
		var dur: float = maxf(slot.clip.duration_sec, 0.01)
		var prev_t: float = slot.time
		var raw_next: float = slot.time + delta * slot.speed
		var wrapped: bool = false

		if slot.clip.loop:
			if raw_next >= dur:
				wrapped = true
			slot.time = fposmod(raw_next, dur)
		else:
			slot.time = minf(raw_next, dur)
			if not slot.stopping and slot.time >= maxf(0.0, dur - slot.blend_out):
				slot.stopping = true
				slot.target_weight = 0.0

		# Dispara eventos cruzados neste step
		var evs: Array[Dictionary] = slot.clip.collect_events_between(prev_t, slot.time, wrapped)
		for ev in evs:
			animation_event.emit(ev.get("event_name", &"") as StringName, String(ev.get("payload", "")), slot.clip)

		# Atualiza peso de blend in/out
		if slot.stopping:
			var step_out: float = (delta / maxf(slot.blend_out, 0.001)) if slot.blend_out > 0.001 else 1.0
			slot.weight = maxf(0.0, slot.weight - step_out)
			if slot.weight <= 0.001:
				slot.finished = true
		else:
			var step_in: float = (delta / maxf(slot.blend_in, 0.001)) if slot.blend_in > 0.001 else 1.0
			slot.weight = minf(slot.target_weight, slot.weight + step_in)

		if not slot.finished and slot.weight > 0.0005:
			var sampled: FPIKPoseState = slot.clip.sample(slot.time)
			if slot.is_additive:
				var ref_pose: FPIKPoseState = slot.clip.sample(0.0) if not slot.clip.keyframes.is_empty() else FPIKPoseState.create_default_idle()
				result = result.apply_additive(sampled, slot.weight, slot.limb_mask, ref_pose)
			else:
				result = result.lerp_to(sampled, slot.weight, slot.limb_mask)
			remaining.append(slot)

	_layers = remaining
	_last_pose = result
	return result


static func preview_blend_pair(
	clip_a: FPIKAnimationClip,
	time_a: float,
	clip_b: FPIKAnimationClip,
	time_b: float,
	blend_alpha: float,
	additive: bool = false,
	mask: int = FPIKPoseState.MASK_ALL
) -> FPIKPoseState:
	var pose_a: FPIKPoseState = clip_a.sample(time_a) if clip_a != null else FPIKPoseState.create_default_idle()
	if clip_b == null or blend_alpha <= 0.0001:
		return pose_a
	var pose_b: FPIKPoseState = clip_b.sample(time_b)
	if additive:
		var ref_b: FPIKPoseState = clip_b.sample(0.0)
		return pose_a.apply_additive(pose_b, blend_alpha, mask, ref_b)
	return pose_a.lerp_to(pose_b, blend_alpha, mask)
