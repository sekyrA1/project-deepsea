class_name Grabbable3D
extends Node
## Micro-componente que transforma qualquer RigidBody3D em um objeto manipulável.
## 100% agnóstico de jogo: funciona para ferramentas, combustível, caixas, armas ou itens de puzzle.

signal picked_up(holder: Node3D)
signal released(last_holder: Node3D)
signal thrown(last_holder: Node3D, impulse: Vector3)
signal activated_in_hand(holder: Node3D)
signal loot_damaged(current_hp: float, max_hp: float, impact_speed: float)
signal loot_shattered()

@export var definition: ItemDefinition
@export var fallback_tags: Array[StringName] = []
@export var fallback_name: String = "Objeto"
@export var default_throw_impulse: float = 11.0
@export var grip_point: Node3D
@export var left_grip_point: Node3D
@export var override_fragile_loot: bool = false
@export var fallback_base_value: int = 0

var body: RigidBody3D
var current_holder: Node3D = null
var current_hand_holder: Node = null
var is_stowed: bool = false
var is_network_proxy: bool = false
var max_loot_health: float = 100.0
var current_loot_health: float = 100.0
var remaining_ammo_units: int = -1
var stored_backpack_items: Array[Dictionary] = []
var _base_collision_layer: int = 0
var _base_collision_mask: int = 0
var _has_saved_physics_state: bool = false
var _saved_collision_mask: int = 0
var _saved_angular_damp: float = 0.0
var _saved_lock_rotation: bool = false
var _saved_can_sleep: bool = true
var _saved_interp_mode: Node.PhysicsInterpolationMode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
var _world_parent: Node = null
var _attached_socket: Node3D = null
var _prev_linear_velocity: Vector3 = Vector3.ZERO
var _spawn_grace_timer: float = 0.25
var _impact_cooldown: float = 0.0
var _fragile_materials_cached: bool = false
var _original_mesh_colors: Dictionary = {}


func _ready() -> void:
	body = get_parent() as RigidBody3D
	assert(body != null, "Grabbable3D precisa ser filho direto de um RigidBody3D.")
	if definition != null and definition.max_loot_health > 0.0:
		max_loot_health = definition.max_loot_health
	current_loot_health = max_loot_health
	if body != null:
		body.add_to_group(&"grabbable_bodies")
		_base_collision_layer = body.collision_layer
		_base_collision_mask = body.collision_mask
		if is_fragile():
			body.contact_monitor = true
			body.max_contacts_reported = maxi(body.max_contacts_reported, 4)
			if not body.body_entered.is_connected(_on_body_entered_impact):
				body.body_entered.connect(_on_body_entered_impact)


func _physics_process(delta: float) -> void:
	if _spawn_grace_timer > 0.0:
		_spawn_grace_timer = maxf(0.0, _spawn_grace_timer - delta)
	if _impact_cooldown > 0.0:
		_impact_cooldown = maxf(0.0, _impact_cooldown - delta)
	if not is_instance_valid(body) or is_network_proxy:
		return
	if body.freeze or current_holder != null:
		_prev_linear_velocity = Vector3.ZERO
		return
	if is_fragile() and current_loot_health > 0.0 and _spawn_grace_timer <= 0.0 and _impact_cooldown <= 0.0:
		var vel_delta := (_prev_linear_velocity - body.linear_velocity).length()
		var threshold := get_impact_speed_threshold()
		if vel_delta >= threshold and _prev_linear_velocity.length() > body.linear_velocity.length() + 0.8:
			_impact_cooldown = 0.12
			apply_impact_speed(maxf(_prev_linear_velocity.length(), vel_delta))
	_prev_linear_velocity = body.linear_velocity


func set_network_proxy(is_proxy: bool) -> void:
	is_network_proxy = is_proxy
	if body == null:
		return
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = is_proxy or is_stowed


func set_stowed(stowed: bool, keep_frozen: bool = false) -> void:
	is_stowed = stowed
	if not is_instance_valid(body):
		return
	body.visible = not stowed
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	var held_in_hand: bool = current_holder != null
	body.freeze = stowed or keep_frozen or held_in_hand
	if stowed or held_in_hand:
		body.collision_layer = 0
		body.collision_mask = 0
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.sleeping = true
	else:
		body.collision_layer = _base_collision_layer
		if _has_saved_physics_state:
			body.collision_mask = _saved_collision_mask
		elif _base_collision_mask != 0:
			body.collision_mask = _base_collision_mask


func has_tag(tag: StringName) -> bool:
	if tag == &"":
		return true
	if definition != null and definition.has_tag(tag):
		return true
	return fallback_tags.has(tag)


