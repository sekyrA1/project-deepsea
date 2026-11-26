class_name CraftGridBuilder3D
extends Node
## Construtor holográfico em 1ª pessoa desacoplado para expansão de veículos em Grid 3D.
## Lê a face exata atingida pelo raycast (grid_coord + face_bit), valida via CraftGridRules,
## projeta um ghost translúcido e solicita a adição da nova célula.

const StationCatalogScript := preload("res://game/submarine_coop/data/station_kit_catalog.gd")
const MountedThrusterScript := preload("res://addons/moving_craft_physics/craft_mounted_thruster_3d.gd")

signal build_prompt_changed(prompt_text: String, is_valid_placement: bool)
signal expansion_requested(coord: Vector3i, cell_scene_path: String, rotation_steps_y: int)
signal window_change_requested(coord: Vector3i, face_bit: int, enabled: bool, refund_kit: bool)
signal station_change_requested(coord: Vector3i, socket_name: StringName, station_scene_path: String, rotation_steps_y: int)
signal thruster_change_requested(coord: Vector3i, face_bit: int, enabled: bool, orientation_mode: int, refund_kit: bool)

enum BuildMode {
	NONE,
	HULL_EXPANSION,
	WINDOW_MODULE,
	WINDOW_REMOVE,
	STATION_PLACE,
	STATION_REMOVE,
	THRUSTER_MODULE,
	THRUSTER_REMOVE,
}

@export var head_camera: Camera3D
@export var hand_holder: PhysicsHandHolder3D
@export var required_item_tag: StringName = &"hull_expansion_kit"
@export var window_item_tag: StringName = &"window_module_kit"
@export var thruster_item_tag: StringName = &"thruster_module_kit"
@export var station_item_tag: StringName = &"station_kit"
@export var remove_window_tool_tag: StringName = &"tool_wrench"
@export var window_kit_scene: PackedScene
@export var thruster_kit_scene: PackedScene
@export var require_held_kit: bool = true
@export var max_build_distance: float = 4.6
@export var craft_hull_collision_mask: int = 2

var is_builder_enabled: bool = true
var has_target: bool = false
var has_valid_target: bool = false
var active_mode: BuildMode = BuildMode.NONE
var target_coord: Vector3i = Vector3i.ZERO
var target_source_coord: Vector3i = Vector3i.ZERO
var target_face_bit: int = 0
var target_reason: String = ""

var _assembler: GridCraftAssembler3D = null
var _ghost_mesh: MeshInstance3D = null
var _mat_valid: StandardMaterial3D
var _mat_invalid: StandardMaterial3D
var _mat_remove: StandardMaterial3D
var _last_prompt: String = ""
var _last_prompt_valid: bool = false
var _target_window_enable: bool = true
var _target_panel_size: Vector3 = Vector3(2.0, 2.5, 0.14)
var _target_face_global_transform: Transform3D = Transform3D.IDENTITY
var target_socket_name: StringName = &""
var target_station_scene_path: String = ""
var station_rotation_steps_y: int = 0
var _target_socket_transform: Transform3D = Transform3D.IDENTITY
var _target_station_size: Vector3 = Vector3(0.8, 1.2, 0.8)
var thruster_orientation_mode: int = 0
var _target_thruster_enable: bool = true


func _ready() -> void:
	add_to_group(&"craft_grid_builders")


func _exit_tree() -> void:
	if _ghost_mesh != null and is_instance_valid(_ghost_mesh):
		_ghost_mesh.queue_free()
		_ghost_mesh = null


func set_builder_enabled(enabled: bool) -> void:
	is_builder_enabled = enabled
	if not enabled:
		_clear_preview()


