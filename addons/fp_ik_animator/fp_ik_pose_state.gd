@tool
class_name FPIKPoseState
extends RefCounted
## Snapshot completo de uma pose IK em primeira pessoa (no espaco da camera).
## Suporta interpolacao suave (lerp + Quaternion slerp), camadas aditivas, mascaras por membro e espelhamento.

const MASK_RIGHT_ARM: int = 1 << 0
const MASK_LEFT_ARM: int = 1 << 1
const MASK_RIGHT_FINGERS: int = 1 << 2
const MASK_LEFT_FINGERS: int = 1 << 3
const MASK_ITEM: int = 1 << 4
const MASK_CAMERA: int = 1 << 5
const MASK_ALL: int = MASK_RIGHT_ARM | MASK_LEFT_ARM | MASK_RIGHT_FINGERS | MASK_LEFT_FINGERS | MASK_ITEM | MASK_CAMERA

var right_hand_pos: Vector3 = Vector3(0.23, -0.19, -0.315)
var right_hand_rot_deg: Vector3 = Vector3(-16.0, 8.0, 0.0)
var right_elbow_pos: Vector3 = Vector3(0.42, -0.45, -0.08)
var right_ik_weight: float = 1.0

var left_hand_pos: Vector3 = Vector3(-0.23, -0.19, -0.315)
var left_hand_rot_deg: Vector3 = Vector3(-16.0, -8.0, 0.0)
var left_elbow_pos: Vector3 = Vector3(-0.42, -0.45, -0.08)
var left_ik_weight: float = 1.0

const FINGER_NAMES: Array[StringName] = [&"thumb", &"index", &"middle", &"ring", &"little"]
const FINGER_BONE_SUFFIXES: PackedStringArray = [
	"ThumbMetacarpal", "ThumbProximal", "ThumbDistal",
	"IndexProximal", "IndexIntermediate", "IndexDistal",
	"MiddleProximal", "MiddleIntermediate", "MiddleDistal",
	"RingProximal", "RingIntermediate", "RingDistal",
	"LittleProximal", "LittleIntermediate", "LittleDistal",
]

var right_grip: float = 0.0
var right_finger_pose: int = 0
var left_grip: float = 0.0
var left_finger_pose: int = 0
var use_custom_right_fingers: bool = false
var use_custom_left_fingers: bool = false
var right_finger_curls: Dictionary = {&"thumb": 0.24, &"index": 0.24, &"middle": 0.24, &"ring": 0.24, &"little": 0.24}
var left_finger_curls: Dictionary = {&"thumb": 0.24, &"index": 0.24, &"middle": 0.24, &"ring": 0.24, &"little": 0.24}
var right_finger_splays: Dictionary = {&"thumb": 0.0, &"index": 0.0, &"middle": 0.0, &"ring": 0.0, &"little": 0.0}
var left_finger_splays: Dictionary = {&"thumb": 0.0, &"index": 0.0, &"middle": 0.0, &"ring": 0.0, &"little": 0.0}
## 2 sliders mestres com constraints: -0.35 (mao bem aberta em leque) -> 0.0 (relaxada) -> 1.0 (punho fechado)
var use_hand_close_rig: bool = true
var right_hand_close: float = 0.0
var left_hand_close: float = 0.0
## Rig FK individual por osso de dedo: StringName("RightIndexProximal") -> Vector3(bend_deg, twist_deg, splay_deg)
var finger_bone_offsets_deg: Dictionary = {}

var item_pos_offset: Vector3 = Vector3.ZERO
var item_rot_offset_deg: Vector3 = Vector3.ZERO
var camera_punch_deg: Vector3 = Vector3.ZERO


static func create_default_idle() -> FPIKPoseState:
	return FPIKPoseState.new()


