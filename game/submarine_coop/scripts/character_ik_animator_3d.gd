class_name CharacterIKAnimator3D
extends Node3D
## Controlador modular de Animações + Full Hand IK para o MainCharacter.
## - Executa AnimationTree (Idle, Walk, Jog, Jump, Swim, Driving) a partir da locomoção real.
## - Mantém ambas as mãos sempre visíveis e presas à câmera do jogador via TwoBoneIK3D + CopyTransformModifier3D.
## - Estende os braços por IK até objetos ao interagir ([E]) e segura itens físicos com curvatura de dedos.
## - Replica estado de locomoção, pitch da cabeça/tronco, alvos IK das mãos e ações em multiplayer.

const MAIN_CHARACTER_SCENE := preload("res://assets/models/characters/MainCharacter.glb")
const HUMANOID_ANIM_LIB := preload("res://assets/animations/humanoid_animations.res")
const MAIN_CHARACTER_MAT := preload("res://assets/materials/mat_main_character.tres")
const MAIN_CHARACTER_EYE_MAT := preload("res://assets/materials/mat_main_character.tres")

const CLIP_HOLD_ONE_HAND: FPIKAnimationClip = preload("res://game/submarine_coop/data/fp_animations/fp_hold_one_hand.tres")
const CLIP_HOLD_WEAPON_RANGED: FPIKAnimationClip = preload("res://game/submarine_coop/data/fp_animations/fp_hold_weapon_ranged.tres")
const CLIP_HOLD_WEAPON_HEAVY: FPIKAnimationClip = preload("res://game/submarine_coop/data/fp_animations/fp_hold_weapon_heavy.tres")
const CLIP_HOLD_WEAPON_MELEE: FPIKAnimationClip = preload("res://game/submarine_coop/data/fp_animations/fp_hold_weapon_melee.tres")
const CLIP_HOLD_TWO_HAND_HEAVY: FPIKAnimationClip = preload("res://game/submarine_coop/data/fp_animations/fp_hold_two_hand_heavy.tres")
const CLIP_EQUIP_DRAW: FPIKAnimationClip = preload("res://game/submarine_coop/data/fp_animations/fp_equip_draw.tres")
const CLIP_WEAPON_FIRE_RECOIL: FPIKAnimationClip = preload("res://game/submarine_coop/data/fp_animations/fp_weapon_fire_recoil.tres")
const CLIP_WEAPON_FIRE_HEAVY: FPIKAnimationClip = preload("res://game/submarine_coop/data/fp_animations/fp_weapon_fire_heavy.tres")
const CLIP_WEAPON_MELEE_SWING: FPIKAnimationClip = preload("res://game/submarine_coop/data/fp_animations/fp_weapon_melee_swing.tres")
const CLIP_WEAPON_RELOAD: FPIKAnimationClip = preload("res://game/submarine_coop/data/fp_animations/fp_weapon_reload.tres")
const CLIP_USE_TOOL: FPIKAnimationClip = preload("res://game/submarine_coop/data/fp_animations/fp_use_tool.tres")

const HEAD_MESH_NAMES: PackedStringArray = ["Mesh_Head", "Head", "Hair", "Eyes", "Mouth", "Teeth", "head2", "eye_L", "eye_R_001", "teeth", "tonge"]
const EYE_MESH_NAMES: PackedStringArray = ["Eyes", "eye_L", "eye_R_001"]
const TEXTURED_MESH_NAMES: PackedStringArray = ["Mesh_Head", "Head", "Hair", "Eyes", "Mouth", "Teeth", "Body", "Cloth_Shirt", "Cloth_Belt", "Cloth_Pants", "Cloth_Boots", "Cloth_Wristband", "apnts", "arms", "feet_L", "foot_l", "head2", "shirt", "shoe_L", "shoe_R", "teeth", "tonge"]

enum LocomotionState {
	GROUND = 0,
	AIR = 1,
	SWIM = 2,
	PILOT = 3,
}

signal emote_triggered(emote_type: int, title: String)
signal fp_animation_event(event_name: StringName, payload: String, clip: FPIKAnimationClip)

enum ActionGesture {
	NONE = 0,
	INTERACT_TAP = 1,
	GRAB = 2,
	DROP = 3,
	THROW = 4,
	USE_ITEM = 5,
	EMOTE_WAVE = 10,
	EMOTE_THUMBS_UP = 11,
	EMOTE_POINT = 12,
	EMOTE_SALUTE = 13,
	EMOTE_PEACE = 14,
	EMOTE_CHEER = 15,
}

const DEFAULT_EMOTE_DURATION := 1.85
const LEFT_PALM_CENTER_IN_HAND := Vector3(-0.012, 0.056, 0.024)
const WEAPON_STANCE_SHIFT_CAM := Vector3(-0.085, 0.015, 0.145)
const WEAPON_TWO_HAND_PHYS_REACH_M := 0.368
const HAND_EMOTE_ORDER: Array[int] = [
	ActionGesture.EMOTE_WAVE,
	ActionGesture.EMOTE_THUMBS_UP,
	ActionGesture.EMOTE_POINT,
	ActionGesture.EMOTE_SALUTE,
	ActionGesture.EMOTE_PEACE,
	ActionGesture.EMOTE_CHEER,
]

@export_group("Referências do Jogador")
@export var character: ModularFPCharacter
@export var head_pivot: Node3D
@export var head_camera: Camera3D
@export var ray_interactor: RayInteractor3D
@export var hand_holder: PhysicsHandHolder3D
@export var fp_controller: PlayerFPController

@export_group("Configuração Visual & IK")
@export var model_scale: float = 1.0
@export var model_offset: Vector3 = Vector3(0.0, 0.0, -0.13)
@export var max_arm_reach_m: float = 0.49
@export var camera_hand_right_idle: Vector3 = Vector3(0.23, -0.19, -0.315)
@export var camera_hand_left_idle: Vector3 = Vector3(-0.23, -0.19, -0.315)
@export var ik_smooth_speed: float = 18.0
@export var remote_sync_lerp_speed: float = 16.0

@export_group("Câmera Seguindo Cabeça")
@export var follow_head_enabled: bool = true
@export var head_follow_weight: Vector3 = Vector3(0.95, 0.96, 1.0)
@export var head_follow_damping: float = 14.0
@export_range(0.5, 1.5, 0.02) var head_follow_damping_ratio: float = 0.92
@export var head_follow_max_offset: Vector3 = Vector3(0.12, 0.28, 0.36)
@export var head_follow_max_back_z: float = 0.025
@export var head_follow_max_lag: float = 0.045
@export var head_follow_wall_margin: float = 0.13
@export var head_follow_max_speed: float = 3.60
@export var head_follow_roll_weight: float = 0.32
@export var head_follow_max_roll_deg: float = 2.8

# === Propriedades replicadas via NetworkSync (MultiplayerSynchronizer) ===
@export var sync_locomotion_state: int = LocomotionState.GROUND
@export var sync_local_velocity: Vector3 = Vector3.ZERO
@export var sync_look_pitch: float = 0.0
@export var sync_right_target_pos: Vector3 = Vector3(0.23, 1.30, -0.445)
@export var sync_right_target_rot: Vector3 = Vector3.ZERO
@export var sync_left_target_pos: Vector3 = Vector3(-0.23, 1.30, -0.445)
@export var sync_left_target_rot: Vector3 = Vector3.ZERO
@export var sync_right_grip: float = 0.0
@export var sync_left_grip: float = 0.0
@export var sync_right_ik_influence: float = 1.0
@export var sync_left_ik_influence: float = 1.0
@export var sync_action_seq: int = 0
@export var sync_action_type: int = ActionGesture.NONE
@export var sync_voice_level: float = 0.0

var _model_root: Node3D
var _skeleton: Skeleton3D
var _idx_upper_arm_r: int = -1
var _idx_upper_arm_l: int = -1
var _idx_head: int = -1
var _anim_player: AnimationPlayer
var _anim_tree: AnimationTree
var _state_machine: AnimationNodeStateMachinePlayback

var _upper_body_mod: UpperBodyIKModifier3D
var _right_arm_ik: TwoBoneIK3D
var _left_arm_ik: TwoBoneIK3D
var _hands_rot_mod: CopyTransformModifier3D

var _right_hand_target: Marker3D
var _left_hand_target: Marker3D
var _right_elbow_pole: Marker3D
var _left_elbow_pole: Marker3D
var _right_hand_socket: BoneAttachment3D
var _hand_item_mount: Node3D
var _left_hand_socket: BoneAttachment3D
var _right_upper_arm_socket: BoneAttachment3D
var _left_upper_arm_socket: BoneAttachment3D
var _socket_to_palm_xf: Transform3D = Transform3D.IDENTITY
var _holding_weapon_two_handed: bool = false
var _active_hold_item_id: int = 0
var _hooked_weapon: ModularWeapon3D = null
var _last_use_anim_sec: float = -10.0
var _active_anim_item_pos_offset: Vector3 = Vector3.ZERO
var _active_anim_item_rot_deg: Vector3 = Vector3.ZERO
var _active_anim_r_elbow_rig: Vector3 = Vector3.ZERO
var _active_anim_l_elbow_rig: Vector3 = Vector3.ZERO
var _has_anim_elbows: bool = false

var _head_meshes: Array[MeshInstance3D] = []
var _body_meshes: Array[MeshInstance3D] = []
var _collar_cap_mesh: MeshInstance3D = null

var _time: float = 0.0
var _walk_bob_phase: float = 0.0
var _prev_yaw: float = 0.0
var _prev_pitch: float = 0.0
var _sway_offset: Vector2 = Vector2.ZERO

var _is_primary_interacting: bool = false
var _action_timer: float = 0.0
var _action_duration: float = 0.28
var _active_gesture: int = ActionGesture.NONE
var _last_seen_action_seq: int = 0
var _emote_cycle_idx: int = 0
var _voice_speaking_level: float = 0.0
var _desired_r_finger_pose: int = UpperBodyIKModifier3D.HandFingerPose.POSE_DEFAULT_GRIP
var _desired_l_finger_pose: int = UpperBodyIKModifier3D.HandFingerPose.POSE_DEFAULT_GRIP
var _fp_mixer: FPIKBlendMixer = null

var _right_target_pos_cur: Vector3 = Vector3(0.21, 1.39, -0.40)
var _right_target_quat_cur: Quaternion = Quaternion.IDENTITY
var _left_target_pos_cur: Vector3 = Vector3(-0.21, 1.39, -0.40)
var _left_target_quat_cur: Quaternion = Quaternion.IDENTITY
var _right_grip_cur: float = 0.0
var _left_grip_cur: float = 0.0
var _tracked_held_item_id: int = 0
var _held_grip_rest_in_body: Transform3D = Transform3D.IDENTITY

var _head_pivot_base_pos: Vector3 = Vector3(0.0, 1.49, -0.13)
var _head_idle_origin_in_parent: Vector3 = Vector3.ZERO
var _eye_offset_in_head_bone: Vector3 = Vector3.ZERO
var _head_idle_basis_inv: Basis = Basis.IDENTITY
var _head_anchor_warmup: int = 0
var _head_anchor_calibrated: bool = false
var _head_follow_offset_cur: Vector3 = Vector3.ZERO
var _head_follow_vel: Vector3 = Vector3.ZERO
var _head_follow_roll_cur: float = 0.0
var _pending_follow_delta: float = 0.0
var _wall_body_fade_cur: float = 0.0
var _wall_probe_shape: SphereShape3D = null
var _wall_probe_query: PhysicsShapeQueryParameters3D = null

static var _cached_arms_source: Mesh = null
static var _cached_arms_skinned: ArrayMesh = null


func _ready() -> void:
	if head_pivot != null:
		_head_pivot_base_pos = head_pivot.position
	_build_character_rig()
	_build_animation_tree()
	_connect_signals()
	refresh_visibility_for_authority(_is_local_authority())

	if hand_holder != null:
		hand_holder.socket_driven = true
		if _hand_item_mount != null and hand_holder.has_method(&"set_hand_socket"):
			hand_holder.set_hand_socket(_hand_item_mount)

	if character != null:
		_prev_yaw = character.rotation.y
	if head_pivot != null:
		_prev_pitch = head_pivot.rotation.x


func get_head_follow_offset() -> Vector3:
	return _head_follow_offset_cur


func _is_local_authority() -> bool:
	if not multiplayer.has_multiplayer_peer() or multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	if character != null:
		return character.is_multiplayer_authority()
	return is_multiplayer_authority()