func _ensure_ghost_visual() -> void:
	if _ghost_mesh != null and is_instance_valid(_ghost_mesh):
		if _ghost_mesh.get_parent() == null and is_inside_tree():
			var host := get_tree().current_scene
			if host == null:
				host = get_tree().root
			host.add_child(_ghost_mesh)
		return
	if _mat_valid == null:
		_mat_valid = StandardMaterial3D.new()
		_mat_valid.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat_valid.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat_valid.albedo_color = Color(0.18, 0.92, 0.68, 0.34)
		_mat_valid.emission_enabled = true
		_mat_valid.emission = Color(0.12, 0.85, 0.62, 1.0)
		_mat_valid.emission_energy_multiplier = 0.7

		_mat_invalid = StandardMaterial3D.new()
		_mat_invalid.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat_invalid.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat_invalid.albedo_color = Color(0.95, 0.22, 0.18, 0.34)
		_mat_invalid.emission_enabled = true
		_mat_invalid.emission = Color(0.95, 0.18, 0.14, 1.0)
		_mat_invalid.emission_energy_multiplier = 0.7

		_mat_remove = StandardMaterial3D.new()
		_mat_remove.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat_remove.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat_remove.albedo_color = Color(0.96, 0.58, 0.14, 0.40)
		_mat_remove.emission_enabled = true
		_mat_remove.emission = Color(0.96, 0.54, 0.12, 1.0)
		_mat_remove.emission_energy_multiplier = 0.85

	_ghost_mesh = MeshInstance3D.new()
	_ghost_mesh.name = "GridExpansionGhost"
	_ghost_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost_mesh.visible = false
	var box := BoxMesh.new()
	box.size = Vector3(1.96, 2.46, 1.96)
	_ghost_mesh.mesh = box
	if is_inside_tree():
		var host := get_tree().current_scene
		if host == null:
			host = get_tree().root
		host.add_child(_ghost_mesh)


func get_assembler() -> GridCraftAssembler3D:
	if _assembler != null and is_instance_valid(_assembler) and _assembler.is_inside_tree():
		return _assembler
	if not is_inside_tree():
		return null
	var list := get_tree().get_nodes_in_group(&"craft_grid_assemblers")
	if not list.is_empty() and list[0] is GridCraftAssembler3D:
		_assembler = list[0] as GridCraftAssembler3D
	return _assembler


func is_holding_expansion_kit() -> bool:
	if not require_held_kit:
		return true
	return hand_holder != null and hand_holder.has_held_tag(required_item_tag)


func is_holding_window_kit() -> bool:
	return hand_holder != null and hand_holder.has_held_tag(window_item_tag)


func is_holding_thruster_kit() -> bool:
	return hand_holder != null and hand_holder.has_held_tag(thruster_item_tag)


func rotate_thruster_preview() -> void:
	thruster_orientation_mode = (thruster_orientation_mode + 1) % 2


func is_holding_station_kit() -> bool:
	return hand_holder != null and hand_holder.has_held_tag(station_item_tag)


func get_held_station_scene_path() -> String:
	if hand_holder == null or hand_holder.held_item == null:
		return ""
	var item := hand_holder.held_item
	if item.has_meta(&"station_scene_path"):
		return str(item.get_meta(&"station_scene_path", ""))
	if is_instance_valid(item.body) and item.body.has_meta(&"station_scene_path"):
		return str(item.body.get_meta(&"station_scene_path", ""))
	return ""


func rotate_station_preview() -> void:
	station_rotation_steps_y = (station_rotation_steps_y + 1) % 4


func is_holding_wrench() -> bool:
	return hand_holder != null and hand_holder.has_held_tag(remove_window_tool_tag)


func _get_desired_build_mode() -> BuildMode:
	if is_holding_station_kit():
		return BuildMode.STATION_PLACE
	if is_holding_thruster_kit():
		return BuildMode.THRUSTER_MODULE
	if is_holding_window_kit():
		return BuildMode.WINDOW_MODULE
	if hand_holder != null and hand_holder.has_held_tag(required_item_tag):
		return BuildMode.HULL_EXPANSION
	if not require_held_kit:
		return BuildMode.HULL_EXPANSION
	if is_holding_wrench():
		return BuildMode.WINDOW_REMOVE
	return BuildMode.NONE


func can_attempt_build() -> bool:
	return is_builder_enabled and active_mode != BuildMode.NONE and has_valid_target