static func create_zero_additive() -> FPIKPoseState:
	var p := FPIKPoseState.new()
	p.right_hand_pos = Vector3.ZERO
	p.right_hand_rot_deg = Vector3.ZERO
	p.right_elbow_pos = Vector3.ZERO
	p.right_ik_weight = 0.0
	p.left_hand_pos = Vector3.ZERO
	p.left_hand_rot_deg = Vector3.ZERO
	p.left_elbow_pos = Vector3.ZERO
	p.left_ik_weight = 0.0
	p.right_grip = 0.0
	p.left_grip = 0.0
	p.item_pos_offset = Vector3.ZERO
	p.item_rot_offset_deg = Vector3.ZERO
	p.camera_punch_deg = Vector3.ZERO
	return p


func clone() -> FPIKPoseState:
	var p := FPIKPoseState.new()
	p.right_hand_pos = right_hand_pos
	p.right_hand_rot_deg = right_hand_rot_deg
	p.right_elbow_pos = right_elbow_pos
	p.right_ik_weight = right_ik_weight
	p.left_hand_pos = left_hand_pos
	p.left_hand_rot_deg = left_hand_rot_deg
	p.left_elbow_pos = left_elbow_pos
	p.left_ik_weight = left_ik_weight
	p.right_grip = right_grip
	p.right_finger_pose = right_finger_pose
	p.left_grip = left_grip
	p.left_finger_pose = left_finger_pose
	p.use_custom_right_fingers = use_custom_right_fingers
	p.use_custom_left_fingers = use_custom_left_fingers
	p.right_finger_curls = right_finger_curls.duplicate()
	p.left_finger_curls = left_finger_curls.duplicate()
	p.right_finger_splays = right_finger_splays.duplicate()
	p.left_finger_splays = left_finger_splays.duplicate()
	p.use_hand_close_rig = use_hand_close_rig
	p.right_hand_close = right_hand_close
	p.left_hand_close = left_hand_close
	p.finger_bone_offsets_deg = finger_bone_offsets_deg.duplicate()
	p.item_pos_offset = item_pos_offset
	p.item_rot_offset_deg = item_rot_offset_deg
	p.camera_punch_deg = camera_punch_deg
	return p


func mirrored() -> FPIKPoseState:
	var p := clone()
	p.right_hand_pos = Vector3(-left_hand_pos.x, left_hand_pos.y, left_hand_pos.z)
	p.right_hand_rot_deg = Vector3(left_hand_rot_deg.x, -left_hand_rot_deg.y, -left_hand_rot_deg.z)
	p.right_elbow_pos = Vector3(-left_elbow_pos.x, left_elbow_pos.y, left_elbow_pos.z)
	p.right_ik_weight = left_ik_weight

	p.left_hand_pos = Vector3(-right_hand_pos.x, right_hand_pos.y, right_hand_pos.z)
	p.left_hand_rot_deg = Vector3(right_hand_rot_deg.x, -right_hand_rot_deg.y, -right_hand_rot_deg.z)
	p.left_elbow_pos = Vector3(-right_elbow_pos.x, right_elbow_pos.y, right_elbow_pos.z)
	p.left_ik_weight = right_ik_weight

	p.right_grip = left_grip
	p.right_finger_pose = left_finger_pose
	p.left_grip = right_grip
	p.left_finger_pose = right_finger_pose
	p.use_custom_right_fingers = use_custom_left_fingers
	p.use_custom_left_fingers = use_custom_right_fingers
	p.right_finger_curls = left_finger_curls.duplicate()
	p.left_finger_curls = right_finger_curls.duplicate()
	p.right_finger_splays = left_finger_splays.duplicate()
	p.left_finger_splays = right_finger_splays.duplicate()
	p.use_hand_close_rig = use_hand_close_rig
	p.right_hand_close = left_hand_close
	p.left_hand_close = right_hand_close
	var mir_bones: Dictionary = {}
	for raw_k in finger_bone_offsets_deg.keys():
		var k: String = String(raw_k)
		var v: Vector3 = finger_bone_offsets_deg[raw_k] as Vector3
		if k.begins_with("Right"):
			mir_bones[StringName("Left" + k.substr(5))] = v
		elif k.begins_with("Left"):
			mir_bones[StringName("Right" + k.substr(4))] = v
	p.finger_bone_offsets_deg = mir_bones
	p.camera_punch_deg = Vector3(camera_punch_deg.x, -camera_punch_deg.y, -camera_punch_deg.z)
	return p