func _build_character_rig() -> void:
	_model_root = MAIN_CHARACTER_SCENE.instantiate() as Node3D
	_model_root.name = "MainCharacterModel"
	_model_root.position = model_offset
	_model_root.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	_model_root.scale = Vector3.ONE * model_scale
	add_child(_model_root)

	# Desativa luz embutida do FBX se existir
	var stray_light := _model_root.find_child("Light", true, false)
	if stray_light is Node3D:
		(stray_light as Node3D).visible = false

	_skeleton = _model_root.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if _skeleton == null:
		var skels := _model_root.find_children("*", "Skeleton3D", true, false)
		if not skels.is_empty():
			var arm_parent := _model_root.find_child("GeneralSkeleton", true, false)
			if arm_parent != null and arm_parent != skels[0]:
				arm_parent.name = "GeneralSkeletonRoot"
			_skeleton = skels[0] as Skeleton3D
			_skeleton.name = "GeneralSkeleton"
	if _skeleton == null:
		push_error("CharacterIKAnimator3D: GeneralSkeleton não encontrado em MainCharacterLowPoly.glb")
		return
	var hips_idx := _skeleton.find_bone(&"Hips")
	if hips_idx >= 0:
		var hips_y := _skeleton.get_bone_global_rest(hips_idx).origin.y
		if hips_y > 0.05:
			_skeleton.motion_scale = hips_y
	_skeleton.unique_name_in_owner = true
	_idx_upper_arm_r = _skeleton.find_bone(&"RightUpperArm")
	_idx_upper_arm_l = _skeleton.find_bone(&"LeftUpperArm")
	_idx_head = _skeleton.find_bone(&"Head")
	_ensure_skinned_arms_mesh()

	_head_meshes.clear()
	_body_meshes.clear()
	for node in _model_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null:
			continue
		# Os meshes FBX usam escala 0.01 compensada no Skin bind pose; sem lod_bias máximo,
		# a câmera seleciona LODs extremamente baixos conforme o ângulo de visão.
		mi.lod_bias = 128.0
		mi.extra_cull_margin = 2.0
		if TEXTURED_MESH_NAMES.has(mi.name):
			mi.material_override = MAIN_CHARACTER_MAT
		elif EYE_MESH_NAMES.has(mi.name):
			mi.material_override = MAIN_CHARACTER_EYE_MAT
		if HEAD_MESH_NAMES.has(mi.name):
			_head_meshes.append(mi)
		else:
			_body_meshes.append(mi)

	# Markers de alvo/polo no espaço local de MainCharacterRig (idêntico ao PlayerMechanic)
	_right_hand_target = Marker3D.new()
	_right_hand_target.name = "RightHandIKTarget"
	add_child(_right_hand_target)
	_right_hand_target.position = sync_right_target_pos

	_left_hand_target = Marker3D.new()
	_left_hand_target.name = "LeftHandIKTarget"
	add_child(_left_hand_target)
	_left_hand_target.position = sync_left_target_pos

	_right_elbow_pole = Marker3D.new()
	_right_elbow_pole.name = "RightElbowPole"
	add_child(_right_elbow_pole)
	_right_elbow_pole.position = Vector3(0.42, 0.72, 0.26)

	_left_elbow_pole = Marker3D.new()
	_left_elbow_pole.name = "LeftElbowPole"
	add_child(_left_elbow_pole)
	_left_elbow_pole.position = Vector3(-0.42, 0.72, 0.26)

	if _skeleton != null:
		_right_hand_socket = BoneAttachment3D.new()
		_right_hand_socket.name = "RightHandSocket"
		_right_hand_socket.bone_name = &"RightHand"
		_skeleton.add_child(_right_hand_socket)

		_hand_item_mount = Node3D.new()
		_hand_item_mount.name = "HandItemMount"
		_right_hand_socket.add_child(_hand_item_mount)

	if _skeleton.find_bone(&"LeftHand") >= 0:
		_left_hand_socket = BoneAttachment3D.new()
		_left_hand_socket.name = "LeftHandSocket"
		_left_hand_socket.bone_name = &"LeftHand"
		_skeleton.add_child(_left_hand_socket)

	if _idx_upper_arm_r >= 0:
		_right_upper_arm_socket = BoneAttachment3D.new()
		_right_upper_arm_socket.name = "RightUpperArmSocket"
		_right_upper_arm_socket.bone_name = &"RightUpperArm"
		_skeleton.add_child(_right_upper_arm_socket)

	if _idx_upper_arm_l >= 0:
		_left_upper_arm_socket = BoneAttachment3D.new()
		_left_upper_arm_socket.name = "LeftUpperArmSocket"
		_left_upper_arm_socket.bone_name = &"LeftUpperArm"
		_skeleton.add_child(_left_upper_arm_socket)

	# Fecha discretamente a abertura interna da gola em 1ª pessoa (sem vazar para fora da camisa)
	var collar_bone := &"Neck" if _skeleton.find_bone(&"Neck") >= 0 else &"UpperChest"
	if _skeleton.find_bone(collar_bone) >= 0:
		var collar_attach := BoneAttachment3D.new()
		collar_attach.name = "NeckCollarCap"
		collar_attach.bone_name = collar_bone
		_skeleton.add_child(collar_attach)
		var cap_mesh := MeshInstance3D.new()
		var cap_cyl := CylinderMesh.new()
		cap_cyl.top_radius = 0.029
		cap_cyl.bottom_radius = 0.034
		cap_cyl.height = 0.024
		cap_mesh.mesh = cap_cyl
		var cap_mat := MAIN_CHARACTER_MAT.duplicate() as ShaderMaterial
		if cap_mat != null:
			var white_img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
			white_img.set_pixel(0, 0, Color.WHITE)
			cap_mat.set_shader_parameter(&"use_pbr_maps", 0.0)
			cap_mat.set_shader_parameter(&"albedo_tex", ImageTexture.create_from_image(white_img))
			cap_mat.set_shader_parameter(&"tint_color", Color(0.56, 0.40, 0.33, 1.0))
			cap_mat.set_shader_parameter(&"char_roughness", 0.96)
			cap_mesh.material_override = cap_mat
		cap_mesh.position = Vector3(0.0, -0.015, -0.002)
		cap_mesh.layers = 1
		collar_attach.add_child(cap_mesh)
		_collar_cap_mesh = cap_mesh

	# Ordem da pilha de SkeletonModifier3D:
	# 1. UpperBodyIKModifier3D (coluna/pescoço/cabeça + clavículas + dedos)
	# 2. RightArmIK (TwoBoneIK3D)
	# 3. LeftArmIK (TwoBoneIK3D)
	# 4. HandsRotationMod (CopyTransformModifier3D - rotação das mãos/pulsos)
	_upper_body_mod = UpperBodyIKModifier3D.new()
	_upper_body_mod.name = "UpperBodyIKMod"
	_upper_body_mod.active = true
	_upper_body_mod.influence = 1.0
	_skeleton.add_child(_upper_body_mod)

	_right_arm_ik = TwoBoneIK3D.new()
	_right_arm_ik.name = "RightArmIK"
	_skeleton.add_child(_right_arm_ik)
	_right_arm_ik.setting_count = 1
	_right_arm_ik.set_root_bone_name(0, &"RightUpperArm")
	_right_arm_ik.set_middle_bone_name(0, &"RightLowerArm")
	_right_arm_ik.set_end_bone_name(0, &"RightHand")
	_right_arm_ik.set_target_node(0, _right_arm_ik.get_path_to(_right_hand_target))
	_right_arm_ik.set_pole_node(0, _right_arm_ik.get_path_to(_right_elbow_pole))
	_right_arm_ik.set_pole_direction(0, SkeletonModifier3D.SECONDARY_DIRECTION_MINUS_Z)
	_right_arm_ik.active = true
	_right_arm_ik.influence = 1.0

	_left_arm_ik = TwoBoneIK3D.new()
	_left_arm_ik.name = "LeftArmIK"
	_skeleton.add_child(_left_arm_ik)
	_left_arm_ik.setting_count = 1
	_left_arm_ik.set_root_bone_name(0, &"LeftUpperArm")
	_left_arm_ik.set_middle_bone_name(0, &"LeftLowerArm")
	_left_arm_ik.set_end_bone_name(0, &"LeftHand")
	_left_arm_ik.set_target_node(0, _left_arm_ik.get_path_to(_left_hand_target))
	_left_arm_ik.set_pole_node(0, _left_arm_ik.get_path_to(_left_elbow_pole))
	_left_arm_ik.set_pole_direction(0, SkeletonModifier3D.SECONDARY_DIRECTION_MINUS_Z)
	_left_arm_ik.active = true
	_left_arm_ik.influence = 1.0

	_hands_rot_mod = CopyTransformModifier3D.new()
	_hands_rot_mod.name = "HandsRotationMod"
	_skeleton.add_child(_hands_rot_mod)
	_hands_rot_mod.setting_count = 2
	_hands_rot_mod.set(&"settings/0/apply_bone_name", "RightHand")
	_hands_rot_mod.set(&"settings/0/reference_type", 1)
	_hands_rot_mod.set(&"settings/0/reference_node", _hands_rot_mod.get_path_to(_right_hand_target))
	_hands_rot_mod.set_copy_position(0, false)
	_hands_rot_mod.set_copy_rotation(0, true)
	_hands_rot_mod.set_copy_scale(0, false)
	_hands_rot_mod.set(&"settings/1/apply_bone_name", "LeftHand")
	_hands_rot_mod.set(&"settings/1/reference_type", 1)
	_hands_rot_mod.set(&"settings/1/reference_node", _hands_rot_mod.get_path_to(_left_hand_target))
	_hands_rot_mod.set_copy_position(1, false)
	_hands_rot_mod.set_copy_rotation(1, true)
	_hands_rot_mod.set_copy_scale(1, false)
	_hands_rot_mod.active = true
	_hands_rot_mod.influence = 1.0


func _ensure_skinned_arms_mesh() -> void:
	if _model_root == null or _skeleton == null:
		return
	var arms := _model_root.find_child("arms", true, false) as MeshInstance3D
	if arms == null or arms.mesh == null or arms.mesh.get_surface_count() == 0:
		return
	var has_bones := arms.mesh.surface_get_arrays(0)[Mesh.ARRAY_BONES] != null
	if arms.get_parent() == _skeleton and arms.skin != null and has_bones:
		return

	var ref_skin: Skin = null
	for child in _skeleton.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).skin != null:
			ref_skin = (child as MeshInstance3D).skin
			break
	if ref_skin == null:
		return

	if arms.get_parent() != _skeleton:
		if arms.get_parent() != null:
			arms.get_parent().remove_child(arms)
		_skeleton.add_child(arms)
	arms.transform = Transform3D.IDENTITY
	if not has_bones:
		arms.mesh = _get_or_build_skinned_arms_mesh(arms.mesh, _skeleton, ref_skin)
	arms.skin = ref_skin
	arms.skeleton = NodePath("..")
	arms.visible = true


## Constrói (com cache estático) pesos de skin por cápsula/segmento quando o mesh `arms`
## do FBX foi exportado sem deformação de ossos.
static func _get_or_build_skinned_arms_mesh(source_mesh: Mesh, sk: Skeleton3D, skin: Skin) -> ArrayMesh:
	if _cached_arms_source == source_mesh and _cached_arms_skinned != null:
		return _cached_arms_skinned
	var skinned := _build_skinned_arms_mesh(source_mesh, sk, skin)
	_cached_arms_source = source_mesh
	_cached_arms_skinned = skinned
	return skinned


static func _build_arm_bone_segments(sk: Skeleton3D, skin: Skin) -> Array[Dictionary]:
	const ARM_PREFIXES := ["Left", "Right"]
	const ARM_SUFFIXES := [
		"Shoulder", "UpperArm", "LowerArm", "Hand",
		"ThumbMetacarpal", "ThumbProximal", "ThumbDistal",
		"IndexProximal", "IndexIntermediate", "IndexDistal",
		"MiddleProximal", "MiddleIntermediate", "MiddleDistal",
		"RingProximal", "RingIntermediate", "RingDistal",
		"LittleProximal", "LittleIntermediate", "LittleDistal",
	]
	var name_to_bind := {}
	for i in skin.get_bind_count():
		name_to_bind[String(skin.get_bind_name(i))] = i

	var segs: Array[Dictionary] = []
	for side in ARM_PREFIXES:
		for suf in ARM_SUFFIXES:
			var bname: String = side + suf
			if not name_to_bind.has(bname):
				continue
			var bi: int = int(name_to_bind[bname])
			var bidx := sk.find_bone(bname)
			var head_pos := skin.get_bind_pose(bi).affine_inverse().origin
			var child_positions: Array[Vector3] = []
			if bidx >= 0:
				for cidx in sk.get_bone_children(bidx):
					var cname := String(sk.get_bone_name(cidx))
					if name_to_bind.has(cname):
						child_positions.append(skin.get_bind_pose(int(name_to_bind[cname])).affine_inverse().origin)

			var tail_pos := head_pos
			if child_positions.size() == 1:
				tail_pos = child_positions[0]
			elif child_positions.size() > 1:
				var avg := Vector3.ZERO
				for cp in child_positions:
					avg += cp
				tail_pos = avg / float(child_positions.size())
			elif bidx >= 0:
				var pidx := sk.get_bone_parent(bidx)
				if pidx >= 0:
					var pname := String(sk.get_bone_name(pidx))
					if name_to_bind.has(pname):
						var ppos := skin.get_bind_pose(int(name_to_bind[pname])).affine_inverse().origin
						tail_pos = head_pos + (head_pos - ppos) * 0.85

			segs.append({
				"bind": bi,
				"a": head_pos,
				"b": tail_pos,
				"is_left": side == "Left",
				"is_palm": suf == "Hand",
			})
	return segs