func attempt_build_at_aim() -> bool:
	if not can_attempt_build():
		return false
	var assembler := get_assembler()
	if assembler == null:
		return false

	if active_mode == BuildMode.STATION_PLACE or active_mode == BuildMode.STATION_REMOVE:
		var req_path := target_station_scene_path if active_mode == BuildMode.STATION_PLACE else ""
		var rot_steps := station_rotation_steps_y if active_mode == BuildMode.STATION_PLACE else 0
		if station_change_requested.get_connections().is_empty():
			var check_st := assembler.can_set_socket_station(target_source_coord, target_socket_name, req_path)
			if not bool(check_st.get("valid", false)):
				return false
			var old_path: String = str(check_st.get("station_scene_path", ""))
			if not assembler.try_set_socket_station(target_source_coord, target_socket_name, req_path, rot_steps):
				return false
			if active_mode == BuildMode.STATION_PLACE and hand_holder != null and require_held_kit:
				hand_holder.consume_current_item()
			elif active_mode == BuildMode.STATION_REMOVE and not old_path.is_empty():
				var drop_pos := hand_holder.global_position + Vector3(0.0, 0.15, 0.0) if hand_holder != null else assembler.craft_body.to_global(assembler.grid_coord_to_local_pos(target_source_coord))
				var host := get_tree().current_scene if get_tree().current_scene != null else get_tree().root
				var spawned := StationCatalogScript.spawn_station_kit_item(host, drop_pos, old_path)
				if spawned is RigidBody3D and assembler.thruster != null:
					(spawned as RigidBody3D).linear_velocity = assembler.thruster.velocity
			return true
		station_change_requested.emit(target_source_coord, target_socket_name, req_path, rot_steps)
		return true

	if active_mode == BuildMode.THRUSTER_MODULE or active_mode == BuildMode.THRUSTER_REMOVE:
		var refund_t := (active_mode == BuildMode.THRUSTER_REMOVE)
		var eff_mode := _get_effective_thruster_mode(target_face_bit) if _target_thruster_enable else 0
		if thruster_change_requested.get_connections().is_empty():
			var check_thr := assembler.can_set_thruster(target_source_coord, target_face_bit, _target_thruster_enable)
			if not bool(check_thr.get("valid", false)):
				return false
			if not assembler.try_set_thruster(target_source_coord, target_face_bit, _target_thruster_enable, eff_mode):
				return false
			if _target_thruster_enable and hand_holder != null and require_held_kit:
				hand_holder.consume_current_item()
			elif not _target_thruster_enable and refund_t:
				_spawn_refunded_thruster_kit(assembler)
			return true
		thruster_change_requested.emit(target_source_coord, target_face_bit, _target_thruster_enable, eff_mode, refund_t)
		return true

	if active_mode == BuildMode.WINDOW_MODULE or active_mode == BuildMode.WINDOW_REMOVE:
		var refund_kit := (active_mode == BuildMode.WINDOW_REMOVE)
		if window_change_requested.get_connections().is_empty():
			var check_win := assembler.can_set_window(target_source_coord, target_face_bit, _target_window_enable)
			if not bool(check_win.get("valid", false)):
				return false
			if not assembler.try_set_window(target_source_coord, target_face_bit, _target_window_enable):
				return false
			if _target_window_enable and hand_holder != null and require_held_kit:
				hand_holder.consume_current_item()
			elif not _target_window_enable and refund_kit:
				_spawn_refunded_window_kit(assembler)
			return true
		window_change_requested.emit(target_source_coord, target_face_bit, _target_window_enable, refund_kit)
		return true

	if expansion_requested.get_connections().is_empty():
		var check := assembler.can_place_cell(target_coord)
		if not bool(check.get("valid", false)):
			return false
		if require_held_kit and hand_holder != null:
			hand_holder.consume_current_item()
		return assembler.try_add_cell(target_coord)
	expansion_requested.emit(target_coord, "", 0)
	return true


