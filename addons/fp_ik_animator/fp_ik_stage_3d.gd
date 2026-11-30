@tool
class_name FPIKStage3D
extends Node3D
## Palco 3D @tool do FP IK Animator Studio.
## Replica 1:1 o rig MainCharacterLowPoly + TwoBoneIK3D + CopyTransformModifier3D + UpperBodyIKModifier3D
## do jogo e expoe alvos IK selecionaveis diretamente no viewport 3D do Godot (gizmos nativos W/E).

const MAIN_CHARACTER_SCENE: PackedScene = preload("res://assets/models/characters/MainCharacter.glb")
const MAIN_CHARACTER_MAT: Material = preload("res://assets/materials/mat_main_character.tres")
const HEAD_MESH_NAMES: PackedStringArray = ["Mesh_Head", "Head", "Hair", "Eyes", "Mouth", "Teeth", "head2", "eye_L", "eye_R_001", "teeth", "tonge"]

@export var model_scale: float = 1.0
@export var model_offset: Vector3 = Vector3(0.0, 0.0, -0.13)
@export var right_grip: float = 0.0:
	set(v):
		right_grip = clampf(v, 0.0, 1.0)
		right_hand_close = lerpf(-0.15, 1.0, right_grip)
		use_hand_close_rig = true
		_sync_modifier_params()
@export var left_grip: float = 0.0:
	set(v):
		left_grip = clampf(v, 0.0, 1.0)
		left_hand_close = lerpf(-0.15, 1.0, left_grip)
		use_hand_close_rig = true
		_sync_modifier_params()
@export var right_finger_pose: int = 0:
	set(v):
		right_finger_pose = v
		_sync_modifier_params()
@export var left_finger_pose: int = 0:
	set(v):
		left_finger_pose = v
		_sync_modifier_params()
var use_custom_right_fingers: bool = false
var use_custom_left_fingers: bool = false
var right_finger_curls: Dictionary = {&"thumb": 0.24, &"index": 0.24, &"middle": 0.24, &"ring": 0.24, &"little": 0.24}
var left_finger_curls: Dictionary = {&"thumb": 0.24, &"index": 0.24, &"middle": 0.24, &"ring": 0.24, &"little": 0.24}
var right_finger_splays: Dictionary = {&"thumb": 0.0, &"index": 0.0, &"middle": 0.0, &"ring": 0.0, &"little": 0.0}
var left_finger_splays: Dictionary = {&"thumb": 0.0, &"index": 0.0, &"middle": 0.0, &"ring": 0.0, &"little": 0.0}
var use_hand_close_rig: bool = true
var right_hand_close: float = 0.0
var left_hand_close: float = 0.0
var finger_bone_offsets_deg: Dictionary = {} # StringName(bone_name) -> Vector3(bend, twist, splay)
var _finger_rig_root: Node3D = null
var _finger_rig_anchors: Dictionary = {} # StringName(bone_name) -> Node3D (post-IK parent frame)
var _finger_rig_nodes: Dictionary = {} # StringName(bone_name) -> Marker3D (local offset control)
var _finger_rig_syncing: bool = false
@export var right_ik_weight: float = 1.0:
	set(v):
		right_ik_weight = clampf(v, 0.0, 1.0)
		_sync_modifier_params()
@export var left_ik_weight: float = 1.0:
	set(v):
		left_ik_weight = clampf(v, 0.0, 1.0)
		_sync_modifier_params()
@export var item_pos_offset: Vector3 = Vector3.ZERO
@export var item_rot_offset_deg: Vector3 = Vector3.ZERO
@export var camera_punch_deg: Vector3 = Vector3.ZERO
@export var show_ik_handles: bool = true:
	set(v):
		show_ik_handles = v
		_update_handle_visuals()