static func _build_skinned_arms_mesh(source_mesh: Mesh, sk: Skeleton3D, skin: Skin) -> ArrayMesh:
	var src_arr := source_mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = src_arr[Mesh.ARRAY_VERTEX]
	var segs := _build_arm_bone_segments(sk, skin)
	if verts.is_empty() or segs.is_empty():
		return source_mesh as ArrayMesh

	var bone_arr := PackedInt32Array()
	var weight_arr := PackedFloat32Array()
	bone_arr.resize(verts.size() * 4)
	weight_arr.resize(verts.size() * 4)

	for vi in verts.size():
		var v := verts[vi]
		var left_side := v.x >= 0.0
		var d0 := 1e9
		var d1 := 1e9
		var d2 := 1e9
		var d3 := 1e9
		var b0 := 0
		var b1 := 0
		var b2 := 0
		var b3 := 0
		for seg in segs:
			if bool(seg["is_left"]) != left_side:
				continue
			var a: Vector3 = seg["a"]
			var b: Vector3 = seg["b"]
			var ab := b - a
			var len2 := ab.length_squared()
			var t := 0.0 if len2 < 1e-12 else clampf((v - a).dot(ab) / len2, 0.0, 1.0)
			if bool(seg["is_palm"]):
				t = clampf(t, 0.0, 0.85)
			var d := v.distance_to(a + ab * t)
			var bi: int = int(seg["bind"])
			if d < d0:
				d3 = d2; b3 = b2
				d2 = d1; b2 = b1
				d1 = d0; b1 = b0
				d0 = d;  b0 = bi
			elif d < d1:
				d3 = d2; b3 = b2
				d2 = d1; b2 = b1
				d1 = d;  b1 = bi
			elif d < d2:
				d3 = d2; b3 = b2
				d2 = d;  b2 = bi
			elif d < d3:
				d3 = d;  b3 = bi

		var safe_d0 := maxf(d0, 1e-6)
		var sigma := maxf(safe_d0 * 0.45, 0.000045)
		var w0 := 1.0
		var w1 := exp(-pow((d1 - safe_d0) / sigma, 2.0) * 1.8) if d1 <= safe_d0 * 2.1 else 0.0
		var w2 := exp(-pow((d2 - safe_d0) / sigma, 2.0) * 1.8) if d2 <= safe_d0 * 2.1 else 0.0
		var w3 := exp(-pow((d3 - safe_d0) / sigma, 2.0) * 1.8) if d3 <= safe_d0 * 2.1 else 0.0
		var w_sum := w0 + w1 + w2 + w3
		var base_idx := vi * 4
		bone_arr[base_idx] = b0
		bone_arr[base_idx + 1] = b1
		bone_arr[base_idx + 2] = b2
		bone_arr[base_idx + 3] = b3
		weight_arr[base_idx] = w0 / w_sum
		weight_arr[base_idx + 1] = w1 / w_sum
		weight_arr[base_idx + 2] = w2 / w_sum
		weight_arr[base_idx + 3] = w3 / w_sum

	var new_arr := []
	new_arr.resize(Mesh.ARRAY_MAX)
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
		if src_arr[slot] != null:
			new_arr[slot] = src_arr[slot]
	new_arr[Mesh.ARRAY_BONES] = bone_arr
	new_arr[Mesh.ARRAY_WEIGHTS] = weight_arr

	var new_mesh := ArrayMesh.new()
	new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, new_arr)
	return new_mesh


func _make_strafe_animation(src_anim: Animation, yaw_deg: float) -> Animation:
	var anim := src_anim.duplicate(true) as Animation
	var yaw_rad := deg_to_rad(yaw_deg)
	var yaw_q := Quaternion(Vector3.UP, yaw_rad)
	var chest_counter_q := Quaternion(Vector3.UP, -yaw_rad * 0.65)
	var upper_counter_q := Quaternion(Vector3.UP, -yaw_rad * 0.35)
	for ti in range(anim.get_track_count()):
		var tpath := String(anim.track_get_path(ti))
		var ttype := anim.track_get_type(ti)
		if tpath.ends_with(":Hips") and ttype == Animation.TYPE_POSITION_3D:
			for ki in range(anim.track_get_key_count(ti)):
				var p := anim.track_get_key_value(ti, ki) as Vector3
				var rot_p := yaw_q * Vector3(p.x, 0.0, p.z)
				anim.track_set_key_value(ti, ki, Vector3(rot_p.x, p.y, rot_p.z))
		elif tpath.ends_with(":Hips") and ttype == Animation.TYPE_ROTATION_3D:
			for ki in range(anim.track_get_key_count(ti)):
				var q := anim.track_get_key_value(ti, ki) as Quaternion
				anim.track_set_key_value(ti, ki, (yaw_q * q).normalized())
		elif tpath.ends_with(":Chest") and ttype == Animation.TYPE_ROTATION_3D:
			for ki in range(anim.track_get_key_count(ti)):
				var q := anim.track_get_key_value(ti, ki) as Quaternion
				anim.track_set_key_value(ti, ki, (chest_counter_q * q).normalized())
		elif tpath.ends_with(":UpperChest") and ttype == Animation.TYPE_ROTATION_3D:
			for ki in range(anim.track_get_key_count(ti)):
				var q := anim.track_get_key_value(ti, ki) as Quaternion
				anim.track_set_key_value(ti, ki, (upper_counter_q * q).normalized())
	return anim


func _make_reversed_animation(src_anim: Animation) -> Animation:
	var anim := src_anim.duplicate(true) as Animation
	var dur := anim.length
	for ti in range(anim.get_track_count()):
		var kcount := anim.track_get_key_count(ti)
		if kcount <= 1:
			continue
		var entries: Array[Dictionary] = []
		for ki in range(kcount):
			entries.append({
				"time": maxf(0.0, dur - anim.track_get_key_time(ti, ki)),
				"value": anim.track_get_key_value(ti, ki),
				"trans": anim.track_get_key_transition(ti, ki),
			})
		entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["time"] < b["time"])
		for ki in range(kcount - 1, -1, -1):
			anim.track_remove_key(ti, ki)
		for entry in entries:
			anim.track_insert_key(ti, entry["time"], entry["value"], entry["trans"])
	return anim


func _build_animation_tree() -> void:
	if _model_root == null or _skeleton == null:
		return

	_anim_player = AnimationPlayer.new()
	_anim_player.name = "CharacterAnimationPlayer"
	_model_root.add_child(_anim_player)
	var anim_lib := HUMANOID_ANIM_LIB.duplicate(true) as AnimationLibrary
	var walk_src := anim_lib.get_animation(&"Walk")
	var jog_src := anim_lib.get_animation(&"Jog_Fwd")
	if walk_src != null:
		anim_lib.add_animation(&"Strafe_Walk_L", _make_strafe_animation(walk_src, 72.0))
		anim_lib.add_animation(&"Strafe_Walk_R", _make_strafe_animation(walk_src, -72.0))
		anim_lib.add_animation(&"Walk_Back", _make_reversed_animation(walk_src))
	if jog_src != null:
		anim_lib.add_animation(&"Strafe_Jog_L", _make_strafe_animation(jog_src, 72.0))
		anim_lib.add_animation(&"Strafe_Jog_R", _make_strafe_animation(jog_src, -72.0))
		anim_lib.add_animation(&"Jog_Back", _make_reversed_animation(jog_src))
	_anim_player.add_animation_library("", anim_lib)

	var sm := AnimationNodeStateMachine.new()

	# Estado GROUND: BlendSpace2D (Frente/Ré/Strafe L/R) + TimeScale
	var ground_tree := AnimationNodeBlendTree.new()
	var ground_bs := AnimationNodeBlendSpace2D.new()
	ground_bs.min_space = Vector2(-1.0, -1.0)
	ground_bs.max_space = Vector2(1.0, 1.0)
	ground_bs.blend_mode = AnimationNodeBlendSpace2D.BLEND_MODE_INTERPOLATED

	var pts: Array[Array] = [
		[&"Idle", Vector2(0.0, 0.0)],
		[&"Walk", Vector2(0.0, 0.55)],
		[&"Jog_Fwd", Vector2(0.0, 1.0)],
		[&"Walk_Back", Vector2(0.0, -0.55)],
		[&"Jog_Back", Vector2(0.0, -1.0)],
		[&"Strafe_Walk_L", Vector2(-0.55, 0.0)],
		[&"Strafe_Walk_R", Vector2(0.55, 0.0)],
		[&"Strafe_Jog_L", Vector2(-1.0, 0.0)],
		[&"Strafe_Jog_R", Vector2(1.0, 0.0)],
	]
	for pt in pts:
		var aname: StringName = pt[0]
		if not anim_lib.has_animation(aname):
			continue
		var node_anim := AnimationNodeAnimation.new()
		node_anim.animation = aname
		ground_bs.add_blend_point(node_anim, pt[1])

	var ground_ts := AnimationNodeTimeScale.new()
	ground_tree.add_node(&"blend", ground_bs, Vector2(0, 0))
	ground_tree.add_node(&"timescale", ground_ts, Vector2(220, 0))
	ground_tree.connect_node(&"timescale", 0, &"blend")
	ground_tree.connect_node(&"output", 0, &"timescale")

	# Estado SWIM: BlendSpace1D (Swim_Idle -> Swim_Fwd)
	var swim_bs := AnimationNodeBlendSpace1D.new()
	swim_bs.min_space = 0.0
	swim_bs.max_space = 1.0
	var swim_idle := AnimationNodeAnimation.new()
	swim_idle.animation = &"Swim_Idle"
	var swim_fwd := AnimationNodeAnimation.new()
	swim_fwd.animation = &"Swim_Fwd"
	swim_bs.add_blend_point(swim_idle, 0.0)
	swim_bs.add_blend_point(swim_fwd, 1.0)

	var air_node := AnimationNodeAnimation.new()
	air_node.animation = &"Jump"

	var pilot_node := AnimationNodeAnimation.new()
	pilot_node.animation = &"Driving"

	sm.add_node(&"Ground", ground_tree, Vector2(120, 80))
	sm.add_node(&"Air", air_node, Vector2(360, 0))
	sm.add_node(&"Swim", swim_bs, Vector2(360, 160))
	sm.add_node(&"Pilot", pilot_node, Vector2(120, 220))

	var states := [&"Ground", &"Air", &"Swim", &"Pilot"]
	for from_s in states:
		for to_s in states:
			if from_s == to_s:
				continue
			var tr := AnimationNodeStateMachineTransition.new()
			tr.xfade_time = 0.16
			sm.add_transition(from_s, to_s, tr)

	var start_tr := AnimationNodeStateMachineTransition.new()
	start_tr.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	sm.add_transition(&"Start", &"Ground", start_tr)

	_anim_tree = AnimationTree.new()
	_anim_tree.name = "CharacterAnimationTree"
	_model_root.add_child(_anim_tree)
	_anim_tree.tree_root = sm
	_anim_tree.anim_player = _anim_tree.get_path_to(_anim_player)
	_anim_tree.active = true
	_state_machine = _anim_tree.get(&"parameters/playback") as AnimationNodeStateMachinePlayback


func _connect_signals() -> void:
	if _skeleton != null and not _skeleton.skeleton_updated.is_connected(_on_skeleton_updated):
		_skeleton.skeleton_updated.connect(_on_skeleton_updated)
	if hand_holder != null:
		if not hand_holder.item_grabbed.is_connected(_on_item_grabbed):
			hand_holder.item_grabbed.connect(_on_item_grabbed)
		if not hand_holder.item_dropped.is_connected(_on_item_dropped):
			hand_holder.item_dropped.connect(_on_item_dropped)
		if not hand_holder.item_thrown.is_connected(_on_item_thrown):
			hand_holder.item_thrown.connect(_on_item_thrown)
		if not hand_holder.slots_changed.is_connected(_on_slots_changed):
			hand_holder.slots_changed.connect(_on_slots_changed)


func refresh_visibility_for_authority(is_local: bool) -> void:
	# Cabeça fica na layer 2 (invisível na câmera 1ª pessoa local, visível aos amigos);
	# Braços, mãos e corpo ficam na layer 1 para sempre aparecerem na câmera!
	var head_layer := 2 if is_local else 1
	for mi in _head_meshes:
		if is_instance_valid(mi):
			mi.layers = head_layer
	for mi in _body_meshes:
		if is_instance_valid(mi):
			mi.layers = 1
	if is_instance_valid(_collar_cap_mesh):
		_collar_cap_mesh.visible = is_local
	if head_camera != null:
		var pp := head_camera.get_node_or_null("PostProcessCartoon") as MeshInstance3D
		if pp != null:
			pp.visible = is_local


func notify_primary_interact_started() -> void:
	_is_primary_interacting = true
	_trigger_gesture(ActionGesture.INTERACT_TAP, 0.28)