func _physics_process(_delta: float) -> void:
	var mode := _get_desired_build_mode()
	if not is_inside_tree() or not is_builder_enabled or head_camera == null or mode == BuildMode.NONE:
		_clear_preview("")
		return

	var assembler := get_assembler()
	if assembler == null or assembler.craft_body == null:
		_clear_preview("")
		return

	var space_state := head_camera.get_world_3d().direct_space_state
	var origin := head_camera.global_position
	var ray_end := origin + (-head_camera.global_transform.basis.z * max_build_distance)
	var query := PhysicsRayQueryParameters3D.create(origin, ray_end, craft_hull_collision_mask)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	if mode == BuildMode.STATION_PLACE:
		_update_station_place_preview(assembler, origin, ray_end)
		return

	if mode == BuildMode.WINDOW_REMOVE:
		if _try_update_station_remove_preview(assembler, origin, ray_end):
			return

	var hit := space_state.intersect_ray(query)

	if mode == BuildMode.WINDOW_REMOVE:
		var hit_dist := origin.distance_to(hit["position"]) if not hit.is_empty() else max_build_distance
		if _try_update_thruster_remove_preview(assembler, origin, ray_end, hit_dist):
			return

	if hit.is_empty() or hit.get("collider") != assembler.craft_body:
		if mode == BuildMode.WINDOW_REMOVE:
			_clear_preview("")
		elif mode == BuildMode.THRUSTER_MODULE:
			_clear_preview("[Kit de Propulsor] Mire em uma parede, piso ou teto externo do submarino")
		elif mode == BuildMode.WINDOW_MODULE:
			_clear_preview("[Kit de Janela] Mire em uma parede ou teto externo para instalar/remover janela")
		else:
			_clear_preview("[Kit de Expansão] Mire em uma parede externa, teto ou vidro da proa")
		return

	var resolved := _resolve_candidate_coord(assembler, hit)
	if not bool(resolved.get("ok", false)):
		if mode == BuildMode.WINDOW_REMOVE:
			_clear_preview("")
		elif mode == BuildMode.THRUSTER_MODULE:
			_clear_preview("[Kit de Propulsor] Mire em uma face externa do casco")
		elif mode == BuildMode.WINDOW_MODULE:
			_clear_preview("[Kit de Janela] Mire em uma face do casco")
		else:
			_clear_preview("[Kit de Expansão] Mire em uma face do casco para expandir")
		return

	active_mode = mode
	target_coord = resolved["coord"]
	target_source_coord = resolved["source_coord"]
	target_face_bit = int(resolved["face_bit"])

	if mode == BuildMode.WINDOW_REMOVE:
		if assembler.has_thruster_at(target_source_coord, target_face_bit):
			var check_trem := assembler.can_set_thruster(target_source_coord, target_face_bit, false)
			has_target = true
			has_valid_target = bool(check_trem.get("valid", false))
			if not has_valid_target:
				_clear_preview("")
				return
			active_mode = BuildMode.THRUSTER_REMOVE
			_target_thruster_enable = false
			_cache_target_face_visuals(check_trem, assembler)
			_update_thruster_ghost_transform(assembler, true)
			_emit_prompt_if_changed("[Clique Esq] Remover Propulsor (Devolve Kit)", true)
			return
		if not assembler.has_window_at(target_source_coord, target_face_bit):
			_clear_preview("")
			return
		var check_rem := assembler.can_set_window(target_source_coord, target_face_bit, false)
		has_target = true
		has_valid_target = bool(check_rem.get("valid", false))
		if not has_valid_target:
			_clear_preview("")
			return
		_target_window_enable = false
		_cache_target_face_visuals(check_rem)
		_update_window_ghost_transform()
		_emit_prompt_if_changed("[Clique Esq] Remover Janela (Devolve Kit)", true)
		return

	if mode == BuildMode.THRUSTER_MODULE:
		_target_thruster_enable = true
		var check_t := assembler.can_set_thruster(target_source_coord, target_face_bit, true)
		has_target = true
		has_valid_target = bool(check_t.get("valid", false))
		target_reason = str(check_t.get("reason", ""))
		_cache_target_face_visuals(check_t, assembler)
		_update_thruster_ghost_transform(assembler, false)
		var eff_m := _get_effective_thruster_mode(target_face_bit)
		var dir_label := _describe_thruster_mode(target_face_bit, eff_m)
		var rotate_hint := " | [R] Mudar Direção" if (target_face_bit != CraftGridRules.NeighborBit.POS_Z and target_face_bit != CraftGridRules.NeighborBit.NEG_Z) else ""
		var t_prompt := (
			"[Clique Esq] Instalar Propulsor (%s)%s" % [dir_label, rotate_hint]
			if has_valid_target
			else "[Bloqueado] %s" % target_reason
		)
		_emit_prompt_if_changed(t_prompt, has_valid_target)
		return

	if mode == BuildMode.WINDOW_MODULE:
		var already_win := assembler.has_window_at(target_source_coord, target_face_bit)
		_target_window_enable = not already_win
		var check_w := assembler.can_set_window(target_source_coord, target_face_bit, _target_window_enable)
		has_target = true
		has_valid_target = bool(check_w.get("valid", false))
		target_reason = str(check_w.get("reason", ""))
		_cache_target_face_visuals(check_w, assembler)
		_update_window_ghost_transform()
		var w_prompt := ""
		if _target_window_enable:
			w_prompt = (
				"[Clique Esq] Instalar Janela Blindada"
				if has_valid_target
				else "[Bloqueado] %s" % target_reason
			)
		else:
			w_prompt = "[Clique Esq] Remover Janela" if has_valid_target else "[Bloqueado] %s" % target_reason
		_emit_prompt_if_changed(w_prompt, has_valid_target)
		return

	var check := assembler.can_place_cell(target_coord)
	has_target = true
	has_valid_target = bool(check.get("valid", false))
	target_reason = str(check.get("reason", ""))

	_update_ghost_transform(assembler)
	var prompt := (
		"[Clique Esq] Expandir Casco em %s" % str(target_coord)
		if has_valid_target
		else "[Bloqueado %s] %s" % [str(target_coord), target_reason]
	)
	_emit_prompt_if_changed(prompt, has_valid_target)