var _rig_container: Node3D = null
var _model_root: Node3D = null
var _skeleton: Skeleton3D = null
var _upper_body_mod: UpperBodyIKModifier3D = null
var _right_arm_ik: TwoBoneIK3D = null
var _left_arm_ik: TwoBoneIK3D = null
var _hands_rot_mod: FPIKHandRotationModifier3D = null
var _right_hand_socket: BoneAttachment3D = null
var _preview_item_root: Node3D = null
var _equipped_item_path: String = ""

var _cam_origin: Node3D = null
var _preview_cam: Camera3D = null
var _r_target: Marker3D = null
var _l_target: Marker3D = null
var _r_pole: Marker3D = null
var _l_pole: Marker3D = null

var _last_handle_hash: int = 0


func _ready() -> void:
	_bind_stage_nodes()
	_rebuild_character_rig()
	_build_handle_gizmo_meshes()
	_sync_modifier_params()
	_last_handle_hash = _compute_handle_hash()


func _process(_delta: float) -> void:
	if _preview_cam != null:
		_preview_cam.rotation_degrees = camera_punch_deg
	if _preview_item_root != null and is_instance_valid(_preview_item_root):
		_preview_item_root.position = item_pos_offset
		_preview_item_root.rotation_degrees = item_rot_offset_deg
	_read_finger_rig_gizmos()


func step_skeleton_pose(delta: float = 0.0) -> void:
	if _skeleton == null or not is_instance_valid(_skeleton):
		return
	_read_finger_rig_gizmos()
	_skeleton.advance(delta)
	_skeleton.force_update_all_bone_transforms()
	_sync_finger_rig_gizmo_positions()


func _on_skeleton_updated() -> void:
	_sync_finger_rig_gizmo_positions()


func _bind_stage_nodes() -> void:
	_cam_origin = get_node_or_null("CameraOrigin") as Node3D
	if _cam_origin != null:
		_preview_cam = _cam_origin.get_node_or_null("PreviewCamera3D") as Camera3D
		_r_target = _cam_origin.get_node_or_null("RightHandTarget") as Marker3D
		_l_target = _cam_origin.get_node_or_null("LeftHandTarget") as Marker3D
		_r_pole = _cam_origin.get_node_or_null("RightElbowPole") as Marker3D
		_l_pole = _cam_origin.get_node_or_null("LeftElbowPole") as Marker3D


func _rebuild_character_rig() -> void:
	var old: Node = get_node_or_null("_RuntimeRig")
	if old != null:
		old.queue_free()

	_rig_container = Node3D.new()
	_rig_container.name = "_RuntimeRig"
	add_child(_rig_container)

	_model_root = MAIN_CHARACTER_SCENE.instantiate() as Node3D
	if _model_root == null:
		return
	_model_root.name = "MainCharacterModel"
	_model_root.position = model_offset
	_model_root.rotation.y = PI
	_model_root.scale = Vector3.ONE * model_scale
	_rig_container.add_child(_model_root)

	_skeleton = _find_skeleton(_model_root)
	_ensure_skinned_arms_mesh()
	_apply_materials_and_layers(_model_root)
	if _skeleton != null:
		_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE
		if not _skeleton.skeleton_updated.is_connected(_on_skeleton_updated):
			_skeleton.skeleton_updated.connect(_on_skeleton_updated)
		_setup_ik_modifiers()


func _ensure_skinned_arms_mesh() -> void:
	if _model_root == null or _skeleton == null:
		return
	var arms: MeshInstance3D = _model_root.find_child("arms", true, false) as MeshInstance3D
	if arms == null or arms.mesh == null or arms.mesh.get_surface_count() == 0:
		return
	var has_bones: bool = arms.mesh.surface_get_arrays(0)[Mesh.ARRAY_BONES] != null
	if arms.get_parent() == _skeleton and arms.skin != null and has_bones:
		return
	var ref_skin: Skin = null
	for child in _skeleton.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).skin != null:
			ref_skin = (child as MeshInstance3D).skin
			break
	if ref_skin == null:
		return
	var skinned_mesh: ArrayMesh = CharacterIKAnimator3D._build_skinned_arms_mesh(arms.mesh, _skeleton, ref_skin)
	if arms.get_parent() != _skeleton:
		arms.get_parent().remove_child(arms)
		_skeleton.add_child(arms)
	arms.transform = Transform3D.IDENTITY
	arms.mesh = skinned_mesh
	arms.skin = ref_skin.duplicate() as Skin
	arms.skeleton = NodePath("..")


