@tool
class_name FPIKHandRotationModifier3D
extends SkeletonModifier3D
## Modificador de esqueleto @tool executado APOS os TwoBoneIK3D dos bracos.
## Copia diretamente a rotacao global dos alvos RightHandTarget e LeftHandTarget
## para os ossos RightHand e LeftHand no espaco do esqueleto (100% confiavel no editor e no Bake).

var right_target: Node3D = null
var left_target: Node3D = null
var right_weight: float = 1.0
var left_weight: float = 1.0

var _idx_right_hand: int = -1
var _idx_left_hand: int = -1
var _cached: bool = false


func _process_modification_with_delta(_delta: float) -> void:
	var sk: Skeleton3D = get_skeleton()
	if sk == null:
		return
	if not _cached:
		_cached = true
		_idx_right_hand = sk.find_bone(&"RightHand")
		_idx_left_hand = sk.find_bone(&"LeftHand")

	var sk_inv_basis: Basis = sk.global_transform.basis.inverse()
	_apply_hand_rot(sk, _idx_right_hand, right_target, right_weight, sk_inv_basis)
	_apply_hand_rot(sk, _idx_left_hand, left_target, left_weight, sk_inv_basis)


func _apply_hand_rot(sk: Skeleton3D, bone_idx: int, target: Node3D, weight: float, sk_inv_basis: Basis) -> void:
	if bone_idx < 0 or target == null or not is_instance_valid(target) or weight <= 0.001:
		return
	var cur_global: Transform3D = sk.get_bone_global_pose(bone_idx)
	var desired_basis: Basis = (sk_inv_basis * target.global_transform.basis).orthonormalized()
	var q_cur: Quaternion = cur_global.basis.orthonormalized().get_rotation_quaternion()
	var q_des: Quaternion = desired_basis.get_rotation_quaternion()
	var q_out: Quaternion = q_cur.slerp(q_des, clampf(weight, 0.0, 1.0)).normalized()
	var parent_idx: int = sk.get_bone_parent(bone_idx)
	if parent_idx >= 0:
		var parent_q: Quaternion = sk.get_bone_global_pose(parent_idx).basis.orthonormalized().get_rotation_quaternion()
		sk.set_bone_pose_rotation(bone_idx, (parent_q.inverse() * q_out).normalized())
	else:
		sk.set_bone_pose_rotation(bone_idx, q_out)