func get_display_name() -> String:
	var base_name := definition.display_name if definition != null else fallback_name
	if is_fragile() and current_loot_health < max_loot_health - 0.5:
		return "%s [%d%%]" % [base_name, roundi(get_loot_health_ratio() * 100.0)]
	return base_name


func is_fragile() -> bool:
	if override_fragile_loot or has_tag(&"fragile_loot"):
		return true
	return definition != null and definition.is_fragile_loot


func get_impact_speed_threshold() -> float:
	if definition != null and definition.impact_speed_threshold > 0.0:
		return definition.impact_speed_threshold
	return 5.8


func get_impact_damage_per_mps() -> float:
	if definition != null and definition.impact_damage_per_mps > 0.0:
		return definition.impact_damage_per_mps
	return 12.5


func get_loot_health_ratio() -> float:
	if max_loot_health <= 0.001:
		return 0.0
	return clampf(current_loot_health / max_loot_health, 0.0, 1.0)


func get_value_multiplier() -> float:
	if not is_fragile():
		return 1.0
	if current_loot_health <= 0.0:
		return 0.0
	return get_loot_health_ratio()


func set_loot_health_ratio(ratio: float) -> void:
	current_loot_health = clampf(ratio, 0.0, 1.0) * max_loot_health
	_apply_fragile_visual_state()


func apply_impact_speed(impact_speed: float) -> void:
	if not is_fragile() or current_loot_health <= 0.0:
		return
	var threshold := get_impact_speed_threshold()
	if impact_speed <= threshold:
		return
	var dmg := (impact_speed - threshold) * get_impact_damage_per_mps()
	apply_loot_damage(dmg, impact_speed)


func apply_loot_damage(amount: float, impact_speed: float = 0.0) -> void:
	if not is_fragile() or amount <= 0.0 or current_loot_health <= 0.0:
		return
	current_loot_health = maxf(0.0, current_loot_health - amount)
	_apply_fragile_visual_state()
	loot_damaged.emit(current_loot_health, max_loot_health, impact_speed)
	if current_loot_health <= 0.0:
		loot_shattered.emit()
		consume_safely()


func _on_body_entered_impact(other: Node) -> void:
	if is_network_proxy or not is_fragile() or current_holder != null:
		return
	if _spawn_grace_timer > 0.0 or _impact_cooldown > 0.0:
		return
	if other == current_holder:
		return
	var current_spd := body.linear_velocity.length() if is_instance_valid(body) else 0.0
	var impact_spd := maxf(_prev_linear_velocity.length(), current_spd)
	if impact_spd > get_impact_speed_threshold():
		_impact_cooldown = 0.12
		apply_impact_speed(impact_spd)


func _apply_fragile_visual_state() -> void:
	if not is_instance_valid(body):
		return
	var ratio := get_loot_health_ratio()
	for child in body.find_children("*", "MeshInstance3D", true, false):
		var mesh_inst := child as MeshInstance3D
		if mesh_inst == null:
			continue
		var iid := mesh_inst.get_instance_id()
		if not _original_mesh_colors.has(iid):
			var src_mat: Material = mesh_inst.material_override
			if src_mat == null and mesh_inst.mesh != null and mesh_inst.mesh.get_surface_count() > 0:
				src_mat = mesh_inst.get_active_material(0)
			if not (src_mat is StandardMaterial3D):
				continue
			var cloned := src_mat.duplicate() as StandardMaterial3D
			mesh_inst.material_override = cloned
			_original_mesh_colors[iid] = {
				"albedo": cloned.albedo_color,
				"emission_energy": cloned.emission_energy_multiplier,
			}
		var mat := mesh_inst.material_override as StandardMaterial3D
		if mat != null and _original_mesh_colors.has(iid):
			var orig: Dictionary = _original_mesh_colors[iid]
			var orig_col: Color = orig["albedo"]
			var damaged_col := orig_col.lerp(Color(0.32, 0.12, 0.10, orig_col.a), 1.0 - ratio)
			mat.albedo_color = damaged_col
			if mat.emission_enabled:
				mat.emission_energy_multiplier = float(orig["emission_energy"]) * lerpf(0.2, 1.0, ratio)


func get_throw_impulse() -> float:
	return definition.throw_impulse if definition != null else default_throw_impulse