func _find_skeleton(root: Node) -> Skeleton3D:
	if root is Skeleton3D:
		return root as Skeleton3D
	for child in root.get_children():
		var found: Skeleton3D = _find_skeleton(child)
		if found != null:
			return found
	return null


func _apply_materials_and_layers(root: Node) -> void:
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null:
			continue
		if MAIN_CHARACTER_MAT != null:
			mi.material_override = MAIN_CHARACTER_MAT
		if HEAD_MESH_NAMES.has(mi.name):
			mi.layers = 2 # Invisivel na camera 1a pessoa (cull_mask exclui layer 2), visivel no editor!
		else:
			mi.layers = 1


func _setup_ik_modifiers() -> void:
	if _skeleton == null:
		return

	_upper_body_mod = UpperBodyIKModifier3D.new()
	_upper_body_mod.name = "UpperBodyIKModifier3D"
	_upper_body_mod.active = true
	_upper_body_mod.influence = 1.0
	_skeleton.add_child(_upper_body_mod)

	_right_arm_ik = TwoBoneIK3D.new()
	_right_arm_ik.name = "RightArmTwoBoneIK"
	_skeleton.add_child(_right_arm_ik)
	_right_arm_ik.setting_count = 1
	_right_arm_ik.set_root_bone_name(0, &"RightUpperArm")
	_right_arm_ik.set_middle_bone_name(0, &"RightLowerArm")
	_right_arm_ik.set_end_bone_name(0, &"RightHand")
	_right_arm_ik.set_pole_direction(0, SkeletonModifier3D.SECONDARY_DIRECTION_MINUS_Z)
	_right_arm_ik.set_use_virtual_end(0, false)
	_right_arm_ik.set_extend_end_bone(0, false)
	_right_arm_ik.active = true
	_right_arm_ik.influence = 1.0

	_left_arm_ik = TwoBoneIK3D.new()
	_left_arm_ik.name = "LeftArmTwoBoneIK"
	_skeleton.add_child(_left_arm_ik)
	_left_arm_ik.setting_count = 1
	_left_arm_ik.set_root_bone_name(0, &"LeftUpperArm")
	_left_arm_ik.set_middle_bone_name(0, &"LeftLowerArm")
	_left_arm_ik.set_end_bone_name(0, &"LeftHand")
	_left_arm_ik.set_pole_direction(0, SkeletonModifier3D.SECONDARY_DIRECTION_MINUS_Z)
	_left_arm_ik.set_use_virtual_end(0, false)
	_left_arm_ik.set_extend_end_bone(0, false)
	_left_arm_ik.active = true
	_left_arm_ik.influence = 1.0

	_hands_rot_mod = FPIKHandRotationModifier3D.new()
	_hands_rot_mod.name = "HandsRotationMod"
	_hands_rot_mod.active = true
	_hands_rot_mod.influence = 1.0
	_hands_rot_mod.right_target = _r_target
	_hands_rot_mod.left_target = _l_target
	_hands_rot_mod.right_weight = right_ik_weight
	_hands_rot_mod.left_weight = left_ik_weight
	_skeleton.add_child(_hands_rot_mod)

	if _r_target != null:
		_right_arm_ik.set_target_node(0, _right_arm_ik.get_path_to(_r_target))
	if _r_pole != null:
		_right_arm_ik.set_pole_node(0, _right_arm_ik.get_path_to(_r_pole))
	if _l_target != null:
		_left_arm_ik.set_target_node(0, _left_arm_ik.get_path_to(_l_target))
	if _l_pole != null:
		_left_arm_ik.set_pole_node(0, _left_arm_ik.get_path_to(_l_pole))

	_right_hand_socket = BoneAttachment3D.new()
	_right_hand_socket.name = "RightHandSocket"
	_right_hand_socket.bone_name = &"RightHand"
	_skeleton.add_child(_right_hand_socket)

	_preview_item_root = Node3D.new()
	_preview_item_root.name = "PreviewItemHolder"
	_right_hand_socket.add_child(_preview_item_root)

	_build_finger_bone_rig()


