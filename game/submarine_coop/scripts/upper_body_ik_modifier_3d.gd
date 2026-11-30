@tool
class_name UpperBodyIKModifier3D
extends SkeletonModifier3D
## Modificador de esqueleto executado antes do TwoBoneIK3D.
## Aplica inclinação de coluna/pescoço/cabeça pela mira da câmera,
## participação suave das clavículas (ombros) no alcance das mãos
## e curvatura individual dos dedos (grip ou poses de emote de mão).

enum HandFingerPose {
	POSE_DEFAULT_GRIP = 0,
	POSE_OPEN_WAVE = 1,
	POSE_THUMBS_UP = 2,
	POSE_POINT = 3,
	POSE_SALUTE = 4,
	POSE_PEACE = 5,
	POSE_ROCK = 6,
}

var look_pitch_rad: float = 0.0
var chest_lean_rad: float = 0.0
var voice_nod_rad: float = 0.0
var right_shoulder_reach: float = 0.0
var left_shoulder_reach: float = 0.0
var right_grip: float = 0.0
var left_grip: float = 0.0
var right_finger_pose: int = HandFingerPose.POSE_DEFAULT_GRIP
var left_finger_pose: int = HandFingerPose.POSE_DEFAULT_GRIP
var use_custom_right_fingers: bool = false
var use_custom_left_fingers: bool = false
var right_finger_curls: Dictionary = {} # StringName -> float (-0.4..1.2)
var left_finger_curls: Dictionary = {}
var right_finger_splays: Dictionary = {} # StringName -> float (-1.0..1.0)
var left_finger_splays: Dictionary = {}
## Controle mestre com constraints para abrir (-0.35) e fechar (+1.0) cada mao
var right_hand_close: float = 0.0
var left_hand_close: float = 0.0
var use_hand_close_rig: bool = false
## Offsets FK individuais por osso de dedo: StringName(bone_name) -> Vector3(bend_deg, twist_deg, splay_deg)
var finger_bone_offsets_deg: Dictionary = {}

var _indices_cached: bool = false
var _idx_spine: int = -1
var _idx_chest: int = -1
var _idx_upper_chest: int = -1
var _idx_neck: int = -1
var _idx_head: int = -1
var _idx_shoulder_r: int = -1
var _idx_shoulder_l: int = -1
var _right_finger_bones: Array[Dictionary] = []
var _left_finger_bones: Array[Dictionary] = []


func _cache_bones(sk: Skeleton3D) -> void:
	if _indices_cached or sk == null:
		return
	_indices_cached = true
	_idx_spine = sk.find_bone(&"Spine")
	_idx_chest = sk.find_bone(&"Chest")
	_idx_upper_chest = sk.find_bone(&"UpperChest")
	_idx_neck = sk.find_bone(&"Neck")
	_idx_head = sk.find_bone(&"Head")
	_idx_shoulder_r = sk.find_bone(&"RightShoulder")
	_idx_shoulder_l = sk.find_bone(&"LeftShoulder")

	_right_finger_bones.clear()
	_left_finger_bones.clear()
	_register_hand_fingers(sk, "Right", _right_finger_bones)
	_register_hand_fingers(sk, "Left", _left_finger_bones)