static func _slerp_euler_deg(a_deg: Vector3, b_deg: Vector3, t: float) -> Vector3:
	var qa: Quaternion = Quaternion.from_euler(Vector3(deg_to_rad(a_deg.x), deg_to_rad(a_deg.y), deg_to_rad(a_deg.z)))
	var qb: Quaternion = Quaternion.from_euler(Vector3(deg_to_rad(b_deg.x), deg_to_rad(b_deg.y), deg_to_rad(b_deg.z)))
	var qr: Quaternion = qa.slerp(qb, clampf(t, 0.0, 1.0)).normalized()
	var e: Vector3 = qr.get_euler()
	return Vector3(rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z))


func lerp_to(other: FPIKPoseState, t: float, mask: int = MASK_ALL) -> FPIKPoseState:
	var out: FPIKPoseState = clone()
	if other == null or t <= 0.0001:
		return out
	var w: float = clampf(t, 0.0, 1.0)
	if (mask & MASK_RIGHT_ARM) != 0:
		out.right_hand_pos = right_hand_pos.lerp(other.right_hand_pos, w)
		out.right_hand_rot_deg = _slerp_euler_deg(right_hand_rot_deg, other.right_hand_rot_deg, w)
		out.right_elbow_pos = right_elbow_pos.lerp(other.right_elbow_pos, w)
		out.right_ik_weight = lerpf(right_ik_weight, other.right_ik_weight, w)
	if (mask & MASK_LEFT_ARM) != 0:
		out.left_hand_pos = left_hand_pos.lerp(other.left_hand_pos, w)
		out.left_hand_rot_deg = _slerp_euler_deg(left_hand_rot_deg, other.left_hand_rot_deg, w)
		out.left_elbow_pos = left_elbow_pos.lerp(other.left_elbow_pos, w)
		out.left_ik_weight = lerpf(left_ik_weight, other.left_ik_weight, w)
	if (mask & MASK_RIGHT_FINGERS) != 0:
		out.right_grip = lerpf(right_grip, other.right_grip, w)
		out.right_hand_close = lerpf(right_hand_close, other.right_hand_close, w)
		out.use_hand_close_rig = use_hand_close_rig or other.use_hand_close_rig
		if w >= 0.5:
			out.right_finger_pose = other.right_finger_pose
		out.use_custom_right_fingers = use_custom_right_fingers or other.use_custom_right_fingers
		if out.use_custom_right_fingers:
			for fn in FINGER_NAMES:
				var ca: float = float(right_finger_curls.get(fn, lerpf(0.24, 0.92, right_grip)))
				var cb: float = float(other.right_finger_curls.get(fn, lerpf(0.24, 0.92, other.right_grip)))
				out.right_finger_curls[fn] = lerpf(ca, cb, w)
				out.right_finger_splays[fn] = lerpf(float(right_finger_splays.get(fn, 0.0)), float(other.right_finger_splays.get(fn, 0.0)), w)
		for suf: String in FINGER_BONE_SUFFIXES:
			var bn := StringName("Right" + suf)
			if finger_bone_offsets_deg.has(bn) or other.finger_bone_offsets_deg.has(bn):
				var va: Vector3 = finger_bone_offsets_deg.get(bn, Vector3.ZERO) as Vector3
				var vb: Vector3 = other.finger_bone_offsets_deg.get(bn, Vector3.ZERO) as Vector3
				out.finger_bone_offsets_deg[bn] = va.lerp(vb, w)
	if (mask & MASK_LEFT_FINGERS) != 0:
		out.left_grip = lerpf(left_grip, other.left_grip, w)
		out.left_hand_close = lerpf(left_hand_close, other.left_hand_close, w)
		out.use_hand_close_rig = use_hand_close_rig or other.use_hand_close_rig
		if w >= 0.5:
			out.left_finger_pose = other.left_finger_pose
		out.use_custom_left_fingers = use_custom_left_fingers or other.use_custom_left_fingers
		if out.use_custom_left_fingers:
			for fn in FINGER_NAMES:
				var ca_l: float = float(left_finger_curls.get(fn, lerpf(0.24, 0.92, left_grip)))
				var cb_l: float = float(other.left_finger_curls.get(fn, lerpf(0.24, 0.92, other.left_grip)))
				out.left_finger_curls[fn] = lerpf(ca_l, cb_l, w)
				out.left_finger_splays[fn] = lerpf(float(left_finger_splays.get(fn, 0.0)), float(other.left_finger_splays.get(fn, 0.0)), w)
		for suf_l: String in FINGER_BONE_SUFFIXES:
			var bn_l := StringName("Left" + suf_l)
			if finger_bone_offsets_deg.has(bn_l) or other.finger_bone_offsets_deg.has(bn_l):
				var va_l: Vector3 = finger_bone_offsets_deg.get(bn_l, Vector3.ZERO) as Vector3
				var vb_l: Vector3 = other.finger_bone_offsets_deg.get(bn_l, Vector3.ZERO) as Vector3
				out.finger_bone_offsets_deg[bn_l] = va_l.lerp(vb_l, w)
	if (mask & MASK_ITEM) != 0:
		out.item_pos_offset = item_pos_offset.lerp(other.item_pos_offset, w)
		out.item_rot_offset_deg = _slerp_euler_deg(item_rot_offset_deg, other.item_rot_offset_deg, w)
	if (mask & MASK_CAMERA) != 0:
		out.camera_punch_deg = camera_punch_deg.lerp(other.camera_punch_deg, w)
	return out