func on_grabbed(holder: Node3D, hand_node: Node = null) -> void:
	current_holder = holder
	current_hand_holder = hand_node
	if not _has_saved_physics_state:
		_saved_collision_mask = body.collision_mask
		_saved_angular_damp = body.angular_damp
		_saved_lock_rotation = body.lock_rotation
		_saved_can_sleep = body.can_sleep
		_saved_interp_mode = body.physics_interpolation_mode
		_has_saved_physics_state = true
	if _world_parent == null and body.get_parent() != null and not is_socket_attached():
		_world_parent = body.get_parent()
	# Desliga completamente a fisica/colisao enquanto o objeto esta preso no socket da mao
	body.gravity_scale = 0.0
	body.can_sleep = true
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	body.lock_rotation = true
	body.angular_damp = 25.0
	body.angular_velocity = Vector3.ZERO
	body.linear_velocity = Vector3.ZERO
	body.collision_layer = 0
	body.collision_mask = 0
	body.sleeping = true
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if holder is CollisionObject3D:
		body.add_collision_exception_with(holder)
	picked_up.emit(holder)


func is_socket_attached() -> bool:
	return _attached_socket != null and is_instance_valid(_attached_socket) and is_instance_valid(body) and body.get_parent() == _attached_socket


func attach_to_hand_socket(socket: Node3D, local_xf: Transform3D = Transform3D.IDENTITY) -> void:
	if not is_instance_valid(body) or socket == null or not is_instance_valid(socket):
		return
	if _world_parent == null and body.get_parent() != null and body.get_parent() != socket:
		_world_parent = body.get_parent()
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	body.collision_layer = 0
	body.collision_mask = 0
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.sleeping = true
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if body.get_parent() != socket:
		body.set_meta(&"_socket_reparenting", true)
		body.reparent(socket, false)
		body.remove_meta(&"_socket_reparenting")
	_attached_socket = socket
	body.transform = local_xf


func detach_from_hand_socket(target_parent: Node = null, release_world_xf: Transform3D = Transform3D(), use_release_xf: bool = false) -> void:
	if not is_instance_valid(body):
		_attached_socket = null
		return
	var saved_world_xf: Transform3D = release_world_xf if use_release_xf else (body.global_transform if body.is_inside_tree() else Transform3D.IDENTITY)
	var dest_parent: Node = target_parent
	if dest_parent == null or not is_instance_valid(dest_parent):
		if _world_parent != null and is_instance_valid(_world_parent) and _world_parent.is_inside_tree():
			dest_parent = _world_parent
		elif body.get_tree() != null and body.get_tree().current_scene != null:
			dest_parent = body.get_tree().current_scene
		elif body.get_tree() != null:
			dest_parent = body.get_tree().root
	if dest_parent != null and body.get_parent() != dest_parent:
		body.set_meta(&"_socket_reparenting", true)
		body.reparent(dest_parent, true)
		body.remove_meta(&"_socket_reparenting")
	_attached_socket = null
	if body.is_inside_tree():
		body.global_transform = saved_world_xf


func on_released(inherited_velocity: Vector3 = Vector3.ZERO) -> void:
	var release_xf: Transform3D = body.global_transform if (is_instance_valid(body) and body.is_inside_tree()) else Transform3D.IDENTITY
	if is_socket_attached():
		detach_from_hand_socket(null, release_xf, true)
	if is_stowed:
		set_stowed(false, false)
	var prev := current_holder
	if prev is CollisionObject3D:
		body.remove_collision_exception_with(prev)
	current_holder = null
	current_hand_holder = null
	body.collision_layer = _base_collision_layer
	if _has_saved_physics_state:
		body.collision_mask = _saved_collision_mask
		body.angular_damp = _saved_angular_damp
		body.lock_rotation = _saved_lock_rotation
		body.can_sleep = _saved_can_sleep
		body.physics_interpolation_mode = _saved_interp_mode
		_has_saved_physics_state = false
	else:
		body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	body.freeze = false
	body.sleeping = false
	body.gravity_scale = 1.0
	body.angular_velocity = Vector3.ZERO
	body.linear_velocity = inherited_velocity
	body.reset_physics_interpolation()
	_prev_linear_velocity = inherited_velocity
	_spawn_grace_timer = 0.04
	released.emit(prev)


func get_grip_position_offset() -> Vector3:
	return definition.grip_position_offset if definition != null else Vector3.ZERO


func get_hand_position_offset() -> Vector3:
	return definition.hand_position_offset if definition != null else Vector3.ZERO


func get_hand_rotation_basis() -> Basis:
	if definition == null or definition.hand_rotation_degrees == Vector3.ZERO:
		return Basis.IDENTITY
	var deg := definition.hand_rotation_degrees
	return Basis.from_euler(Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z))).orthonormalized()