func _register_hand_fingers(sk: Skeleton3D, side: String, out_list: Array[Dictionary]) -> void:
	var finger_specs := [
		["IndexProximal", 0.95, 1.0, &"index"],
		["IndexIntermediate", 1.15, 1.0, &"index"],
		["IndexDistal", 0.85, 1.0, &"index"],
		["MiddleProximal", 1.0, 1.0, &"middle"],
		["MiddleIntermediate", 1.2, 1.0, &"middle"],
		["MiddleDistal", 0.9, 1.0, &"middle"],
		["RingProximal", 1.05, 1.0, &"ring"],
		["RingIntermediate", 1.2, 1.0, &"ring"],
		["RingDistal", 0.9, 1.0, &"ring"],
		["LittleProximal", 1.1, 1.0, &"little"],
		["LittleIntermediate", 1.2, 1.0, &"little"],
		["LittleDistal", 0.9, 1.0, &"little"],
		["ThumbMetacarpal", 0.25, -0.4, &"thumb"],
		["ThumbProximal", 0.45, -0.6, &"thumb"],
		["ThumbDistal", 0.45, -0.6, &"thumb"],
	]
	for spec in finger_specs:
		var bname := side + str(spec[0])
		var idx := sk.find_bone(bname)
		if idx >= 0:
			out_list.append({
				"idx": idx,
				"name": StringName(bname),
				"angle": float(spec[1]),
				"sign": float(spec[2]),
				"finger": spec[3] as StringName,
				"is_thumb": spec[3] == &"thumb",
				"is_proximal": String(spec[0]).ends_with("Proximal") or String(spec[0]).ends_with("Metacarpal"),
				"is_intermediate": String(spec[0]).ends_with("Intermediate"),
				"is_distal": String(spec[0]).ends_with("Distal"),
				"rest": sk.get_bone_rest(idx).basis.get_rotation_quaternion(),
			})


static func get_bone_constraints_deg(bone_name: StringName) -> Dictionary:
	var s: String = String(bone_name)
	if s.ends_with("ThumbMetacarpal"):
		return {"min": Vector3(-25.0, -25.0, -35.0), "max": Vector3(55.0, 25.0, 40.0)}
	if s.ends_with("ThumbProximal"):
		return {"min": Vector3(-15.0, -10.0, -15.0), "max": Vector3(65.0, 10.0, 15.0)}
	if s.ends_with("ThumbDistal"):
		return {"min": Vector3(-20.0, 0.0, -5.0), "max": Vector3(80.0, 0.0, 5.0)}
	if s.ends_with("Proximal"):
		return {"min": Vector3(-20.0, -10.0, -22.0), "max": Vector3(95.0, 10.0, 22.0)}
	if s.ends_with("Intermediate"):
		return {"min": Vector3(0.0, 0.0, -4.0), "max": Vector3(110.0, 0.0, 4.0)}
	return {"min": Vector3(-5.0, 0.0, -3.0), "max": Vector3(85.0, 0.0, 3.0)}