func _resolve_candidate_coord(assembler: GridCraftAssembler3D, hit: Dictionary) -> Dictionary:
	var craft_body := assembler.craft_body
	var shape_idx := int(hit.get("shape", -1))
	if shape_idx < 0:
		return {"ok": false}

	var owner_id := craft_body.shape_find_owner(shape_idx)
	var owner_obj := craft_body.shape_owner_get_owner(owner_id)
	var source_coord: Vector3i
	var face_bit := 0

	if owner_obj != null and owner_obj.has_meta(&"grid_coord"):
		source_coord = owner_obj.get_meta(&"grid_coord")
		face_bit = int(owner_obj.get_meta(&"face_bit", 0))
	else:
		source_coord = assembler.world_to_grid_coord(hit["position"])

	var dir := _direction_from_face_bit(face_bit)
	if dir == Vector3i.ZERO:
		var local_hit: Vector3 = craft_body.to_local(hit["position"])
		var cell_center := assembler.grid_coord_to_local_pos(source_coord)
		var cell_size := assembler.get_cell_size()
		var delta := local_hit - cell_center
		var norm := Vector3(
			delta.x / maxf(0.1, cell_size.x * 0.5),
			delta.y / maxf(0.1, cell_size.y * 0.5),
			delta.z / maxf(0.1, cell_size.z * 0.5)
		)
		if absf(norm.x) >= absf(norm.y) and absf(norm.x) >= absf(norm.z):
			dir = Vector3i(1 if norm.x >= 0.0 else -1, 0, 0)
		elif absf(norm.y) >= absf(norm.x) and absf(norm.y) >= absf(norm.z):
			dir = Vector3i(0, 1 if norm.y >= 0.0 else -1, 0)
		else:
			dir = Vector3i(0, 0, 1 if norm.z >= 0.0 else -1)

	var resolved_face_bit := face_bit if face_bit != 0 else _face_bit_from_direction(dir)
	return {
		"ok": true,
		"coord": source_coord + dir,
		"source_coord": source_coord,
		"face_bit": resolved_face_bit,
	}


func _face_bit_from_direction(dir: Vector3i) -> int:
	if dir == Vector3i(1, 0, 0):
		return CraftGridRules.NeighborBit.POS_X
	if dir == Vector3i(-1, 0, 0):
		return CraftGridRules.NeighborBit.NEG_X
	if dir == Vector3i(0, 1, 0):
		return CraftGridRules.NeighborBit.POS_Y
	if dir == Vector3i(0, -1, 0):
		return CraftGridRules.NeighborBit.NEG_Y
	if dir == Vector3i(0, 0, 1):
		return CraftGridRules.NeighborBit.POS_Z
	if dir == Vector3i(0, 0, -1):
		return CraftGridRules.NeighborBit.NEG_Z
	return 0


func _direction_from_face_bit(face_bit: int) -> Vector3i:
	match face_bit:
		CraftGridRules.NeighborBit.POS_X:
			return Vector3i(1, 0, 0)
		CraftGridRules.NeighborBit.NEG_X:
			return Vector3i(-1, 0, 0)
		CraftGridRules.NeighborBit.POS_Y:
			return Vector3i(0, 1, 0)
		CraftGridRules.NeighborBit.NEG_Y:
			return Vector3i(0, -1, 0)
		CraftGridRules.NeighborBit.POS_Z:
			return Vector3i(0, 0, 1)
		CraftGridRules.NeighborBit.NEG_Z:
			return Vector3i(0, 0, -1)
	return Vector3i.ZERO


func _update_ghost_transform(assembler: GridCraftAssembler3D) -> void:
	_ensure_ghost_visual()
	if _ghost_mesh == null:
		return
	var box := _ghost_mesh.mesh as BoxMesh
	if box != null:
		box.size = assembler.get_cell_size() * 0.985
	_ghost_mesh.material_override = _mat_valid if has_valid_target else _mat_invalid
	_ghost_mesh.global_transform = assembler.craft_body.global_transform * Transform3D(
		Basis.IDENTITY,
		assembler.grid_coord_to_local_pos(target_coord)
	)
	_ghost_mesh.visible = true