func apply_additive(delta_pose: FPIKPoseState, weight: float, mask: int = MASK_ALL, ref_pose: FPIKPoseState = null) -> FPIKPoseState:
	var out: FPIKPoseState = clone()
	if delta_pose == null or weight <= 0.0001:
		return out
	var ref: FPIKPoseState = ref_pose if ref_pose != null else create_default_idle()
	var w: float = clampf(weight, 0.0, 2.0)
	if (mask & MASK_RIGHT_ARM) != 0:
		out.right_hand_pos += (delta_pose.right_hand_pos - ref.right_hand_pos) * w
		out.right_hand_rot_deg += (delta_pose.right_hand_rot_deg - ref.right_hand_rot_deg) * w
		out.right_elbow_pos += (delta_pose.right_elbow_pos - ref.right_elbow_pos) * w
	if (mask & MASK_LEFT_ARM) != 0:
		out.left_hand_pos += (delta_pose.left_hand_pos - ref.left_hand_pos) * w
		out.left_hand_rot_deg += (delta_pose.left_hand_rot_deg - ref.left_hand_rot_deg) * w
		out.left_elbow_pos += (delta_pose.left_elbow_pos - ref.left_elbow_pos) * w
	if (mask & MASK_RIGHT_FINGERS) != 0:
		out.right_grip = clampf(out.right_grip + (delta_pose.right_grip - ref.right_grip) * w, 0.0, 1.0)
	if (mask & MASK_LEFT_FINGERS) != 0:
		out.left_grip = clampf(out.left_grip + (delta_pose.left_grip - ref.left_grip) * w, 0.0, 1.0)
	if (mask & MASK_ITEM) != 0:
		out.item_pos_offset += (delta_pose.item_pos_offset - ref.item_pos_offset) * w
		out.item_rot_offset_deg += (delta_pose.item_rot_offset_deg - ref.item_rot_offset_deg) * w
	if (mask & MASK_CAMERA) != 0:
		out.camera_punch_deg += (delta_pose.camera_punch_deg - ref.camera_punch_deg) * w
	return out