static func clamp_bone_offset_deg(bone_name: StringName, offset_deg: Vector3) -> Vector3:
	var lim: Dictionary = get_bone_constraints_deg(bone_name)
	var mn: Vector3 = lim["min"] as Vector3
	var mx: Vector3 = lim["max"] as Vector3
	return Vector3(
		clampf(offset_deg.x, mn.x, mx.x),
		clampf(offset_deg.y, mn.y, mx.y),
		clampf(offset_deg.z, mn.z, mx.z)
	)


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	_cache_bones(sk)

	# No esqueleto retargetado (voltado para +Z), inclinar para frente/baixo é rotação +X e para cima é -X.
	# Distribui o pitch progressivamente pela coluna (Spine -> Chest -> UpperChest -> Neck -> Head)
	# tanto ao olhar para baixo quanto ao olhar para cima, mantendo inclinação moderada ao olhar
	# bem para baixo para que as costas/ombros não entrem na frente da câmera em 1ª pessoa.
	var sk_pitch := clampf(-look_pitch_rad, -1.48, 1.48)
	var spine_p := clampf(sk_pitch * (0.10 if sk_pitch >= 0.0 else 0.10), -0.15, 0.16)
	var chest_p := clampf(sk_pitch * (0.12 if sk_pitch >= 0.0 else 0.12), -0.18, 0.19)
	var uchest_p := clampf(sk_pitch * (0.13 if sk_pitch >= 0.0 else 0.14), -0.21, 0.21)
	var neck_head_pitch := sk_pitch - (spine_p + chest_p + uchest_p)
	if _idx_spine >= 0:
		var q := sk.get_bone_pose_rotation(_idx_spine)
		sk.set_bone_pose_rotation(_idx_spine, q * Quaternion(Vector3.RIGHT, spine_p + chest_lean_rad * 0.25))
	if _idx_chest >= 0:
		var q := sk.get_bone_pose_rotation(_idx_chest)
		sk.set_bone_pose_rotation(_idx_chest, q * Quaternion(Vector3.RIGHT, chest_p + chest_lean_rad * 0.35))
	if _idx_upper_chest >= 0:
		var q := sk.get_bone_pose_rotation(_idx_upper_chest)
		sk.set_bone_pose_rotation(_idx_upper_chest, q * Quaternion(Vector3.RIGHT, uchest_p + chest_lean_rad * 0.40))
	if _idx_neck >= 0:
		var q := sk.get_bone_pose_rotation(_idx_neck)
		sk.set_bone_pose_rotation(_idx_neck, q * Quaternion(Vector3.RIGHT, neck_head_pitch * 0.42 + voice_nod_rad * 0.35))
	if _idx_head >= 0:
		var q := sk.get_bone_pose_rotation(_idx_head)
		sk.set_bone_pose_rotation(_idx_head, q * Quaternion(Vector3.RIGHT, neck_head_pitch * 0.58 + voice_nod_rad * 0.65))

	# Participação suave da clavícula para trazer os braços à frente na câmera e estender alcance
	if _idx_shoulder_r >= 0 and right_shoulder_reach != 0.0:
		var q := sk.get_bone_pose_rotation(_idx_shoulder_r)
		sk.set_bone_pose_rotation(_idx_shoulder_r, q * Quaternion(Vector3.BACK, right_shoulder_reach))
	if _idx_shoulder_l >= 0 and left_shoulder_reach != 0.0:
		var q := sk.get_bone_pose_rotation(_idx_shoulder_l)
		sk.set_bone_pose_rotation(_idx_shoulder_l, q * Quaternion(Vector3.BACK, -left_shoulder_reach))

	# Curvatura dos dedos (rig individual por bone + 2 sliders mestres com constraints, ou grip/emote)
	_apply_finger_curl(sk, _right_finger_bones, right_grip, right_finger_pose, use_custom_right_fingers, right_finger_curls, right_finger_splays, 1.0, right_hand_close)
	_apply_finger_curl(sk, _left_finger_bones, left_grip, left_finger_pose, use_custom_left_fingers, left_finger_curls, left_finger_splays, -1.0, left_hand_close)


static func get_pose_finger_curls(pose: int) -> Dictionary:
	match pose:
		HandFingerPose.POSE_OPEN_WAVE:
			return {&"thumb": 0.02, &"index": 0.03, &"middle": 0.03, &"ring": 0.04, &"little": 0.05}
		HandFingerPose.POSE_THUMBS_UP:
			return {&"thumb": -0.35, &"index": 1.08, &"middle": 1.08, &"ring": 1.08, &"little": 1.08}
		HandFingerPose.POSE_POINT:
			return {&"thumb": 0.85, &"index": 0.0, &"middle": 1.08, &"ring": 1.08, &"little": 1.08}
		HandFingerPose.POSE_SALUTE:
			return {&"thumb": 0.48, &"index": 0.0, &"middle": 0.0, &"ring": 0.0, &"little": 0.02}
		HandFingerPose.POSE_PEACE:
			return {&"thumb": 0.92, &"index": 0.0, &"middle": 0.02, &"ring": 1.08, &"little": 1.08}
		HandFingerPose.POSE_ROCK:
			return {&"thumb": -0.15, &"index": 0.0, &"middle": 1.08, &"ring": 1.08, &"little": 0.0}
	return {}


static func get_finger_curl_for_pose(pose: int, grip: float, finger: StringName) -> float:
	if pose != HandFingerPose.POSE_DEFAULT_GRIP:
		var curls := get_pose_finger_curls(pose)
		if curls.has(finger):
			return float(curls[finger])
	var amount := clampf(grip, 0.0, 1.0)
	return lerpf(0.24, 0.92, amount)