func _cache_target_face_visuals(check: Dictionary, assembler: GridCraftAssembler3D = null) -> void:
	var face_node: Variant = check.get("face_node", null)
	if face_node is Node3D and is_instance_valid(face_node):
		var fn := face_node as Node3D
		_target_face_global_transform = fn.global_transform
		_target_panel_size = check.get("panel_size", Vector3(1.6, 2.0, 0.22))
		return
	var target_asm := assembler if assembler != null else get_assembler()
	if target_asm != null and target_asm.craft_body != null:
		var cell_center := target_asm.grid_coord_to_local_pos(target_source_coord)
		var d := Vector3(_direction_from_face_bit(target_face_bit))
		var cs := target_asm.get_cell_size()
		var offset := Vector3(d.x * cs.x * 0.5, d.y * cs.y * 0.5, d.z * cs.z * 0.5)
		_target_face_global_transform = target_asm.craft_body.global_transform * Transform3D(Basis.IDENTITY, cell_center + offset)
		var fallback_tangent := Vector3.ONE - d.abs()
		_target_panel_size = fallback_tangent * 1.45 + d.abs() * 0.22


func _update_window_ghost_transform() -> void:
	_ensure_ghost_visual()
	if _ghost_mesh == null:
		return
	var box := _ghost_mesh.mesh as BoxMesh
	if box != null:
		box.size = _target_panel_size + Vector3(0.03, 0.03, 0.03)
	if not _target_window_enable and _mat_remove != null:
		_ghost_mesh.material_override = _mat_remove
	else:
		_ghost_mesh.material_override = _mat_valid if has_valid_target else _mat_invalid
	_ghost_mesh.global_transform = _target_face_global_transform
	_ghost_mesh.visible = true


func _spawn_refunded_window_kit(assembler: GridCraftAssembler3D) -> void:
	var kit_scene := window_kit_scene
	if kit_scene == null and ResourceLoader.exists("res://game/submarine_coop/items/item_window_kit.tscn"):
		kit_scene = load("res://game/submarine_coop/items/item_window_kit.tscn") as PackedScene
	if kit_scene == null:
		return
	var instance := kit_scene.instantiate() as Node3D
	if instance == null:
		return
	var host := get_tree().current_scene
	if host == null:
		host = get_tree().root
	host.add_child(instance)
	if hand_holder != null and is_instance_valid(hand_holder):
		instance.global_position = hand_holder.global_position + Vector3(0.0, 0.15, 0.0)
	elif assembler != null and assembler.craft_body != null:
		instance.global_position = assembler.craft_body.to_global(assembler.grid_coord_to_local_pos(target_source_coord))
	if instance is RigidBody3D and assembler != null and assembler.thruster != null:
		(instance as RigidBody3D).linear_velocity = assembler.thruster.velocity


func _get_effective_thruster_mode(face_bit: int) -> int:
	if face_bit == CraftGridRules.NeighborBit.POS_Z or face_bit == CraftGridRules.NeighborBit.NEG_Z:
		return 0
	return posmod(thruster_orientation_mode, 2)


func _describe_thruster_mode(face_bit: int, eff_mode: int) -> String:
	if eff_mode == 1 and face_bit != CraftGridRules.NeighborBit.POS_Z and face_bit != CraftGridRules.NeighborBit.NEG_Z:
		return "Avante/Ré"
	match face_bit:
		CraftGridRules.NeighborBit.POS_Z:
			return "Popa -> Avante"
		CraftGridRules.NeighborBit.NEG_Z:
			return "Proa -> Ré"
		CraftGridRules.NeighborBit.POS_X:
			return "Lateral Estibordo -> Esq/Guinada"
		CraftGridRules.NeighborBit.NEG_X:
			return "Lateral Bombordo -> Dir/Guinada"
		CraftGridRules.NeighborBit.NEG_Y:
			return "Fundo -> Subir"
		CraftGridRules.NeighborBit.POS_Y:
			return "Teto -> Descer"
	return "Perpendicular"