func notify_primary_interact_ended() -> void:
	_is_primary_interacting = false


func notify_use_held_item() -> void:
	if hand_holder != null and hand_holder.is_holding_item():
		_play_held_item_use_animation(hand_holder.held_item)
		return
	_trigger_gesture(ActionGesture.USE_ITEM, 0.26)


func notify_grab_or_drop_requested(was_holding: bool) -> void:
	if was_holding:
		_trigger_gesture(ActionGesture.DROP, 0.26)
	elif hand_holder == null or (not hand_holder.is_holding_item() and (ray_interactor == null or ray_interactor.focused_grabbable == null)):
		_trigger_gesture(ActionGesture.GRAB, 0.26)


func notify_throw_requested() -> void:
	_trigger_gesture(ActionGesture.THROW, 0.30)


func trigger_hand_emote(emote_type: int, duration: float = DEFAULT_EMOTE_DURATION) -> bool:
	if not _is_local_authority():
		return false
	if emote_type < ActionGesture.EMOTE_WAVE or emote_type > ActionGesture.EMOTE_CHEER:
		return false
	if fp_controller != null and fp_controller.bound_pilot_seat != null:
		return false
	if hand_holder != null and hand_holder.is_holding_item() and _is_two_handed_item(hand_holder.held_item):
		return false
	var dur := duration if duration > 0.0 else DEFAULT_EMOTE_DURATION
	_trigger_gesture(emote_type, dur)
	var idx := HAND_EMOTE_ORDER.find(emote_type)
	if idx >= 0:
		_emote_cycle_idx = (idx + 1) % HAND_EMOTE_ORDER.size()
	emote_triggered.emit(emote_type, get_emote_title(emote_type))
	return true


func cycle_next_hand_emote(duration: float = DEFAULT_EMOTE_DURATION) -> int:
	if HAND_EMOTE_ORDER.is_empty():
		return ActionGesture.NONE
	var chosen := HAND_EMOTE_ORDER[_emote_cycle_idx % HAND_EMOTE_ORDER.size()]
	if trigger_hand_emote(chosen, duration):
		return chosen
	return ActionGesture.NONE


func cancel_hand_emote() -> void:
	if _active_gesture >= ActionGesture.EMOTE_WAVE:
		_active_gesture = ActionGesture.NONE
		_action_timer = 0.0
		sync_action_type = ActionGesture.NONE
		_desired_r_finger_pose = UpperBodyIKModifier3D.HandFingerPose.POSE_DEFAULT_GRIP
		_desired_l_finger_pose = UpperBodyIKModifier3D.HandFingerPose.POSE_DEFAULT_GRIP


func is_playing_emote() -> bool:
	return _action_timer > 0.0 and _active_gesture >= ActionGesture.EMOTE_WAVE


func get_active_emote_title() -> String:
	if not is_playing_emote():
		return ""
	return get_emote_title(_active_gesture)


func set_voice_speaking_level(level: float) -> void:
	_voice_speaking_level = clampf(level, 0.0, 1.0)


func get_upper_body_modifier() -> UpperBodyIKModifier3D:
	return _upper_body_mod


func get_skeleton() -> Skeleton3D:
	return _skeleton


func get_fp_mixer() -> FPIKBlendMixer:
	if _fp_mixer == null:
		_fp_mixer = FPIKBlendMixer.new()
		_fp_mixer.animation_event.connect(_on_fp_mixer_event)
	return _fp_mixer


