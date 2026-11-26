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
				"angle": float(spec[1]),
				"sign": float(spec[2]),
				"finger": spec[3] as StringName,
				"is_thumb": spec[3] == &"thumb",
				"rest": sk.get_bone_rest(idx).basis.get_rotation_quaternion(),
			})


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

	# Curvatura dos dedos (grip padrão ou pose de emote)
	_apply_finger_curl(sk, _right_finger_bones, right_grip, right_finger_pose)
	_apply_finger_curl(sk, _left_finger_bones, left_grip, left_finger_pose)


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


func _apply_finger_curl(sk: Skeleton3D, bones: Array[Dictionary], grip: float, pose: int) -> void:
	var pose_curls := get_pose_finger_curls(pose) if pose != HandFingerPose.POSE_DEFAULT_GRIP else {}
	var amount := clampf(grip, 0.0, 1.0)
	var default_curl := lerpf(0.24, 0.92, amount) # mão relaxada aberta quando solta, fechada ao segurar
	for entry in bones:
		var idx: int = int(entry["idx"])
		var rest_q: Quaternion = entry["rest"]
		var finger_key: StringName = entry["finger"]
		var curl_val := float(pose_curls[finger_key]) if pose_curls.has(finger_key) else default_curl
		var angle: float = float(entry["angle"]) * curl_val * float(entry["sign"])
		if bool(entry["is_thumb"]):
			sk.set_bone_pose_rotation(idx, rest_q * Quaternion(Vector3.BACK, angle * 0.6) * Quaternion(Vector3.RIGHT, angle * 0.5))
		else:
			sk.set_bone_pose_rotation(idx, rest_q * Quaternion(Vector3.RIGHT, angle))