func _update_thruster_ghost_transform(assembler: GridCraftAssembler3D, is_remove: bool) -> void:
	_ensure_ghost_visual()
	if _ghost_mesh == null:
		return
	var box := _ghost_mesh.mesh as BoxMesh
	if box != null:
		box.size = Vector3(0.68, 0.68, 0.68)
	if is_remove and _mat_remove != null:
		_ghost_mesh.material_override = _mat_remove
	else:
		_ghost_mesh.material_override = _mat_valid if has_valid_target else _mat_invalid
	var out_n: Vector3 = MountedThrusterScript.outward_normal_from_face_bit(target_face_bit)
	var cs := assembler.get_cell_size()
	var cell_center := assembler.grid_coord_to_local_pos(target_source_coord) + Vector3(0.0, cs.y * 0.5, 0.0)
	var face_local := cell_center + Vector3(out_n.x * cs.x * 0.5, out_n.y * cs.y * 0.5, out_n.z * cs.z * 0.5)
	var xf := assembler.craft_body.global_transform * Transform3D(Basis.IDENTITY, face_local + out_n * 0.22)
	_ghost_mesh.global_transform = xf
	_ghost_mesh.visible = true


func _spawn_refunded_thruster_kit(assembler: GridCraftAssembler3D) -> void:
	var kit_scene := thruster_kit_scene
	if kit_scene == null and ResourceLoader.exists("res://game/submarine_coop/items/item_thruster_kit.tscn"):
		kit_scene = load("res://game/submarine_coop/items/item_thruster_kit.tscn") as PackedScene
	if kit_scene == null:
		return
	var instance := kit_scene.instantiate() as Node3D
	if instance == null:
		return
	var host := get_tree().current_scene
	if host == null:
		host = get_tree().root
	host.add_child(instance)
	if hand_holder != null and is_instance_valid(hand_holder):
		instance.global_position = hand_holder.global_position + Vector3(0.0, 0.15, 0.0)
	elif assembler != null and assembler.craft_body != null:
		instance.global_position = assembler.craft_body.to_global(assembler.grid_coord_to_local_pos(target_source_coord))
	if instance is RigidBody3D and assembler != null and assembler.thruster != null:
		(instance as RigidBody3D).linear_velocity = assembler.thruster.velocity


func _update_station_ghost_transform(is_remove: bool) -> void:
	_ensure_ghost_visual()
	if _ghost_mesh == null:
		return
	var box := _ghost_mesh.mesh as BoxMesh
	if box != null:
		box.size = _target_station_size
	if is_remove and _mat_remove != null:
		_ghost_mesh.material_override = _mat_remove
	else:
		_ghost_mesh.material_override = _mat_valid if has_valid_target else _mat_invalid
	var rot_basis := Basis(Vector3.UP, float(station_rotation_steps_y) * PI * 0.5) if not is_remove else Basis.IDENTITY
	var xf := _target_socket_transform
	xf.basis = xf.basis * rot_basis
	xf.origin += xf.basis.y * (_target_station_size.y * 0.5)
	_ghost_mesh.global_transform = xf
	_ghost_mesh.visible = true


func _update_station_place_preview(assembler: GridCraftAssembler3D, origin: Vector3, ray_end: Vector3) -> void:
	var st_path := get_held_station_scene_path()
	if st_path.is_empty():
		_clear_preview("[Kit de Estação] Kit sem estação definida")
		return
	var st_name: String = StationCatalogScript.get_display_name(st_path)
	var space_state := head_camera.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(origin, ray_end, craft_hull_collision_mask)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	var hit := space_state.intersect_ray(q)
	var ref_pos: Vector3 = hit.get("position", origin + (ray_end - origin).normalized() * 2.2)

	var best_socket: CraftSocket3D = null
	var best_coord := Vector3i.ZERO
	var best_dist := 1.85
	for coord in assembler.get_all_coords():
		for s in assembler.get_all_cell_sockets(coord):
			if not s.is_visible_in_tree():
				continue
			if not StationCatalogScript.is_socket_compatible(st_path, StringName(s.name)):
				continue
			var d := s.global_position.distance_to(ref_pos)
			if d < best_dist:
				best_dist = d
				best_socket = s
				best_coord = coord

	if best_socket == null:
		_clear_preview("[%s] Mire no piso ou parede interna livre do submarino" % st_name)
		return

	active_mode = BuildMode.STATION_PLACE
	target_source_coord = best_coord
	target_socket_name = StringName(best_socket.name)
	target_station_scene_path = st_path
	_target_socket_transform = best_socket.global_transform
	_target_station_size = StationCatalogScript.get_ghost_size(st_path)

	var check := assembler.can_set_socket_station(best_coord, target_socket_name, st_path)
	has_target = true
	has_valid_target = bool(check.get("valid", false))
	target_reason = str(check.get("reason", ""))
	_update_station_ghost_transform(false)
	var prompt := "[Clique Esq] Instalar %s | [R] Girar" % st_name if has_valid_target else "[Bloqueado] %s" % target_reason
	_emit_prompt_if_changed(prompt, has_valid_target)