func play_fp_clip(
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
	get_fp_mixer().play_clip(clip, layer_name, blend_in_override, limb_mask_override, additive_override, speed, priority)


func stop_fp_layer(layer_name: StringName = &"action", blend_out_override: float = -1.0) -> void:
	if _fp_mixer != null:
		_fp_mixer.stop_layer(layer_name, blend_out_override)


func _on_fp_mixer_event(event_name: StringName, payload: String, clip: FPIKAnimationClip) -> void:
	fp_animation_event.emit(event_name, payload, clip)


static func get_emote_title(emote_type: int) -> String:
	match emote_type:
		ActionGesture.EMOTE_WAVE:
			return "Acenar"
		ActionGesture.EMOTE_THUMBS_UP:
			return "Joinha"
		ActionGesture.EMOTE_POINT:
			return "Apontar"
		ActionGesture.EMOTE_SALUTE:
			return "Continência"
		ActionGesture.EMOTE_PEACE:
			return "Paz"
		ActionGesture.EMOTE_CHEER:
			return "Comemorar"
	return ""


static func get_finger_pose_for_emote(emote_type: int) -> int:
	match emote_type:
		ActionGesture.EMOTE_WAVE:
			return UpperBodyIKModifier3D.HandFingerPose.POSE_OPEN_WAVE
		ActionGesture.EMOTE_THUMBS_UP:
			return UpperBodyIKModifier3D.HandFingerPose.POSE_THUMBS_UP
		ActionGesture.EMOTE_POINT:
			return UpperBodyIKModifier3D.HandFingerPose.POSE_POINT
		ActionGesture.EMOTE_SALUTE:
			return UpperBodyIKModifier3D.HandFingerPose.POSE_SALUTE
		ActionGesture.EMOTE_PEACE:
			return UpperBodyIKModifier3D.HandFingerPose.POSE_PEACE
		ActionGesture.EMOTE_CHEER:
			return UpperBodyIKModifier3D.HandFingerPose.POSE_ROCK
	return UpperBodyIKModifier3D.HandFingerPose.POSE_DEFAULT_GRIP


func _on_item_grabbed(_item: Grabbable3D) -> void:
	# Ao segurar um objeto, cancela gestos vazios e ativa a animacao FP IK do item no socket
	_active_gesture = ActionGesture.NONE
	_action_timer = 0.0
	_tracked_held_item_id = 0
	_held_grip_rest_in_body = Transform3D.IDENTITY
	_sync_held_item_animation_state(true)
	_sync_held_item_to_socket()


func _on_slots_changed() -> void:
	_sync_held_item_animation_state(true)
	_sync_held_item_to_socket()


func _on_item_dropped(_item: Grabbable3D) -> void:
	_sync_held_item_animation_state(false)
	if _active_gesture != ActionGesture.THROW:
		_trigger_gesture(ActionGesture.DROP, 0.22)


func _on_item_thrown(_item: Grabbable3D, _impulse: Vector3) -> void:
	_sync_held_item_animation_state(false)
	_trigger_gesture(ActionGesture.THROW, 0.32)


func _on_held_weapon_fired(_weapon_def: WeaponDefinition, _holder: Node3D) -> void:
	if hand_holder != null and hand_holder.is_holding_item():
		_play_held_item_use_animation(hand_holder.held_item)


func _on_held_weapon_reload_started(duration_sec: float) -> void:
	if not _is_local_authority() or CLIP_WEAPON_RELOAD == null:
		return
	var speed_scale: float = clampf(CLIP_WEAPON_RELOAD.duration_sec / maxf(duration_sec, 0.35), 0.55, 2.0)
	play_fp_clip(CLIP_WEAPON_RELOAD, &"action", -1.0, -1, -1, speed_scale, 28)


func _unhook_weapon_signal() -> void:
	if _hooked_weapon != null and is_instance_valid(_hooked_weapon):
		if _hooked_weapon.fired.is_connected(_on_held_weapon_fired):
			_hooked_weapon.fired.disconnect(_on_held_weapon_fired)
		if _hooked_weapon.has_signal(&"reload_started") and _hooked_weapon.reload_started.is_connected(_on_held_weapon_reload_started):
			_hooked_weapon.reload_started.disconnect(_on_held_weapon_reload_started)
	_hooked_weapon = null


func _resolve_hold_clip(item: Grabbable3D) -> FPIKAnimationClip:
	if item == null:
		return null
	if item.definition != null and item.definition.hold_animation_clip != null:
		return item.definition.hold_animation_clip
	if item.has_tag(&"weapon_melee"):
		return CLIP_HOLD_WEAPON_MELEE
	if _is_weapon_item(item):
		if item.body != null and item.body.mass >= 2.0:
			return CLIP_HOLD_WEAPON_HEAVY
		return CLIP_HOLD_WEAPON_RANGED
	if _is_two_handed_item(item):
		return CLIP_HOLD_TWO_HAND_HEAVY
	return CLIP_HOLD_ONE_HAND


func _resolve_equip_clip(item: Grabbable3D) -> FPIKAnimationClip:
	if item != null and item.definition != null and item.definition.equip_animation_clip != null:
		return item.definition.equip_animation_clip
	return CLIP_EQUIP_DRAW


func _resolve_use_clip(item: Grabbable3D) -> FPIKAnimationClip:
	if item == null:
		return null
	if item.has_tag(&"weapon_melee"):
		if item.definition != null and item.definition.melee_swing_clip != null:
			return item.definition.melee_swing_clip
		if item.definition != null and item.definition.use_animation_clip != null:
			return item.definition.use_animation_clip
		return CLIP_WEAPON_MELEE_SWING
	if item.definition != null and item.definition.use_animation_clip != null:
		return item.definition.use_animation_clip
	if _is_weapon_item(item):
		if item.body != null and item.body.mass >= 1.55:
			return CLIP_WEAPON_FIRE_HEAVY
		return CLIP_WEAPON_FIRE_RECOIL
	return CLIP_USE_TOOL


func _play_held_item_use_animation(item: Grabbable3D) -> void:
	if item == null or not _is_local_authority():
		return
	var now: float = Time.get_ticks_msec() * 0.001
	if now - _last_use_anim_sec < 0.04:
		return
	_last_use_anim_sec = now
	var clip: FPIKAnimationClip = _resolve_use_clip(item)
	if clip != null:
		play_fp_clip(clip, &"action", -1.0, -1, -1, 1.0, 25)


func _sync_held_item_animation_state(play_draw: bool) -> void:
	var item: Grabbable3D = hand_holder.held_item if (hand_holder != null and hand_holder.is_holding_item()) else null
	if item == null or not is_instance_valid(item):
		_unhook_weapon_signal()
		if _active_hold_item_id != 0:
			_active_hold_item_id = 0
			stop_fp_layer(&"hold", 0.16)
			stop_fp_layer(&"action", 0.10)
		return
	var iid: int = item.get_instance_id()
	if iid == _active_hold_item_id:
		return
	_active_hold_item_id = iid
	_unhook_weapon_signal()
	if is_instance_valid(item.body):
		var mw: ModularWeapon3D = item.body.get_node_or_null("ModularWeapon3D") as ModularWeapon3D
		if mw != null:
			_hooked_weapon = mw
			if not mw.fired.is_connected(_on_held_weapon_fired):
				mw.fired.connect(_on_held_weapon_fired)
			if mw.has_signal(&"reload_started") and not mw.reload_started.is_connected(_on_held_weapon_reload_started):
				mw.reload_started.connect(_on_held_weapon_reload_started)
	if not _is_local_authority():
		return
	var hold_clip: FPIKAnimationClip = _resolve_hold_clip(item)
	if hold_clip != null:
		play_fp_clip(hold_clip, &"hold", -1.0, -1, -1, 1.0, 5)
	if play_draw:
		var equip_clip: FPIKAnimationClip = _resolve_equip_clip(item)
		if equip_clip != null:
			play_fp_clip(equip_clip, &"action", -1.0, -1, -1, 1.0, 20)


func _trigger_gesture(gesture: int, duration: float) -> void:
	if not _is_local_authority():
		return
	_active_gesture = gesture
	_action_duration = duration
	_action_timer = duration
	sync_action_type = gesture
	sync_action_seq += 1
	_last_seen_action_seq = sync_action_seq


func _process(delta: float) -> void:
	_time += delta
	_pending_follow_delta += delta
	if _skeleton == null:
		return

	if _is_local_authority():
		_step_local_authoritative(delta)
	else:
		_step_remote_interpolated(delta)


func _on_skeleton_updated() -> void:
	var dt := _pending_follow_delta
	_pending_follow_delta = 0.0
	_update_head_follow_camera(dt)
	_sync_held_item_to_socket()


func _get_active_anim_item_xf() -> Transform3D:
	var anim_rot: Basis = Basis.IDENTITY
	if _active_anim_item_rot_deg != Vector3.ZERO:
		var rd: Vector3 = _active_anim_item_rot_deg
		anim_rot = Basis.from_euler(Vector3(deg_to_rad(rd.x), deg_to_rad(rd.y), deg_to_rad(rd.z))).orthonormalized()
	return Transform3D(anim_rot, _active_anim_item_pos_offset)


func _sync_held_item_to_socket() -> void:
	if hand_holder == null or not hand_holder.is_holding_item() or _hand_item_mount == null:
		return
	var held_item := hand_holder.held_item
	if held_item == null or not is_instance_valid(held_item.body):
		return
	var local_socket_xf: Transform3D = _socket_to_palm_xf * _get_held_item_only_xf(held_item) * _get_active_anim_item_xf()
	if not held_item.is_socket_attached():
		held_item.attach_to_hand_socket(_hand_item_mount, local_socket_xf)
	else:
		held_item.body.transform = local_socket_xf


func _soft_clamp_scalar(v: float, neg_lim: float, pos_lim: float) -> float:
	var lim := neg_lim if v < 0.0 else pos_lim
	if lim <= 0.0001:
		return 0.0
	var s := 1.0 if v >= 0.0 else -1.0
	var av := absf(v)
	var knee := lim * 0.72
	if av <= knee:
		return v
	var extra_span := lim - knee
	return s * (knee + extra_span * tanh((av - knee) / maxf(extra_span, 0.0001)))


func _update_head_follow_camera(dt: float) -> void:
	if not follow_head_enabled or not _is_local_authority():
		return
	if head_pivot == null or _skeleton == null or _idx_head < 0 or not _skeleton.is_inside_tree():
		return
	var pivot_parent := head_pivot.get_parent() as Node3D
	if pivot_parent == null or not pivot_parent.is_inside_tree():
		return

	var head_world_xf := _skeleton.global_transform * _skeleton.get_bone_global_pose(_idx_head)
	var head_in_parent := pivot_parent.to_local(head_world_xf.origin)
	var head_basis_in_parent := (pivot_parent.global_transform.basis.inverse() * head_world_xf.basis).orthonormalized()

	if not _head_anchor_calibrated:
		# Aguarda alguns quadros para a AnimationTree estabilizar da T-pose para Idle antes de calibrar o neutro
		_head_anchor_warmup += 1
		_head_follow_offset_cur = Vector3.ZERO
		_head_follow_vel = Vector3.ZERO
		_head_follow_roll_cur = 0.0
		head_pivot.position = _head_pivot_base_pos
		head_pivot.rotation.z = 0.0
		if _head_anchor_warmup >= 18:
			_head_idle_origin_in_parent = head_in_parent
			_eye_offset_in_head_bone = head_world_xf.affine_inverse() * pivot_parent.to_global(_head_pivot_base_pos)
			_head_idle_basis_inv = head_basis_in_parent.inverse()
			_head_anchor_calibrated = true
		return

	if dt <= 0.0:
		return

	# Acompanha o ponto dos olhos solidário ao osso Head (posição + rotação da coluna/pescoço/cabeça)
	var head_eye_world := head_world_xf * _eye_offset_in_head_bone
	var head_eye_in_parent := pivot_parent.to_local(head_eye_world)
	var raw_offset := head_eye_in_parent - _head_pivot_base_pos
	var weighted := raw_offset * head_follow_weight
	var pos_limit := Vector3(
		head_follow_max_offset.x,
		head_follow_max_offset.y,
		minf(head_follow_max_offset.z, maxf(head_follow_max_back_z, 0.01))
	)
	var target_offset := Vector3(
		_soft_clamp_scalar(weighted.x, head_follow_max_offset.x, head_follow_max_offset.x),
		_soft_clamp_scalar(weighted.y, head_follow_max_offset.y, head_follow_max_offset.y),
		_soft_clamp_scalar(weighted.z, head_follow_max_offset.z, pos_limit.z)
	)

	# Mola criticamente amortecida (2ª ordem) com substeps e limite rígido de distância (lag/leash)
	var safe_dt := minf(dt, 0.05)
	var steps := maxi(1, int(ceilf(safe_dt / 0.016)))
	var h := safe_dt / float(steps)
	var omega := maxf(head_follow_damping, 0.5)
	var k := omega * omega
	var c := 2.0 * maxf(head_follow_damping_ratio, 0.4) * omega
	for _s in range(steps):
		var accel := k * (target_offset - _head_follow_offset_cur) - c * _head_follow_vel
		_head_follow_vel += accel * h
		if head_follow_max_speed > 0.0 and _head_follow_vel.length() > head_follow_max_speed:
			_head_follow_vel = _head_follow_vel.normalized() * head_follow_max_speed
		_head_follow_offset_cur += _head_follow_vel * h

	# Limite de distância relativo ao alvo da cabeça: evita a câmera atrasar ou descolar do corpo em giros rápidos
	if head_follow_max_lag > 0.0:
		var lag := _head_follow_offset_cur - target_offset
		var lag_len := lag.length()
		if lag_len > head_follow_max_lag:
			var lag_dir := lag / lag_len
			_head_follow_offset_cur = target_offset + lag_dir * head_follow_max_lag
			var away_speed := _head_follow_vel.dot(lag_dir)
			if away_speed > 0.0:
				_head_follow_vel -= lag_dir * away_speed

	_head_follow_offset_cur = _head_follow_offset_cur.clamp(-head_follow_max_offset, pos_limit)
	var desired_local := _head_pivot_base_pos + _head_follow_offset_cur
	var safe_local := _resolve_camera_wall_clip(pivot_parent, desired_local)
	var wall_blocked_dist := desired_local.distance_to(safe_local)
	if wall_blocked_dist > 0.0005:
		var clamped_off := safe_local - _head_pivot_base_pos
		var push_delta := clamped_off - _head_follow_offset_cur
		if push_delta.length_squared() > 0.000001:
			var push_dir := push_delta.normalized()
			var into_wall := _head_follow_vel.dot(-push_dir)
			if into_wall > 0.0:
				_head_follow_vel += push_dir * into_wall
		_head_follow_offset_cur = clamped_off
	head_pivot.position = safe_local
	_update_local_body_wall_fade(pivot_parent, safe_dt, wall_blocked_dist)

	# Inclinação lateral (roll) sutil seguindo a cabeça sem interferir na mira X/Y do mouse
	var delta_rot_parent := head_basis_in_parent * _head_idle_basis_inv
	var tilted_up := delta_rot_parent.y
	var raw_roll := -atan2(tilted_up.x, maxf(tilted_up.y, 0.25)) * head_follow_roll_weight
	var max_roll_rad := deg_to_rad(maxf(head_follow_max_roll_deg, 0.0))
	var target_roll := max_roll_rad * tanh(raw_roll / max_roll_rad) if max_roll_rad > 0.0001 else 0.0
	var roll_alpha := 1.0 - exp(-maxf(head_follow_damping * 0.85, 0.5) * safe_dt)
	_head_follow_roll_cur = lerpf(_head_follow_roll_cur, target_roll, roll_alpha)
	head_pivot.rotation.z = _head_follow_roll_cur


func _resolve_camera_wall_clip(pivot_parent: Node3D, desired_local: Vector3) -> Vector3:
	if head_follow_wall_margin <= 0.001 or not pivot_parent.is_inside_tree():
		return desired_local
	var world_3d := pivot_parent.get_world_3d()
	if world_3d == null:
		return desired_local
	var space_state := world_3d.direct_space_state
	if space_state == null:
		return desired_local

	if _wall_probe_shape == null:
		_wall_probe_shape = SphereShape3D.new()
	var margin := maxf(head_follow_wall_margin, 0.04)
	if not is_equal_approx(_wall_probe_shape.radius, margin):
		_wall_probe_shape.radius = margin
	if _wall_probe_query == null:
		_wall_probe_query = PhysicsShapeQueryParameters3D.new()
		_wall_probe_query.shape = _wall_probe_shape
		_wall_probe_query.collide_with_areas = false
		_wall_probe_query.collide_with_bodies = true

	var safe_anchor_local := Vector3(0.0, clampf(desired_local.y, 0.90, 1.38), 0.0)
	var safe_anchor_world := pivot_parent.to_global(safe_anchor_local)
	var desired_world := pivot_parent.to_global(desired_local)
	var motion_world := desired_world - safe_anchor_world
	if motion_world.length_squared() <= 0.000001:
		return desired_local

	var exclude: Array[RID] = []
	if character != null:
		exclude.append(character.get_rid())
	if hand_holder != null and hand_holder.held_item != null and is_instance_valid(hand_holder.held_item.body):
		exclude.append(hand_holder.held_item.body.get_rid())
	_wall_probe_query.exclude = exclude
	_wall_probe_query.collision_mask = 3
	_wall_probe_query.transform = Transform3D(Basis.IDENTITY, safe_anchor_world)
	_wall_probe_query.motion = motion_world

	var hit := space_state.cast_motion(_wall_probe_query)
	if hit.size() >= 2 and float(hit[0]) < 1.0:
		var safe_frac := clampf(float(hit[0]), 0.0, 1.0)
		var resolved_world := safe_anchor_world + motion_world * safe_frac
		return pivot_parent.to_local(resolved_world)
	return desired_local


func _has_chest_obstacle_ahead(pivot_parent: Node3D) -> bool:
	if not pivot_parent.is_inside_tree():
		return false
	var world_3d := pivot_parent.get_world_3d()
	if world_3d == null:
		return false
	var space_state := world_3d.direct_space_state
	if space_state == null:
		return false
	var from_w := pivot_parent.to_global(Vector3(0.0, 0.98, 0.0))
	var to_w := pivot_parent.to_global(Vector3(0.0, 0.98, -0.58))
	var ray := PhysicsRayQueryParameters3D.create(from_w, to_w, character.collision_mask if character != null else 7)
	ray.collide_with_areas = false
	ray.collide_with_bodies = true
	var exclude: Array[RID] = []
	if character != null:
		exclude.append(character.get_rid())
	if hand_holder != null and hand_holder.held_item != null and is_instance_valid(hand_holder.held_item.body):
		exclude.append(hand_holder.held_item.body.get_rid())
	ray.exclude = exclude
	return not space_state.intersect_ray(ray).is_empty()


func _update_local_body_wall_fade(pivot_parent: Node3D, dt: float, wall_blocked_dist: float) -> void:
	var target_fade := 0.0 if sync_locomotion_state == LocomotionState.PILOT else clampf((wall_blocked_dist - 0.008) / 0.08, 0.0, 1.0)
	var pitch := head_pivot.rotation.x if head_pivot != null else 0.0
	if sync_locomotion_state != LocomotionState.PILOT and target_fade < 1.0 and pitch < -0.62 and _has_chest_obstacle_ahead(pivot_parent):
		var down_t := clampf((-pitch - 0.62) / 0.45, 0.0, 1.0)
		target_fade = maxf(target_fade, down_t)
	var alpha := clampf(1.0 - exp(-12.0 * dt), 0.0, 1.0)
	_wall_body_fade_cur = lerpf(_wall_body_fade_cur, target_fade, alpha)
	if _wall_body_fade_cur < 0.002:
		_wall_body_fade_cur = 0.0
	for mi in _body_meshes:
		if is_instance_valid(mi):
			mi.set_instance_shader_parameter(&"wall_body_fade", _wall_body_fade_cur)
	if is_instance_valid(_collar_cap_mesh):
		_collar_cap_mesh.visible = _is_local_authority() and pitch > -0.50
		_collar_cap_mesh.set_instance_shader_parameter(&"wall_body_fade", _wall_body_fade_cur)


func _step_local_authoritative(delta: float) -> void:
	var local_vel := Vector3.ZERO
	if character != null:
		local_vel = character.global_transform.basis.inverse() * character.velocity
		if fp_controller != null and fp_controller.bound_pilot_seat != null:
			sync_locomotion_state = LocomotionState.PILOT
		elif character.current_locomotion_mode != &"walk":
			sync_locomotion_state = LocomotionState.SWIM
		elif not character.is_on_floor() and not character.is_on_ladder():
			sync_locomotion_state = LocomotionState.AIR
		else:
			sync_locomotion_state = LocomotionState.GROUND
	sync_local_velocity = local_vel

	var pitch := head_pivot.rotation.x if head_pivot != null else 0.0
	sync_look_pitch = pitch

	_update_locomotion_animation(delta, sync_locomotion_state, local_vel)

	var h_speed := Vector2(local_vel.x, local_vel.z).length()
	if h_speed > 0.25 and sync_locomotion_state == LocomotionState.GROUND:
		_walk_bob_phase += delta * clampf(h_speed * 2.2, 4.0, 12.0)
	else:
		_walk_bob_phase = fmod(_walk_bob_phase + delta * 1.8, TAU)

	var yaw_now := character.rotation.y if character != null else 0.0
	var dyaw := wrapf(yaw_now - _prev_yaw, -PI, PI) / maxf(delta, 0.001)
	var dpitch := (pitch - _prev_pitch) / maxf(delta, 0.001)
	_prev_yaw = yaw_now
	_prev_pitch = pitch
	var target_sway := Vector2(clampf(-dyaw * 0.004, -0.025, 0.025), clampf(dpitch * 0.004, -0.025, 0.025))
	_sway_offset = _sway_offset.lerp(target_sway, clampf(delta * 12.0, 0.0, 1.0))

	if _action_timer > 0.0:
		_action_timer = maxf(0.0, _action_timer - delta)
		if _action_timer <= 0.0:
			_active_gesture = ActionGesture.NONE
			sync_action_type = ActionGesture.NONE

	_desired_r_finger_pose = UpperBodyIKModifier3D.HandFingerPose.POSE_DEFAULT_GRIP
	_desired_l_finger_pose = UpperBodyIKModifier3D.HandFingerPose.POSE_DEFAULT_GRIP
	sync_voice_level = lerpf(sync_voice_level, _voice_speaking_level, clampf(delta * 16.0, 0.0, 1.0))

	var cam_xf_world := head_camera.global_transform if head_camera != null else global_transform
	var cam_xf_local := global_transform.affine_inverse() * cam_xf_world

	var bob_x := sin(_walk_bob_phase) * (0.011 if h_speed > 0.35 else 0.003)
	var bob_y := absf(cos(_walk_bob_phase)) * (0.012 if h_speed > 0.35 else 0.003)

	var pitch_up_t := clampf(pitch / 0.75, 0.0, 1.0)
	var up_assist_r := Vector3(-0.025 * pitch_up_t, 0.125 * pitch_up_t, 0.035 * pitch_up_t)
	var up_assist_l := Vector3(0.025 * pitch_up_t, 0.125 * pitch_up_t, 0.035 * pitch_up_t)
	var walk_swing := sin(_walk_bob_phase) * (0.028 if h_speed > 0.35 else 0.0)
	var r_cam_pos := camera_hand_right_idle + up_assist_r + Vector3(_sway_offset.x + bob_x, _sway_offset.y - bob_y + walk_swing * 0.4, -walk_swing)
	var l_cam_pos := camera_hand_left_idle + up_assist_l + Vector3(_sway_offset.x - bob_x * 0.7, _sway_offset.y - bob_y - walk_swing * 0.4, walk_swing)
	var r_cam_basis := _make_hand_basis_in_cam(true, Vector3(-0.14, -0.28, -0.95))
	var l_cam_basis := _make_hand_basis_in_cam(false, Vector3(0.14, -0.28, -0.95))
	var desired_r_grip := 0.0
	var desired_l_grip := 0.0
	var desired_lean := 0.0

	var is_piloting := (sync_locomotion_state == LocomotionState.PILOT)
	var holding := hand_holder != null and hand_holder.is_holding_item()

	var wheel_grips: Dictionary = {}
	if is_piloting:
		if fp_controller != null and fp_controller.bound_pilot_seat != null and fp_controller.bound_pilot_seat.has_method("get_wheel_grip_transforms"):
			wheel_grips = fp_controller.bound_pilot_seat.get_wheel_grip_transforms()
		if wheel_grips.is_empty():
			var steer_tilt := 0.0
			if InputMap.has_action(&"move_left") and InputMap.has_action(&"move_right"):
				steer_tilt = Input.get_axis(&"move_left", &"move_right") * 0.04
			r_cam_pos = Vector3(0.18, -0.15 - steer_tilt, -0.31)
			l_cam_pos = Vector3(-0.18, -0.15 + steer_tilt, -0.31)
			r_cam_basis = _make_hand_basis_in_cam(true, Vector3(-0.32, 0.12, -0.94))
			l_cam_basis = _make_hand_basis_in_cam(false, Vector3(0.32, 0.12, -0.94))
		desired_r_grip = 0.92
		desired_l_grip = 0.92
		desired_lean = 0.08
	else:
		var interacting_now := _is_primary_interacting and ray_interactor != null and ray_interactor.focused_interactable != null
		var hover_interact := ray_interactor != null and (ray_interactor.focused_interactable != null or ray_interactor.focused_grabbable != null)

		if holding:
			var held_item := hand_holder.held_item
			_sync_held_item_animation_state(false)
			var slot_in_rig := global_transform.affine_inverse() * hand_holder.global_transform if hand_holder != null else Transform3D(Basis.IDENTITY, Vector3(0.24, 1.35, -0.32))
			var slot_in_cam := cam_xf_local.affine_inverse() * slot_in_rig
			var slot_rest_basis := slot_in_cam.basis.orthonormalized()
			var both_xf: Transform3D = held_item.get_both_transform() if (held_item != null and held_item.has_method(&"get_both_transform")) else Transform3D.IDENTITY
			var item_in_cam := slot_in_cam * both_xf
			var wrist_local_offset := Vector3(0.045, -0.055, 0.115)
			var l_wrist_local_offset := Vector3(-0.20, -0.04, 0.06)
			if held_item != null and is_instance_valid(held_item.body):
				var grip_local_offset: Vector3 = held_item.get_grip_local_offset() if held_item.has_method(&"get_grip_local_offset") else Vector3.ZERO
				if grip_local_offset != Vector3.ZERO:
					wrist_local_offset = grip_local_offset + Vector3(0.035, -0.025, 0.06)
					l_wrist_local_offset = grip_local_offset + Vector3(-0.18, -0.01, -0.05)

			var item_basis_in_cam := item_in_cam.basis.orthonormalized()
			var rest_r_hand_in_cam := _make_hand_basis_in_cam(true, Vector3(-0.52, 0.18, -0.83), Vector3(-0.90, -0.40, 0.0))
			var is_anim_driven_weapon := _uses_weapon_left_hand_follow(held_item)
			var rest_r_hand_in_item := rest_r_hand_in_cam if is_anim_driven_weapon else (slot_rest_basis.inverse() * rest_r_hand_in_cam)
			var r_cam_pos_no_hand := item_in_cam * wrist_local_offset
			var r_cam_basis_no_hand := (item_basis_in_cam * rest_r_hand_in_item).orthonormalized()
			r_cam_pos = r_cam_pos_no_hand
			r_cam_basis = r_cam_basis_no_hand
			if held_item != null and held_item.has_method(&"get_hand_position_offset"):
				r_cam_pos += held_item.get_hand_position_offset()
			if held_item != null and held_item.has_method(&"get_hand_rotation_basis"):
				r_cam_basis = (r_cam_basis * held_item.get_hand_rotation_basis()).orthonormalized()

			_socket_to_palm_xf = Transform3D(rest_r_hand_in_item, wrist_local_offset).affine_inverse()

			desired_r_grip = 1.0
			desired_lean = 0.08

			if is_anim_driven_weapon:
				var actual_item_in_cam: Transform3D = Transform3D(r_cam_basis, r_cam_pos) * _socket_to_palm_xf * _get_held_item_only_xf(held_item)
				var l_hand_in_cam: Transform3D = actual_item_in_cam * _compute_weapon_left_hand_in_item(held_item)
				l_cam_pos = l_hand_in_cam.origin
				l_cam_basis = l_hand_in_cam.basis.orthonormalized()
				desired_l_grip = 0.96
			elif _is_two_handed_item(held_item):
				var rest_l_hand_in_cam := _make_hand_basis_in_cam(false, Vector3(0.42, 0.24, -0.87), Vector3(0.88, -0.45, 0.0))
				var rest_l_hand_in_item := slot_rest_basis.inverse() * rest_l_hand_in_cam
				l_cam_pos = item_in_cam * l_wrist_local_offset
				l_cam_basis = (item_basis_in_cam * rest_l_hand_in_item).orthonormalized()
				desired_l_grip = 1.0
			else:
				l_cam_pos = Vector3(-0.24, -0.215, -0.31) + up_assist_l
		elif hover_interact and not interacting_now:
			_sync_held_item_animation_state(false)
			_tracked_held_item_id = 0
			r_cam_pos = Vector3(0.18, -0.13, -0.34)
			desired_r_grip = 0.25
		else:
			_sync_held_item_animation_state(false)
			_tracked_held_item_id = 0

		if not holding and interacting_now:
			var hit_local := _get_interaction_reach_local(cam_xf_local)
			var hit_in_cam := cam_xf_local.affine_inverse() * hit_local
			var work_wiggle := Vector3(cos(_time * 8.0) * 0.025, sin(_time * 8.0) * 0.025, 0.0)
			r_cam_pos = hit_in_cam + work_wiggle
			r_cam_basis = _make_hand_basis_in_cam(true, (hit_in_cam - Vector3(0.12, -0.12, 0.0)).normalized())
			desired_r_grip = 0.8
			desired_lean = 0.16
			l_cam_pos = hit_in_cam + Vector3(-0.14, -0.03, 0.03) - work_wiggle * 0.5
			l_cam_basis = _make_hand_basis_in_cam(false, (l_cam_pos - Vector3(-0.12, -0.12, 0.0)).normalized())
			desired_l_grip = 0.65

		if _action_timer > 0.0 and _active_gesture >= ActionGesture.EMOTE_WAVE:
			var two_handed_hold := holding and hand_holder != null and _is_two_handed_item(hand_holder.held_item)
			if not two_handed_hold:
				var u_em := 1.0 - (_action_timer / maxf(_action_duration, 0.001))
				var env := clampf(minf(u_em / 0.14, (1.0 - u_em) / 0.18), 0.0, 1.0)
				if not holding:
					var r_frame := _compute_hand_emote_frame(_active_gesture, u_em, true)
					r_cam_pos = r_cam_pos.lerp(r_frame["pos"] as Vector3, env)
					var r_q_idle := r_cam_basis.orthonormalized().get_rotation_quaternion()
					var r_q_em := (r_frame["basis"] as Basis).orthonormalized().get_rotation_quaternion()
					r_cam_basis = Basis(r_q_idle.slerp(r_q_em, env)).orthonormalized()
					desired_r_grip = lerpf(desired_r_grip, 0.0, env)
					if env > 0.10:
						_desired_r_finger_pose = int(r_frame["pose"])
					if _active_gesture == ActionGesture.EMOTE_CHEER:
						var l_frame := _compute_hand_emote_frame(_active_gesture, u_em, false)
						l_cam_pos = l_cam_pos.lerp(l_frame["pos"] as Vector3, env)
						var l_q_idle := l_cam_basis.orthonormalized().get_rotation_quaternion()
						var l_q_em := (l_frame["basis"] as Basis).orthonormalized().get_rotation_quaternion()
						l_cam_basis = Basis(l_q_idle.slerp(l_q_em, env)).orthonormalized()
						desired_l_grip = lerpf(desired_l_grip, 0.0, env)
						if env > 0.10:
							_desired_l_finger_pose = int(l_frame["pose"])
					elif _active_gesture == ActionGesture.EMOTE_SALUTE:
						desired_lean = lerpf(desired_lean, -0.04, env)
				else:
					# Segurando objeto de 1 mão na direita: executa o emote com a mão esquerda
					var l_frame_h := _compute_hand_emote_frame(_active_gesture, u_em, false)
					l_cam_pos = l_cam_pos.lerp(l_frame_h["pos"] as Vector3, env)
					var lh_q_idle := l_cam_basis.orthonormalized().get_rotation_quaternion()
					var lh_q_em := (l_frame_h["basis"] as Basis).orthonormalized().get_rotation_quaternion()
					l_cam_basis = Basis(lh_q_idle.slerp(lh_q_em, env)).orthonormalized()
					desired_l_grip = lerpf(desired_l_grip, 0.0, env)
					if env > 0.10:
						_desired_l_finger_pose = int(l_frame_h["pose"])
		elif not holding and _action_timer > 0.0:
			var u := 1.0 - (_action_timer / maxf(_action_duration, 0.001))
			var pulse := sin(u * PI)
			match _active_gesture:
				ActionGesture.USE_ITEM:
					r_cam_pos += Vector3(-0.07 * pulse, 0.04 * pulse, -0.10 * pulse)
					r_cam_basis = r_cam_basis * Basis(Vector3.RIGHT, -0.55 * pulse)
				ActionGesture.THROW:
					r_cam_pos += Vector3(-0.08 * pulse, 0.08 * pulse, -0.18 * pulse)
					desired_r_grip = lerpf(desired_r_grip, 0.0, u)
				ActionGesture.GRAB, ActionGesture.INTERACT_TAP:
					r_cam_pos += Vector3(-0.05 * pulse, 0.04 * pulse, -0.13 * pulse)
					desired_r_grip = maxf(desired_r_grip, 0.7 * pulse)
				ActionGesture.DROP:
					r_cam_pos += Vector3(0.0, -0.04 * pulse, -0.05 * pulse)
					desired_r_grip = 0.05
		elif not holding and _voice_speaking_level > 0.03:
			# Pequena gesticulação conversacional enquanto fala no Proximity Chat
			var talk_wave := sin(_time * 8.5)
			r_cam_pos += Vector3(-0.015 * _voice_speaking_level, absf(talk_wave) * 0.022 * _voice_speaking_level, -0.025 * _voice_speaking_level)

	# Aplica mixer de animacoes FP IK criadas no FP IK Animator Studio (crossfade, camadas aditivas, mascaras e eventos)
	_active_anim_item_pos_offset = Vector3.ZERO
	_active_anim_item_rot_deg = Vector3.ZERO
	_has_anim_elbows = false
	if _fp_mixer != null and _fp_mixer.has_active_layers() and not is_piloting:
		var cur_pose := FPIKPoseState.new()
		cur_pose.right_hand_pos = r_cam_pos
		var r_e: Vector3 = r_cam_basis.orthonormalized().get_euler()
		cur_pose.right_hand_rot_deg = Vector3(rad_to_deg(r_e.x), rad_to_deg(r_e.y), rad_to_deg(r_e.z))
		cur_pose.left_hand_pos = l_cam_pos
		var l_e: Vector3 = l_cam_basis.orthonormalized().get_euler()
		cur_pose.left_hand_rot_deg = Vector3(rad_to_deg(l_e.x), rad_to_deg(l_e.y), rad_to_deg(l_e.z))
		cur_pose.right_grip = desired_r_grip
		cur_pose.left_grip = desired_l_grip
		cur_pose.right_finger_pose = _desired_r_finger_pose
		cur_pose.left_finger_pose = _desired_l_finger_pose
		var blended: FPIKPoseState = _fp_mixer.step(delta, cur_pose)
		var sway_vec := Vector3(_sway_offset.x * 0.75 + bob_x * 0.45, _sway_offset.y * 0.75 - bob_y * 0.45, 0.0)
		r_cam_pos = blended.right_hand_pos + sway_vec
		r_cam_basis = Basis.from_euler(Vector3(deg_to_rad(blended.right_hand_rot_deg.x), deg_to_rad(blended.right_hand_rot_deg.y), deg_to_rad(blended.right_hand_rot_deg.z))).orthonormalized()
		l_cam_pos = blended.left_hand_pos + sway_vec * 0.85
		l_cam_basis = Basis.from_euler(Vector3(deg_to_rad(blended.left_hand_rot_deg.x), deg_to_rad(blended.left_hand_rot_deg.y), deg_to_rad(blended.left_hand_rot_deg.z))).orthonormalized()
		# Mantem offsets de both_position/both_rotation e hand_position/hand_rotation do ItemDefinition
		if holding and hand_holder != null and hand_holder.held_item != null:
			var hi_anim := hand_holder.held_item
			if hi_anim.has_method(&"get_both_transform"):
				var both_t: Transform3D = hi_anim.get_both_transform()
				r_cam_pos += both_t.origin
				r_cam_basis = (both_t.basis * r_cam_basis).orthonormalized()
			if hi_anim.has_method(&"get_hand_position_offset"):
				r_cam_pos += hi_anim.get_hand_position_offset()
			if hi_anim.has_method(&"get_hand_rotation_basis"):
				r_cam_basis = (r_cam_basis * hi_anim.get_hand_rotation_basis()).orthonormalized()
		_active_anim_item_pos_offset = blended.item_pos_offset
		_active_anim_item_rot_deg = blended.item_rot_offset_deg
		_active_anim_r_elbow_rig = cam_xf_local * blended.right_elbow_pos
		_active_anim_l_elbow_rig = cam_xf_local * blended.left_elbow_pos
		_has_anim_elbows = true
		desired_r_grip = blended.right_grip
		desired_l_grip = blended.left_grip
		_desired_r_finger_pose = blended.right_finger_pose
		_desired_l_finger_pose = blended.left_finger_pose
		if _upper_body_mod != null:
			_upper_body_mod.use_custom_right_fingers = blended.use_custom_right_fingers
			_upper_body_mod.use_custom_left_fingers = blended.use_custom_left_fingers
			_upper_body_mod.right_finger_curls = blended.right_finger_curls
			_upper_body_mod.left_finger_curls = blended.left_finger_curls
			_upper_body_mod.right_finger_splays = blended.right_finger_splays
			_upper_body_mod.left_finger_splays = blended.left_finger_splays
			_upper_body_mod.use_hand_close_rig = blended.use_hand_close_rig
			_upper_body_mod.right_hand_close = blended.right_hand_close
			_upper_body_mod.left_hand_close = blended.left_hand_close
			_upper_body_mod.finger_bone_offsets_deg = blended.finger_bone_offsets_deg
	elif _upper_body_mod != null:
		_upper_body_mod.use_custom_right_fingers = false
		_upper_body_mod.use_custom_left_fingers = false
		_upper_body_mod.use_hand_close_rig = false
		_upper_body_mod.finger_bone_offsets_deg = {}

	var held_now: Grabbable3D = hand_holder.held_item if (holding and hand_holder != null) else null
	var is_emote_active := _action_timer > 0.0 and _active_gesture >= ActionGesture.EMOTE_WAVE
	var weapon_left_follow: bool = holding and not is_piloting and not is_emote_active and _uses_weapon_left_hand_follow(held_now)
	_holding_weapon_two_handed = weapon_left_follow
	var r_reach := maxf(max_arm_reach_m, 0.78) if holding else max_arm_reach_m
	var l_reach := maxf(max_arm_reach_m, 0.78) if (holding and _is_two_handed_item(held_now)) else max_arm_reach_m
	var r_local_pos := _clamp_to_arm_reach(cam_xf_local * r_cam_pos, true, r_reach)
	var l_local_pos := _clamp_to_arm_reach(cam_xf_local * l_cam_pos, false, l_reach)
	var r_local_quat := (cam_xf_local.basis * r_cam_basis).orthonormalized().get_rotation_quaternion().normalized()
	var l_local_quat := (cam_xf_local.basis * l_cam_basis).orthonormalized().get_rotation_quaternion().normalized()

	var t := clampf(delta * ik_smooth_speed, 0.0, 1.0)
	var r_t := t
	var l_t := t
	if is_piloting and not wheel_grips.is_empty():
		var rig_inv := global_transform.affine_inverse()
		var r_grip_xf := rig_inv * (wheel_grips["right"] as Transform3D)
		var l_grip_xf := rig_inv * (wheel_grips["left"] as Transform3D)
		var r_grip_local := r_grip_xf.origin
		var l_grip_local := l_grip_xf.origin
		var hub_local := rig_inv * (wheel_grips["hub_center"] as Vector3)
		var r_palm_hint := (hub_local - r_grip_local).normalized()
		var l_palm_hint := (hub_local - l_grip_local).normalized()
		if r_palm_hint.length_squared() < 0.01:
			r_palm_hint = (-r_grip_xf.basis.x).normalized()
		if l_palm_hint.length_squared() < 0.01:
			l_palm_hint = (l_grip_xf.basis.x).normalized()
		var r_finger_dir := (-r_grip_xf.basis.z * 0.82 + r_palm_hint * 0.57).normalized()
		var l_finger_dir := (-l_grip_xf.basis.z * 0.82 + l_palm_hint * 0.57).normalized()
		l_local_pos = _clamp_to_arm_reach(l_grip_local, false, 1.05)
		l_local_quat = _make_hand_basis_in_cam(false, l_finger_dir, l_palm_hint).orthonormalized().get_rotation_quaternion().normalized()
		l_t = 1.0 if _left_target_pos_cur.distance_to(l_local_pos) < 0.35 else clampf(delta * 42.0, 0.0, 1.0)
		var use_throttle_lever: bool = bool(wheel_grips.get("throttle_active", false)) and wheel_grips.has("throttle_grip")
		if use_throttle_lever:
			var t_xf := rig_inv * (wheel_grips["throttle_grip"] as Transform3D)
			var t_palm := (-t_xf.basis.y).normalized()
			var t_finger := (-t_xf.basis.z * 0.85 + t_palm * 0.52).normalized()
			r_local_pos = _clamp_to_arm_reach(t_xf.origin, true, 1.05)
			r_local_quat = _make_hand_basis_in_cam(true, t_finger, t_palm).orthonormalized().get_rotation_quaternion().normalized()
			r_t = 1.0 if _right_target_pos_cur.distance_to(r_local_pos) < 0.08 else clampf(delta * 20.0, 0.0, 1.0)
		else:
			r_local_pos = _clamp_to_arm_reach(r_grip_local, true, 1.05)
			r_local_quat = _make_hand_basis_in_cam(true, r_finger_dir, r_palm_hint).orthonormalized().get_rotation_quaternion().normalized()
			r_t = 1.0 if _right_target_pos_cur.distance_to(r_local_pos) < 0.08 else clampf(delta * 20.0, 0.0, 1.0)
	elif holding:
		var cur_q := _right_target_quat_cur.normalized()
		var r_pos_gap := _right_target_pos_cur.distance_to(r_local_pos)
		var r_rot_gap := cur_q.angle_to(r_local_quat)
		r_t = 1.0 if (r_pos_gap < 0.28 and r_rot_gap < 0.45) else clampf(delta * maxf(ik_smooth_speed, 38.0), 0.0, 1.0)
	_right_target_pos_cur = _right_target_pos_cur.lerp(r_local_pos, r_t)
	_right_target_quat_cur = _right_target_quat_cur.normalized().slerp(r_local_quat, r_t).normalized()

	# Para armas (ou itens com LeftHandGrip), recalcula o alvo esquerdo diretamente a partir do
	# transform final da arma na mao direita neste frame, garantindo lockstep com mira, sway, recuo e animacoes.
	if weapon_left_follow and held_now != null:
		var predicted_item_in_rig: Transform3D = Transform3D(Basis(_right_target_quat_cur).orthonormalized(), _right_target_pos_cur) * _socket_to_palm_xf * _get_held_item_only_xf(held_now) * _get_active_anim_item_xf()
		var l_hand_in_rig: Transform3D = predicted_item_in_rig * _compute_weapon_left_hand_in_item(held_now)
		l_local_pos = _clamp_to_arm_reach(l_hand_in_rig.origin, false, l_reach)
		l_local_quat = l_hand_in_rig.basis.orthonormalized().get_rotation_quaternion().normalized()
		var cur_lq: Quaternion = _left_target_quat_cur.normalized()
		var l_pos_gap: float = _left_target_pos_cur.distance_to(l_local_pos)
		var l_rot_gap: float = cur_lq.angle_to(l_local_quat)
		l_t = 1.0 if (l_pos_gap < 0.30 and l_rot_gap < 0.55) else clampf(delta * maxf(ik_smooth_speed, 38.0), 0.0, 1.0)
	elif holding and _is_two_handed_item(held_now):
		var cur_lq_heavy: Quaternion = _left_target_quat_cur.normalized()
		var l_pos_gap_heavy: float = _left_target_pos_cur.distance_to(l_local_pos)
		var l_rot_gap_heavy: float = cur_lq_heavy.angle_to(l_local_quat)
		l_t = 1.0 if (l_pos_gap_heavy < 0.28 and l_rot_gap_heavy < 0.45) else clampf(delta * maxf(ik_smooth_speed, 38.0), 0.0, 1.0)

	_left_target_pos_cur = _left_target_pos_cur.lerp(l_local_pos, l_t)
	_left_target_quat_cur = _left_target_quat_cur.normalized().slerp(l_local_quat, l_t).normalized()
	_right_grip_cur = lerpf(_right_grip_cur, desired_r_grip, t)
	_left_grip_cur = lerpf(_left_grip_cur, desired_l_grip, t)

	sync_right_target_pos = _right_target_pos_cur
	sync_right_target_rot = _right_target_quat_cur.get_euler()
	sync_left_target_pos = _left_target_pos_cur
	sync_left_target_rot = _left_target_quat_cur.get_euler()
	sync_right_grip = _right_grip_cur
	sync_left_grip = _left_grip_cur
	sync_right_ik_influence = 1.0
	sync_left_ik_influence = 1.0

	_apply_ik_and_body_modifiers(delta, pitch, desired_lean, sync_voice_level)


func _compute_hand_emote_frame(emote_type: int, u: float, use_right_hand: bool) -> Dictionary:
	var pos_local := Vector3(0.22, -0.02, -0.36)
	var finger_dir := Vector3(0.0, 1.0, -0.25)
	var palm_hint := Vector3(-0.1, 0.0, -0.98)
	var pose := get_finger_pose_for_emote(emote_type)

	match emote_type:
		ActionGesture.EMOTE_WAVE:
			var sway := sin(u * TAU * 2.5) * 0.085
			pos_local = Vector3(0.24 + sway, 0.06 + cos(u * TAU * 2.5) * 0.025, -0.34)
			finger_dir = Vector3(sway * 2.8 + 0.06, 0.96, -0.22)
			palm_hint = Vector3(-0.10, 0.10, -0.98)
		ActionGesture.EMOTE_THUMBS_UP:
			var pulse_t := sin(minf(u * 3.0, 1.0) * PI)
			pos_local = Vector3(0.19, -0.05 + pulse_t * 0.05, -0.42)
			finger_dir = Vector3(-0.88, 0.05, -0.46)
			palm_hint = Vector3(0.25, 0.0, -0.97)
		ActionGesture.EMOTE_POINT:
			var reach_p := sin(minf(u * 2.4, 1.0) * PI)
			pos_local = Vector3(0.14, -0.04, -0.46 - 0.04 * reach_p)
			finger_dir = Vector3(-0.16, 0.04, -0.985)
			palm_hint = Vector3(-0.85, -0.52, 0.0)
		ActionGesture.EMOTE_SALUTE:
			pos_local = Vector3(0.15, 0.07, -0.23)
			finger_dir = Vector3(-0.78, 0.56, -0.26)
			palm_hint = Vector3(-0.35, -0.78, 0.52)
		ActionGesture.EMOTE_PEACE:
			pos_local = Vector3(0.21, -0.02 + sin(u * TAU) * 0.02, -0.36)
			finger_dir = Vector3(-0.08, 0.96, -0.26)
			palm_hint = Vector3(-0.15, 0.0, -0.98)
		ActionGesture.EMOTE_CHEER:
			var pump := absf(sin(u * TAU * 3.0)) * 0.08
			pos_local = Vector3(0.26, 0.04 + pump, -0.32)
			finger_dir = Vector3(0.08, 0.95, -0.28)
			palm_hint = Vector3(0.0, 0.1, -0.99)

	if not use_right_hand:
		pos_local.x = -pos_local.x
		finger_dir.x = -finger_dir.x
		palm_hint.x = -palm_hint.x

	return {
		"pos": pos_local,
		"basis": _make_hand_basis_in_cam(use_right_hand, finger_dir, palm_hint),
		"pose": pose,
	}


func _step_remote_interpolated(delta: float) -> void:
	_update_locomotion_animation(delta, sync_locomotion_state, sync_local_velocity)

	if sync_action_seq != _last_seen_action_seq:
		_last_seen_action_seq = sync_action_seq
		_active_gesture = sync_action_type
		_action_timer = (DEFAULT_EMOTE_DURATION + 0.25) if _active_gesture >= ActionGesture.EMOTE_WAVE else 0.25
	elif sync_action_type == ActionGesture.NONE and _active_gesture >= ActionGesture.EMOTE_WAVE:
		_active_gesture = ActionGesture.NONE
		_action_timer = 0.0

	if _action_timer > 0.0:
		_action_timer = maxf(0.0, _action_timer - delta)
		if _action_timer <= 0.0:
			_active_gesture = ActionGesture.NONE

	_desired_r_finger_pose = UpperBodyIKModifier3D.HandFingerPose.POSE_DEFAULT_GRIP
	_desired_l_finger_pose = UpperBodyIKModifier3D.HandFingerPose.POSE_DEFAULT_GRIP
	if _action_timer > 0.0 and _active_gesture >= ActionGesture.EMOTE_WAVE:
		var remote_pose := get_finger_pose_for_emote(_active_gesture)
		if sync_right_grip > 0.5:
			_desired_l_finger_pose = remote_pose
		else:
			_desired_r_finger_pose = remote_pose
			if _active_gesture == ActionGesture.EMOTE_CHEER:
				_desired_l_finger_pose = remote_pose

	var t := clampf(delta * remote_sync_lerp_speed, 0.0, 1.0)
	_right_target_pos_cur = _right_target_pos_cur.lerp(sync_right_target_pos, t)
	_right_target_quat_cur = _right_target_quat_cur.slerp(Quaternion.from_euler(sync_right_target_rot), t)
	_left_target_pos_cur = _left_target_pos_cur.lerp(sync_left_target_pos, t)
	_left_target_quat_cur = _left_target_quat_cur.slerp(Quaternion.from_euler(sync_left_target_rot), t)
	_right_grip_cur = lerpf(_right_grip_cur, sync_right_grip, t)
	_left_grip_cur = lerpf(_left_grip_cur, sync_left_grip, t)

	_apply_ik_and_body_modifiers(delta, sync_look_pitch, 0.08 if _right_grip_cur > 0.5 else 0.0, sync_voice_level)


func _apply_ik_and_body_modifiers(delta: float, pitch: float, lean: float, voice_level: float = 0.0) -> void:
	if is_instance_valid(_right_hand_target):
		_right_hand_target.position = _right_target_pos_cur
		_right_hand_target.quaternion = _right_target_quat_cur
	if is_instance_valid(_left_hand_target):
		_left_hand_target.position = _left_target_pos_cur
		_left_hand_target.quaternion = _left_target_quat_cur

	var pitch_drop := clampf(sin(pitch) * 0.14, -0.12, 0.12)
	if is_instance_valid(_right_elbow_pole):
		_right_elbow_pole.position = _active_anim_r_elbow_rig if _has_anim_elbows else Vector3(0.42, 0.72 + pitch_drop, 0.26)
	if is_instance_valid(_left_elbow_pole):
		_left_elbow_pole.position = _active_anim_l_elbow_rig if _has_anim_elbows else Vector3(-0.42, 0.72 + pitch_drop, 0.26)

	if _upper_body_mod != null:
		_upper_body_mod.look_pitch_rad = pitch
		_upper_body_mod.chest_lean_rad = lerpf(_upper_body_mod.chest_lean_rad, lean, clampf(delta * 10.0, 0.0, 1.0))
		_upper_body_mod.voice_nod_rad = sin(_time * 13.0) * 0.038 * clampf(voice_level, 0.0, 1.0)
		var r_ext := clampf((-0.18 - _right_target_pos_cur.z) * 1.15 + maxf(0.0, pitch) * 0.25, 0.08, 0.44)
		var l_max_ext := 0.54 if _holding_weapon_two_handed else 0.42
		var l_ext := clampf((-0.18 - _left_target_pos_cur.z) * 1.25 + maxf(0.0, pitch) * 0.25, 0.08, l_max_ext)
		_upper_body_mod.right_shoulder_reach = r_ext
		_upper_body_mod.left_shoulder_reach = l_ext
		_upper_body_mod.right_grip = _right_grip_cur
		_upper_body_mod.left_grip = _left_grip_cur
		_upper_body_mod.right_finger_pose = _desired_r_finger_pose
		_upper_body_mod.left_finger_pose = _desired_l_finger_pose

	if _right_arm_ik != null:
		_right_arm_ik.influence = sync_right_ik_influence
	if _left_arm_ik != null:
		_left_arm_ik.influence = sync_left_ik_influence


func _update_locomotion_animation(_delta: float, state: int, local_vel: Vector3) -> void:
	if _anim_tree == null or _state_machine == null:
		return

	var h_speed := Vector2(local_vel.x, local_vel.z).length()
	var total_speed := local_vel.length()

	match state:
		LocomotionState.PILOT:
			if _state_machine.get_current_node() != &"Ground":
				_state_machine.travel(&"Ground")
			_anim_tree.set(&"parameters/Ground/blend/blend_position", Vector2.ZERO)
			_anim_tree.set(&"parameters/Ground/timescale/scale", 1.0)
		LocomotionState.SWIM:
			if _state_machine.get_current_node() != &"Swim":
				_state_machine.travel(&"Swim")
			_anim_tree.set(&"parameters/Swim/blend_position", clampf(total_speed / 3.8, 0.0, 1.0))
		LocomotionState.AIR:
			if _state_machine.get_current_node() != &"Air":
				_state_machine.travel(&"Air")
		_:
			if _state_machine.get_current_node() != &"Ground":
				_state_machine.travel(&"Ground")
			var norm_2d := (Vector2(local_vel.x, -local_vel.z) / 5.2).limit_length(1.0)
			_anim_tree.set(&"parameters/Ground/blend/blend_position", norm_2d)
			var norm_speed := norm_2d.length()
			var speed_scale := lerpf(0.9, 1.25, norm_speed) if norm_speed > 0.05 else 1.0
			_anim_tree.set(&"parameters/Ground/timescale/scale", speed_scale)


func _get_interaction_reach_local(cam_xf_local: Transform3D) -> Vector3:
	if ray_interactor != null and ray_interactor.is_colliding():
		var hit_world := ray_interactor.get_collision_point()
		return to_local(hit_world)
	return cam_xf_local * Vector3(0.05, -0.05, -0.52)


func _get_shoulder_local(is_right: bool) -> Vector3:
	var fallback := Vector3(0.17 if is_right else -0.17, 1.22, -0.02)
	var ba: BoneAttachment3D = _right_upper_arm_socket if is_right else _left_upper_arm_socket
	if is_instance_valid(ba) and ba.is_inside_tree():
		return to_local(ba.global_position)
	if _skeleton == null or not _skeleton.is_inside_tree():
		return fallback
	var idx := _idx_upper_arm_r if is_right else _idx_upper_arm_l
	if idx < 0:
		return fallback
	var world_pos := _skeleton.global_transform * _skeleton.get_bone_global_pose(idx).origin
	return to_local(world_pos)


func get_left_hand_socket() -> BoneAttachment3D:
	return _left_hand_socket


func _clamp_to_arm_reach(target_in_rig: Vector3, is_right: bool, reach_limit: float = -1.0) -> Vector3:
	var limit := max_arm_reach_m if reach_limit < 0.0 else reach_limit
	var shoulder_pos := _get_shoulder_local(is_right)
	var offset := target_in_rig - shoulder_pos
	var dist := offset.length()
	if dist > limit and dist > 0.0001:
		return shoulder_pos + (offset / dist) * limit
	return target_in_rig


func _make_hand_basis_in_cam(is_right: bool, finger_dir: Vector3, palm_hint: Vector3 = Vector3.ZERO) -> Basis:
	var y_axis := finger_dir.normalized()
	# Palma aponta para dentro e para baixo em repouso, deixando dorso/polegares visíveis nos cantos inferiores
	var z_hint := palm_hint
	if z_hint.length_squared() < 0.0001:
		z_hint = Vector3(-0.55, -0.83, 0.0).normalized() if is_right else Vector3(0.55, -0.83, 0.0).normalized()
	else:
		z_hint = z_hint.normalized()
	var x_axis := y_axis.cross(z_hint)
	if x_axis.length_squared() < 0.0001:
		x_axis = Vector3.UP
	x_axis = x_axis.normalized()
	var z_axis := x_axis.cross(y_axis).normalized()
	return Basis(x_axis, y_axis, z_axis).orthonormalized()


func _get_held_item_only_xf(item: Grabbable3D) -> Transform3D:
	if item == null:
		return Transform3D.IDENTITY
	var item_rot: Basis = item.get_grip_rotation_basis() if item.has_method(&"get_grip_rotation_basis") else Basis.IDENTITY
	var item_pos: Vector3 = item.get_grip_position_offset() if item.has_method(&"get_grip_position_offset") else Vector3.ZERO
	return Transform3D(item_rot, item_pos)


func _is_weapon_item(item: Grabbable3D) -> bool:
	if item == null:
		return false
	if item.has_method(&"is_weapon"):
		return bool(item.call(&"is_weapon"))
	return item.has_tag(&"weapon") or item.has_tag(&"weapon_ranged") or item.has_tag(&"weapon_melee") or item.has_tag(&"weapon_utility")


func _uses_weapon_left_hand_follow(item: Grabbable3D) -> bool:
	if item == null:
		return false
	if _is_weapon_item(item):
		return true
	if item.has_method(&"has_left_grip_point") and bool(item.call(&"has_left_grip_point")):
		return true
	if item.has_method(&"is_two_handed_definition") and bool(item.call(&"is_two_handed_definition")):
		return true
	if item.definition != null and (item.definition.left_hand_position_offset != Vector3.ZERO or item.definition.left_hand_rotation_degrees != Vector3.ZERO):
		return true
	return false


func _compute_weapon_left_hand_in_item(item: Grabbable3D) -> Transform3D:
	var left_grip_local: Vector3 = Vector3.ZERO
	var has_explicit_marker: bool = item != null and item.has_method(&"has_left_grip_point") and bool(item.call(&"has_left_grip_point"))
	if has_explicit_marker:
		left_grip_local = item.get_left_grip_local_offset()
	elif item != null:
		var r_grip_local: Vector3 = item.get_grip_local_offset() if item.has_method(&"get_grip_local_offset") else Vector3.ZERO
		if item.has_tag(&"weapon_melee"):
			left_grip_local = r_grip_local + Vector3(-0.025, -0.14, 0.08)
		else:
			left_grip_local = r_grip_local + Vector3(0.0, 0.02, -0.18)

	var finger_dir_in_item: Vector3
	var palm_hint_in_item: Vector3
	if item != null and item.has_tag(&"weapon_melee"):
		finger_dir_in_item = Vector3(0.75, 0.15, -0.64).normalized()
		palm_hint_in_item = Vector3(0.72, 0.45, 0.52).normalized()
	else:
		finger_dir_in_item = Vector3(0.55, 0.45, -0.70).normalized()
		palm_hint_in_item = Vector3(0.45, 0.88, -0.10).normalized()

	var l_hand_basis_in_item: Basis = _make_hand_basis_in_cam(false, finger_dir_in_item, palm_hint_in_item)
	if item != null and item.has_method(&"get_left_hand_rotation_basis"):
		l_hand_basis_in_item = (l_hand_basis_in_item * item.get_left_hand_rotation_basis()).orthonormalized()

	var l_wrist_pos: Vector3 = left_grip_local - l_hand_basis_in_item * LEFT_PALM_CENTER_IN_HAND
	if item != null and item.has_method(&"get_left_hand_position_offset"):
		l_wrist_pos += item.get_left_hand_position_offset()
	return Transform3D(l_hand_basis_in_item, l_wrist_pos)


func _is_two_handed_item(item: Grabbable3D) -> bool:
	if item == null:
		return false
	if _uses_weapon_left_hand_follow(item):
		return true
	if item.has_method(&"is_two_handed_definition") and bool(item.call(&"is_two_handed_definition")):
		return true
	if item.has_tag(&"hull_module_kit") or item.has_tag(&"window_module_kit") or item.has_tag(&"extinguisher"):
		return true
	if item.body != null and item.body.mass >= 3.0:
		return true
	return false