func _build_finger_bone_rig() -> void:
	var old_rig: Node = get_node_or_null("FingerRig")
	if old_rig != null:
		old_rig.queue_free()
	_finger_rig_anchors.clear()
	_finger_rig_nodes.clear()
	if _skeleton == null:
		return

	_finger_rig_root = Node3D.new()
	_finger_rig_root.name = "FingerRig"
	add_child(_finger_rig_root)

	for side: String in ["Right", "Left"]:
		var col: Color = Color(0.25, 0.95, 1.0, 1.0) if side == "Right" else Color(1.0, 0.45, 0.85, 1.0)
		for suf: String in FPIKPoseState.FINGER_BONE_SUFFIXES:
			var bname := StringName(side + suf)
			if _skeleton.find_bone(bname) < 0:
				continue
			var anchor := Node3D.new()
			anchor.name = String(bname) + "_Anchor"
			_finger_rig_root.add_child(anchor)

			var ctrl := Marker3D.new()
			ctrl.name = String(bname)
			anchor.add_child(ctrl)
			_attach_gizmo_ball(ctrl, col, 0.0085)
			_finger_rig_anchors[bname] = anchor
			_finger_rig_nodes[bname] = ctrl


func _read_finger_rig_gizmos() -> void:
	if _finger_rig_syncing or _finger_rig_nodes.is_empty():
		return
	for raw_bn in _finger_rig_nodes.keys():
		var bname: StringName = raw_bn as StringName
		var ctrl: Marker3D = _finger_rig_nodes[bname] as Marker3D
		if ctrl == null or not is_instance_valid(ctrl):
			continue
		var clamped: Vector3 = UpperBodyIKModifier3D.clamp_bone_offset_deg(bname, ctrl.rotation_degrees)
		if clamped.distance_squared_to(ctrl.rotation_degrees) > 0.001:
			ctrl.rotation_degrees = clamped
		if clamped.length_squared() > 0.001 or finger_bone_offsets_deg.has(bname):
			finger_bone_offsets_deg[bname] = clamped
	if _upper_body_mod != null:
		_upper_body_mod.finger_bone_offsets_deg = finger_bone_offsets_deg


func _sync_finger_rig_gizmo_positions() -> void:
	if _skeleton == null or _finger_rig_anchors.is_empty():
		return
	_finger_rig_syncing = true
	for raw_bn in _finger_rig_anchors.keys():
		var bname: StringName = raw_bn as StringName
		var anchor: Node3D = _finger_rig_anchors[bname] as Node3D
		var bidx: int = _skeleton.find_bone(bname)
		if anchor != null and is_instance_valid(anchor) and bidx >= 0:
			var bone_world: Transform3D = _skeleton.global_transform * _skeleton.get_bone_global_pose(bidx)
			var pidx: int = _skeleton.get_bone_parent(bidx)
			var parent_basis: Basis = bone_world.basis.orthonormalized()
			if pidx >= 0:
				parent_basis = (_skeleton.global_transform * _skeleton.get_bone_global_pose(pidx)).basis.orthonormalized()
			anchor.global_transform = Transform3D(parent_basis, bone_world.origin)
	_finger_rig_syncing = false