func get_both_transform() -> Transform3D:
	if definition == null:
		return Transform3D.IDENTITY
	var rot := Basis.IDENTITY
	if definition.both_rotation_degrees != Vector3.ZERO:
		var deg := definition.both_rotation_degrees
		rot = Basis.from_euler(Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z))).orthonormalized()
	return Transform3D(rot, definition.both_position_offset)


func get_grip_rotation_basis() -> Basis:
	if definition == null or definition.grip_rotation_degrees == Vector3.ZERO:
		return Basis.IDENTITY
	var deg := definition.grip_rotation_degrees
	return Basis.from_euler(Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z))).orthonormalized()


func get_grip_node() -> Node3D:
	if not is_instance_valid(body):
		return null
	if grip_point != null and is_instance_valid(grip_point):
		return grip_point
	for node_name in [&"GripPoint", &"GripMesh", &"HandleMesh", &"GripSleeveMesh", &"RubberPalmPad"]:
		var candidate := body.find_child(String(node_name), true, false)
		if candidate is Node3D:
			var local_pos := body.to_local((candidate as Node3D).global_position)
			if local_pos.length() <= 0.45:
				return candidate as Node3D
	return null


func get_grip_local_offset() -> Vector3:
	if not is_instance_valid(body):
		return Vector3.ZERO
	var node := get_grip_node()
	if node != null:
		return body.to_local(node.global_position)
	return Vector3.ZERO


func is_weapon() -> bool:
	return has_tag(&"weapon") or has_tag(&"weapon_ranged") or has_tag(&"weapon_melee") or has_tag(&"weapon_utility")


func is_two_handed_definition() -> bool:
	return definition != null and definition.two_handed


func get_left_hand_position_offset() -> Vector3:
	return definition.left_hand_position_offset if definition != null else Vector3.ZERO


func get_left_hand_rotation_basis() -> Basis:
	if definition == null or definition.left_hand_rotation_degrees == Vector3.ZERO:
		return Basis.IDENTITY
	var deg: Vector3 = definition.left_hand_rotation_degrees
	return Basis.from_euler(Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z))).orthonormalized()


func get_left_grip_node() -> Node3D:
	if not is_instance_valid(body):
		return null
	if left_grip_point != null and is_instance_valid(left_grip_point):
		return left_grip_point
	for node_name: StringName in [&"LeftHandGrip", &"LeftGripPoint", &"ForegripPoint", &"ForegripMesh"]:
		var candidate: Node = body.find_child(String(node_name), true, false)
		if candidate is Node3D:
			var local_pos: Vector3 = body.to_local((candidate as Node3D).global_position)
			if local_pos.length() <= 0.85:
				return candidate as Node3D
	return null


func has_left_grip_point() -> bool:
	return get_left_grip_node() != null


func get_left_grip_local_offset() -> Vector3:
	if not is_instance_valid(body):
		return Vector3.ZERO
	var node: Node3D = get_left_grip_node()
	if node != null:
		return body.to_local(node.global_position)
	return Vector3.ZERO


func get_icon() -> Texture2D:
	return definition.icon if definition != null else null


func is_equippable() -> bool:
	return definition != null and definition.equip_slot != &""


func get_equip_slot() -> StringName:
	return definition.equip_slot if definition != null else &""


func get_ammo_type() -> StringName:
	return definition.ammo_type if definition != null else &""


func get_ammo_units() -> int:
	if definition == null or definition.ammo_type == &"":
		return 0
	if remaining_ammo_units < 0:
		remaining_ammo_units = maxi(0, definition.ammo_amount)
	return remaining_ammo_units


func consume_ammo_units(requested: int) -> int:
	if requested <= 0:
		return 0
	var avail: int = get_ammo_units()
	if avail <= 0:
		return 0
	var taken: int = mini(avail, requested)
	remaining_ammo_units = avail - taken
	if remaining_ammo_units <= 0:
		consume_safely()
	return taken


func get_world_scene_path() -> String:
	if definition != null and not definition.world_scene_path.is_empty():
		return definition.world_scene_path
	if is_instance_valid(body) and not body.scene_file_path.is_empty():
		return body.scene_file_path
	return ""


func consume_safely() -> void:
	if current_hand_holder != null and current_hand_holder.has_method("consume_item"):
		current_hand_holder.call("consume_item", self)
	elif current_hand_holder != null and current_hand_holder.has_method("consume_current_item") and current_hand_holder.get("held_item") == self:
		current_hand_holder.call("consume_current_item")
	else:
		if current_hand_holder != null and current_hand_holder.has_method("clear_item_reference"):
			current_hand_holder.call("clear_item_reference", self)
		if is_instance_valid(body):
			body.queue_free()


func activate() -> void:
	if current_holder != null:
		activated_in_hand.emit(current_holder)