func _try_update_station_remove_preview(assembler: GridCraftAssembler3D, origin: Vector3, ray_end: Vector3) -> bool:
	var ray_dir := (ray_end - origin).normalized()
	var best_socket: CraftSocket3D = null
	var best_coord := Vector3i.ZERO
	var best_path := ""
	var best_score := 999.0

	for coord in assembler.get_all_coords():
		for s in assembler.get_all_cell_sockets(coord):
			if s.get_child_count() == 0:
				continue
			var st_path := assembler.get_socket_station_path(coord, StringName(s.name))
			if not StationCatalogScript.is_relocatable(st_path):
				continue
			var center := s.global_position + s.global_transform.basis.y * 0.55
			var to_center := center - origin
			var along := to_center.dot(ray_dir)
			if along < 0.2 or along > max_build_distance:
				continue
			var perp := (origin + ray_dir * along).distance_to(center)
			if perp <= 0.62 and along < best_score:
				best_score = along
				best_socket = s
				best_coord = coord
				best_path = st_path

	if best_socket == null:
		return false

	active_mode = BuildMode.STATION_REMOVE
	target_source_coord = best_coord
	target_socket_name = StringName(best_socket.name)
	target_station_scene_path = ""
	_target_socket_transform = best_socket.global_transform
	_target_station_size = StationCatalogScript.get_ghost_size(best_path)
	has_target = true
	has_valid_target = true
	_update_station_ghost_transform(true)
	var st_name := StationCatalogScript.get_display_name(best_path)
	_emit_prompt_if_changed("[Clique Esq] Desmontar %s (Devolve Kit)" % st_name, true)
	return true


func _try_update_thruster_remove_preview(
	assembler: GridCraftAssembler3D,
	origin: Vector3,
	ray_end: Vector3,
	max_ray_dist: float
) -> bool:
	var ray_dir := (ray_end - origin).normalized()
	var best_thr: Node3D = null
	var best_score := 999.0

	for coord in assembler.get_all_coords():
		var cell_node := assembler.get_cell_node(coord)
		if not (cell_node is GridHullCell3D):
			continue
		for thr in (cell_node as GridHullCell3D).get_active_mounted_thrusters():
			if not is_instance_valid(thr):
				continue
			var pod_center := thr.global_transform * Vector3(0.0, 0.0, -0.30)
			var to_center := pod_center - origin
			var along := to_center.dot(ray_dir)
			if along < 0.15 or along > minf(max_build_distance, max_ray_dist + 0.65):
				continue
			var perp := (origin + ray_dir * along).distance_to(pod_center)
			if perp <= 0.52 and along < best_score:
				best_score = along
				best_thr = thr

	if best_thr == null:
		return false

	var t_coord: Vector3i = best_thr.get("grid_coord")
	var t_face: int = int(best_thr.get("face_bit"))
	var check_trem := assembler.can_set_thruster(t_coord, t_face, false)
	if not bool(check_trem.get("valid", false)):
		return false

	active_mode = BuildMode.THRUSTER_REMOVE
	target_coord = t_coord + _direction_from_face_bit(t_face)
	target_source_coord = t_coord
	target_face_bit = t_face
	_target_thruster_enable = false
	has_target = true
	has_valid_target = true
	_cache_target_face_visuals(check_trem, assembler)
	_update_thruster_ghost_transform(assembler, true)
	_emit_prompt_if_changed("[Clique Esq] Remover Propulsor (Devolve Kit)", true)
	return true


func _clear_preview(fallback_prompt: String = "") -> void:
	has_target = false
	has_valid_target = false
	active_mode = BuildMode.NONE
	target_reason = ""
	if _ghost_mesh != null:
		_ghost_mesh.visible = false
	_emit_prompt_if_changed(fallback_prompt, true)


func _emit_prompt_if_changed(text: String, is_valid_placement: bool) -> void:
	if _last_prompt == text and _last_prompt_valid == is_valid_placement:
		return
	_last_prompt = text
	_last_prompt_valid = is_valid_placement
	build_prompt_changed.emit(text, is_valid_placement)