func _build_handle_gizmo_meshes() -> void:
	_attach_gizmo_ball(_r_target, Color(0.15, 0.92, 1.0, 1.0), 0.035)
	_attach_gizmo_ball(_l_target, Color(1.0, 0.35, 0.82, 1.0), 0.035)
	_attach_gizmo_ball(_r_pole, Color(1.0, 0.68, 0.16, 1.0), 0.028)
	_attach_gizmo_ball(_l_pole, Color(0.45, 1.0, 0.32, 1.0), 0.028)
	_update_handle_visuals()


func _attach_gizmo_ball(marker: Marker3D, col: Color, radius: float) -> void:
	if marker == null:
		return
	var existing: Node = marker.get_node_or_null("_GizmoVisual")
	if existing != null:
		return
	var mi := MeshInstance3D.new()
	mi.name = "_GizmoVisual"
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 8
	sm.rings = 4
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 2.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	mi.layers = 2 # Visivel no editor 3D, nao polui a camera 1a pessoa!
	marker.add_child(mi)


func _update_handle_visuals() -> void:
	for m in [_r_target, _l_target, _r_pole, _l_pole]:
		if m != null:
			var vis: Node3D = m.get_node_or_null("_GizmoVisual") as Node3D
			if vis != null:
				vis.visible = show_ik_handles
	for ctrl in _finger_rig_nodes.values():
		if ctrl is Node3D and is_instance_valid(ctrl):
			var fvis: Node3D = (ctrl as Node3D).get_node_or_null("_GizmoVisual") as Node3D
			if fvis != null:
				fvis.visible = show_ik_handles


func _sync_modifier_params() -> void:
	if _upper_body_mod != null:
		_upper_body_mod.right_grip = right_grip
		_upper_body_mod.left_grip = left_grip
		_upper_body_mod.right_finger_pose = right_finger_pose
		_upper_body_mod.left_finger_pose = left_finger_pose
		_upper_body_mod.use_custom_right_fingers = use_custom_right_fingers
		_upper_body_mod.use_custom_left_fingers = use_custom_left_fingers
		_upper_body_mod.right_finger_curls = right_finger_curls
		_upper_body_mod.left_finger_curls = left_finger_curls
		_upper_body_mod.right_finger_splays = right_finger_splays
		_upper_body_mod.left_finger_splays = left_finger_splays
		_upper_body_mod.use_hand_close_rig = use_hand_close_rig
		_upper_body_mod.right_hand_close = right_hand_close
		_upper_body_mod.left_hand_close = left_hand_close
		_upper_body_mod.finger_bone_offsets_deg = finger_bone_offsets_deg
	if _right_arm_ik != null:
		_right_arm_ik.influence = right_ik_weight
	if _left_arm_ik != null:
		_left_arm_ik.influence = left_ik_weight
	if _hands_rot_mod != null:
		_hands_rot_mod.right_weight = right_ik_weight
		_hands_rot_mod.left_weight = left_ik_weight
		_hands_rot_mod.influence = maxf(right_ik_weight, left_ik_weight)


func set_hand_close(is_right: bool, value: float) -> void:
	use_hand_close_rig = true
	var clamped: float = clampf(value, -0.35, 1.0)
	if is_right:
		right_hand_close = clamped
	else:
		left_hand_close = clamped
	_sync_modifier_params()


func set_finger_bone_offset(bone_name: StringName, offset_deg: Vector3) -> void:
	var clamped: Vector3 = UpperBodyIKModifier3D.clamp_bone_offset_deg(bone_name, offset_deg)
	finger_bone_offsets_deg[bone_name] = clamped
	var ctrl: Marker3D = _finger_rig_nodes.get(bone_name, null) as Marker3D
	if ctrl != null and is_instance_valid(ctrl):
		_finger_rig_syncing = true
		ctrl.rotation_degrees = clamped
		_finger_rig_syncing = false
	_sync_modifier_params()