func to_dict() -> Dictionary:
	return {
		"right_hand_pos": right_hand_pos,
		"right_hand_rot_deg": right_hand_rot_deg,
		"right_elbow_pos": right_elbow_pos,
		"right_ik_weight": right_ik_weight,
		"left_hand_pos": left_hand_pos,
		"left_hand_rot_deg": left_hand_rot_deg,
		"left_elbow_pos": left_elbow_pos,
		"left_ik_weight": left_ik_weight,
		"right_grip": right_grip,
		"right_finger_pose": right_finger_pose,
		"left_grip": left_grip,
		"left_finger_pose": left_finger_pose,
		"use_custom_right_fingers": use_custom_right_fingers,
		"use_custom_left_fingers": use_custom_left_fingers,
		"right_finger_curls": right_finger_curls.duplicate(),
		"left_finger_curls": left_finger_curls.duplicate(),
		"right_finger_splays": right_finger_splays.duplicate(),
		"left_finger_splays": left_finger_splays.duplicate(),
		"use_hand_close_rig": use_hand_close_rig,
		"right_hand_close": right_hand_close,
		"left_hand_close": left_hand_close,
		"finger_bone_offsets_deg": finger_bone_offsets_deg.duplicate(),
		"item_pos_offset": item_pos_offset,
		"item_rot_offset_deg": item_rot_offset_deg,
		"camera_punch_deg": camera_punch_deg,
	}


static func from_dict(d: Dictionary) -> FPIKPoseState:
	var p := FPIKPoseState.new()
	if d.has("right_hand_pos"):
		p.right_hand_pos = d["right_hand_pos"] as Vector3
	if d.has("right_hand_rot_deg"):
		p.right_hand_rot_deg = d["right_hand_rot_deg"] as Vector3
	if d.has("right_elbow_pos"):
		p.right_elbow_pos = d["right_elbow_pos"] as Vector3
	if d.has("right_ik_weight"):
		p.right_ik_weight = float(d["right_ik_weight"])
	if d.has("left_hand_pos"):
		p.left_hand_pos = d["left_hand_pos"] as Vector3
	if d.has("left_hand_rot_deg"):
		p.left_hand_rot_deg = d["left_hand_rot_deg"] as Vector3
	if d.has("left_elbow_pos"):
		p.left_elbow_pos = d["left_elbow_pos"] as Vector3
	if d.has("left_ik_weight"):
		p.left_ik_weight = float(d["left_ik_weight"])
	if d.has("right_grip"):
		p.right_grip = float(d["right_grip"])
	if d.has("right_finger_pose"):
		p.right_finger_pose = int(d["right_finger_pose"])
	if d.has("left_grip"):
		p.left_grip = float(d["left_grip"])
	if d.has("left_finger_pose"):
		p.left_finger_pose = int(d["left_finger_pose"])
	if d.has("use_custom_right_fingers"):
		p.use_custom_right_fingers = bool(d["use_custom_right_fingers"])
	if d.has("use_custom_left_fingers"):
		p.use_custom_left_fingers = bool(d["use_custom_left_fingers"])
	if d.has("right_finger_curls") and d["right_finger_curls"] is Dictionary:
		p.right_finger_curls = (d["right_finger_curls"] as Dictionary).duplicate()
	if d.has("left_finger_curls") and d["left_finger_curls"] is Dictionary:
		p.left_finger_curls = (d["left_finger_curls"] as Dictionary).duplicate()
	if d.has("right_finger_splays") and d["right_finger_splays"] is Dictionary:
		p.right_finger_splays = (d["right_finger_splays"] as Dictionary).duplicate()
	if d.has("left_finger_splays") and d["left_finger_splays"] is Dictionary:
		p.left_finger_splays = (d["left_finger_splays"] as Dictionary).duplicate()
	if d.has("use_hand_close_rig"):
		p.use_hand_close_rig = bool(d["use_hand_close_rig"])
	if d.has("right_hand_close"):
		p.right_hand_close = float(d["right_hand_close"])
	if d.has("left_hand_close"):
		p.left_hand_close = float(d["left_hand_close"])
	if d.has("finger_bone_offsets_deg") and d["finger_bone_offsets_deg"] is Dictionary:
		p.finger_bone_offsets_deg = (d["finger_bone_offsets_deg"] as Dictionary).duplicate()
	if d.has("item_pos_offset"):
		p.item_pos_offset = d["item_pos_offset"] as Vector3
	if d.has("item_rot_offset_deg"):
		p.item_rot_offset_deg = d["item_rot_offset_deg"] as Vector3
	if d.has("camera_punch_deg"):
		p.camera_punch_deg = d["camera_punch_deg"] as Vector3
	return p