func _apply_finger_curl(
	sk: Skeleton3D,
	bones: Array[Dictionary],
	grip: float,
	pose: int,
	use_custom: bool = false,
	custom_curls: Dictionary = {},
	custom_splays: Dictionary = {},
	hand_side_sign: float = 1.0,
	hand_close_slider: float = 0.0
) -> void:
	var pose_curls := get_pose_finger_curls(pose) if pose != HandFingerPose.POSE_DEFAULT_GRIP else {}
	var amount := clampf(grip, 0.0, 1.0)
	var default_curl := lerpf(0.24, 0.92, amount) # mão relaxada aberta quando solta, fechada ao segurar
	var master_c: float = clampf(hand_close_slider, -0.35, 1.0)
	var master_splay_open: float = clampf(-master_c, 0.0, 0.35) / 0.35 # abre em leque quando negativo
	for entry in bones:
		var idx: int = int(entry["idx"])
		var bname: StringName = entry.get("name", &"") as StringName
		var rest_q: Quaternion = entry["rest"]
		var finger_key: StringName = entry["finger"]
		var curl_val: float = default_curl
		if pose != HandFingerPose.POSE_DEFAULT_GRIP and pose_curls.has(finger_key):
			curl_val = float(pose_curls[finger_key])
		elif use_hand_close_rig:
			# Progressao anatomica natural do slider mestre Abrir (-0.35) <-> Fechar (+1.0)
			var finger_bias: float = 0.0
			match finger_key:
				&"index": finger_bias = -0.05
				&"middle": finger_bias = 0.0
				&"ring": finger_bias = 0.05
				&"little": finger_bias = 0.10
				&"thumb": finger_bias = -0.08
			curl_val = clampf(lerpf(-0.18, 1.12, (master_c + 0.35) / 1.35) + finger_bias * maxf(0.0, master_c), -0.35, 1.18)
		elif use_custom and custom_curls.has(finger_key):
			curl_val = float(custom_curls[finger_key])

		var splay_val: float = float(custom_splays.get(finger_key, 0.0)) if use_custom else 0.0
		if pose == HandFingerPose.POSE_DEFAULT_GRIP and use_hand_close_rig and bool(entry.get("is_proximal", false)):
			var fan: float = 0.0
			match finger_key:
				&"index": fan = -0.55
				&"middle": fan = -0.08
				&"ring": fan = 0.35
				&"little": fan = 0.78
				&"thumb": fan = -0.85
			splay_val += fan * master_splay_open * 0.65

		# Soma offset FK individual por bone e aplica constraints anatomicas rigidas!
		var bone_off_deg: Vector3 = Vector3.ZERO
		if finger_bone_offsets_deg.has(bname):
			bone_off_deg = finger_bone_offsets_deg[bname] as Vector3
		var base_bend_deg: float = rad_to_deg(float(entry["angle"]) * curl_val)
		var base_splay_deg: float = rad_to_deg(splay_val * 0.34) if bool(entry.get("is_proximal", false)) else 0.0
		var total_deg: Vector3 = clamp_bone_offset_deg(bname, Vector3(base_bend_deg + bone_off_deg.x, bone_off_deg.y, base_splay_deg + bone_off_deg.z))

		var bend_rad: float = deg_to_rad(total_deg.x) * float(entry["sign"])
		var twist_rad: float = deg_to_rad(total_deg.y) * hand_side_sign
		var splay_rad: float = deg_to_rad(total_deg.z) * hand_side_sign
		var splay_q: Quaternion = Quaternion(Vector3.BACK, splay_rad) * Quaternion(Vector3.UP, twist_rad)
		if bool(entry["is_thumb"]):
			sk.set_bone_pose_rotation(idx, rest_q * splay_q * Quaternion(Vector3.BACK, bend_rad * 0.6) * Quaternion(Vector3.RIGHT, bend_rad * 0.5))
		else:
			sk.set_bone_pose_rotation(idx, rest_q * splay_q * Quaternion(Vector3.RIGHT, bend_rad))