func reset_finger_bone_offsets(side_prefix: String = "") -> void:
	if side_prefix.is_empty():
		finger_bone_offsets_deg.clear()
	else:
		for raw_k in finger_bone_offsets_deg.keys().duplicate():
			if String(raw_k).begins_with(side_prefix):
				finger_bone_offsets_deg.erase(raw_k)
	_finger_rig_syncing = true
	for raw_bn in _finger_rig_nodes.keys():
		var bname: StringName = raw_bn as StringName
		if side_prefix.is_empty() or String(bname).begins_with(side_prefix):
			var ctrl: Marker3D = _finger_rig_nodes[bname] as Marker3D
			if ctrl != null and is_instance_valid(ctrl):
				ctrl.rotation_degrees = Vector3.ZERO
	_finger_rig_syncing = false
	_sync_modifier_params()


func set_finger_value(is_right: bool, finger_key: StringName, curl: float, splay: float) -> void:
	if is_right:
		use_custom_right_fingers = true
		right_finger_curls[finger_key] = curl
		right_finger_splays[finger_key] = splay
	else:
		use_custom_left_fingers = true
		left_finger_curls[finger_key] = curl
		left_finger_splays[finger_key] = splay
	_sync_modifier_params()


func apply_pose(pose: FPIKPoseState) -> void:
	if pose == null:
		return
	_bind_stage_nodes()
	if _r_target != null:
		_r_target.position = pose.right_hand_pos
		_r_target.rotation_degrees = pose.right_hand_rot_deg
	if _l_target != null:
		_l_target.position = pose.left_hand_pos
		_l_target.rotation_degrees = pose.left_hand_rot_deg
	if _r_pole != null:
		_r_pole.position = pose.right_elbow_pos
	if _l_pole != null:
		_l_pole.position = pose.left_elbow_pos
	right_ik_weight = pose.right_ik_weight
	left_ik_weight = pose.left_ik_weight
	right_grip = pose.right_grip
	right_finger_pose = pose.right_finger_pose
	left_grip = pose.left_grip
	left_finger_pose = pose.left_finger_pose
	use_custom_right_fingers = pose.use_custom_right_fingers
	use_custom_left_fingers = pose.use_custom_left_fingers
	right_finger_curls = pose.right_finger_curls.duplicate()
	left_finger_curls = pose.left_finger_curls.duplicate()
	right_finger_splays = pose.right_finger_splays.duplicate()
	left_finger_splays = pose.left_finger_splays.duplicate()
	use_hand_close_rig = pose.use_hand_close_rig
	right_hand_close = pose.right_hand_close
	left_hand_close = pose.left_hand_close
	finger_bone_offsets_deg = pose.finger_bone_offsets_deg.duplicate()
	_finger_rig_syncing = true
	for raw_bn in _finger_rig_nodes.keys():
		var bname: StringName = raw_bn as StringName
		var ctrl: Marker3D = _finger_rig_nodes[bname] as Marker3D
		if ctrl != null and is_instance_valid(ctrl):
			ctrl.rotation_degrees = finger_bone_offsets_deg.get(bname, Vector3.ZERO) as Vector3
	_finger_rig_syncing = false
	item_pos_offset = pose.item_pos_offset
	item_rot_offset_deg = pose.item_rot_offset_deg
	camera_punch_deg = pose.camera_punch_deg
	_sync_modifier_params()
	_last_handle_hash = _compute_handle_hash()


func capture_pose() -> FPIKPoseState:
	_bind_stage_nodes()
	var p := FPIKPoseState.new()
	if _r_target != null:
		p.right_hand_pos = _r_target.position
		p.right_hand_rot_deg = _r_target.rotation_degrees
	if _l_target != null:
		p.left_hand_pos = _l_target.position
		p.left_hand_rot_deg = _l_target.rotation_degrees
	if _r_pole != null:
		p.right_elbow_pos = _r_pole.position
	if _l_pole != null:
		p.left_elbow_pos = _l_pole.position
	p.right_ik_weight = right_ik_weight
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


func bake_clip_to_animation(clip: FPIKAnimationClip) -> Animation:
	if clip == null or _skeleton == null:
		return null
	var anim := Animation.new()
	var dur: float = maxf(clip.duration_sec, 0.1)
	var step: float = 1.0 / float(maxi(12, clip.fps))
	anim.length = dur
	anim.loop_mode = Animation.LOOP_LINEAR if clip.loop else Animation.LOOP_NONE

	var sk_name: String = String(_skeleton.name)
	var bone_tracks: Dictionary = {} # bone_idx -> track_idx
	for bi: int in range(_skeleton.get_bone_count()):
		var bname: String = String(_skeleton.get_bone_name(bi))
		if bname.begins_with("Right") or bname.begins_with("Left") or bname in ["Spine", "Chest", "UpperChest", "Neck", "Head"]:
			var ti: int = anim.add_track(Animation.TYPE_ROTATION_3D)
			anim.track_set_path(ti, NodePath("%s:%s" % [sk_name, bname]))
			bone_tracks[bi] = ti

	var saved_pose: FPIKPoseState = capture_pose()
	var sample_count: int = maxi(2, int(ceil(dur / step)) + 1)
	var prev_mode: Skeleton3D.ModifierCallbackModeProcess = _skeleton.modifier_callback_mode_process
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	var captured_rots: Dictionary = {}
	var cap_cb := func() -> void:
		captured_rots.clear()
		for bi in bone_tracks.keys():
			captured_rots[bi] = _skeleton.get_bone_pose_rotation(int(bi)).normalized()
	_skeleton.skeleton_updated.connect(cap_cb)
	for si: int in range(sample_count):
		var t: float = minf(float(si) * step, dur)
		apply_pose(clip.sample(t))
		_skeleton.advance(0.0)
		for bi in bone_tracks.keys():
			var ti: int = int(bone_tracks[bi])
			var q: Quaternion = captured_rots.get(bi, _skeleton.get_bone_pose_rotation(int(bi))).normalized()
			anim.rotation_track_insert_key(ti, t, q)
	if _skeleton.skeleton_updated.is_connected(cap_cb):
		_skeleton.skeleton_updated.disconnect(cap_cb)
	_skeleton.modifier_callback_mode_process = prev_mode

	apply_pose(saved_pose)
	return anim


func poll_handles_moved() -> bool:
	var h: int = _compute_handle_hash()
	if h != _last_handle_hash:
		_last_handle_hash = h
		return true
	return false


func _compute_handle_hash() -> int:
	var acc: int = 17
	for m in [_r_target, _l_target, _r_pole, _l_pole]:
		if m != null:
			acc = hash([acc, m.position.snapped(Vector3(0.0005, 0.0005, 0.0005)), m.rotation_degrees.snapped(Vector3(0.05, 0.05, 0.05))])
	for ctrl in _finger_rig_nodes.values():
		if ctrl is Marker3D and is_instance_valid(ctrl):
			acc = hash([acc, (ctrl as Marker3D).rotation_degrees.snapped(Vector3(0.1, 0.1, 0.1))])
	return acc


func equip_preview_item(scene_path: String) -> void:
	clear_preview_item()
	if scene_path.is_empty() or _preview_item_root == null or not ResourceLoader.exists(scene_path):
		return
	var ps: PackedScene = load(scene_path) as PackedScene
	if ps == null:
		return
	var inst: Node = ps.instantiate()
	if inst is RigidBody3D:
		(inst as RigidBody3D).freeze = true
		(inst as RigidBody3D).collision_layer = 0
		(inst as RigidBody3D).collision_mask = 0
	if inst is Node3D:
		_preview_item_root.add_child(inst)
		(inst as Node3D).position = Vector3.ZERO
		(inst as Node3D).rotation = Vector3.ZERO
		_equipped_item_path = scene_path


func clear_preview_item() -> void:
	_equipped_item_path = ""
	if _preview_item_root == null:
		return
	for c in _preview_item_root.get_children():
		c.queue_free()


func get_preview_camera() -> Camera3D:
	return _preview_cam
