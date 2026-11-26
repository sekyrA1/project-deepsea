@tool
class_name GridCraftAssembler3D
extends Node
## Montador em Grid 3D (Vector3i) estilo Raft / Subnautica com adaptação automática de malhas,
## suporte a CraftGridBlueprint, promoção de colisores com metadados espaciais e auto-conexão modular.

signal grid_rebuilt(cell_count: int, total_bounds: Vector3)
signal cell_rejected(cell: Vector3i, reason: String)
signal window_changed(coord: Vector3i, face_bit: int, enabled: bool)
signal thruster_changed(coord: Vector3i, face_bit: int, enabled: bool, orientation_mode: int)

@export var craft_body: PhysicsBody3D
@export var cells_parent: Node3D
@export var environment_zone: PhysicsEnvironmentZone3D
@export var thruster: CraftThruster3D
@export var impact_propagator: CraftImpactPropagator3D
@export var flood_water_plane: Node3D
@export var base_flood_plane_size: Vector2 = Vector2(2.35, 2.0)

@export_group("Blueprint e Regras 3D")
@export var blueprint: CraftGridBlueprint:
	set(value):
		blueprint = value
		if is_inside_tree() and Engine.is_editor_hint():
			call_deferred("rebuild_grid")

@export var grid_rules: CraftGridRules
@export var default_cell_scene: PackedScene
@export var quantize_existing_children: bool = false
@export var auto_rebuild_on_ready: bool = true
@export var lock_center_offset_after_first_build: bool = true
@export var keep_cockpit_at_bow_front: bool = true
@export var relocate_wall_sockets_on_expand: bool = true

@export var occupied_cells: Array[Vector3i] = [
	Vector3i(0, 0, -2),
	Vector3i(0, 0, -1),
	Vector3i(-1, 0, 0),
	Vector3i(0, 0, 0),
	Vector3i(1, 0, 0),
	Vector3i(-1, 0, 1),
	Vector3i(0, 0, 1),
	Vector3i(1, 0, 1),
	Vector3i(0, 0, 2),
	Vector3i(0, 1, 0),
]:
	set(value):
		occupied_cells = value
		if is_inside_tree() and Engine.is_editor_hint():
			call_deferred("rebuild_grid")

var spawned_cells_by_coord: Dictionary = {}
var spawned_colliders_by_coord: Dictionary = {}
var current_center_offset: Vector3 = Vector3.ZERO
var current_total_bounds: Vector3 = Vector3.ZERO

var _active_cell_size: Vector3 = Vector3(2.0, 2.5, 2.0)
var _quantized_once: bool = false
var _has_initial_center_offset: bool = false
var _runtime_blueprint_cloned: bool = false
var _last_min_coord: Vector3i = Vector3i.ZERO
var _last_max_coord: Vector3i = Vector3i.ZERO
var _runtime_window_masks: Dictionary = {}
var _runtime_thruster_maps: Dictionary = {}
var _socket_rotations: Dictionary = {}
var _flood_meshes_by_layer: Dictionary = {}
var _flood_min_layer_y: int = 0
var _flood_max_layer_y: int = 0
var _active_flood_layer_y: int = -999999


func _ready() -> void:
	add_to_group(&"craft_grid_assemblers")
	if auto_rebuild_on_ready:
		rebuild_grid.call_deferred()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_sync_flood_plane_state()


func can_place_cell(candidate: Vector3i) -> Dictionary:
	var active_rules := _get_active_rules()
	var current_coords := _get_active_coords()
	if active_rules != null:
		return active_rules.can_place_cell(current_coords, candidate)
	if current_coords.has(candidate):
		return {"valid": false, "reason": "Célula já ocupada."}
	const DIRS := [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1),
	]
	for d in DIRS:
		if current_coords.has(candidate + d):
			return {"valid": true, "reason": ""}
	return {"valid": false, "reason": "Precisa encaixar em um módulo vizinho."}


func get_cell_size() -> Vector3:
	return _active_cell_size


func _ensure_runtime_blueprint() -> void:
	if Engine.is_editor_hint() or blueprint == null or _runtime_blueprint_cloned:
		return
	var cloned := blueprint.duplicate(true) as CraftGridBlueprint
	if cloned != null:
		blueprint = cloned
		_runtime_blueprint_cloned = true


func try_add_cell(candidate: Vector3i, cell_scene: PackedScene = null, rotation_steps_y: int = 0) -> bool:
	var check := can_place_cell(candidate)
	if not bool(check.get("valid", false)):
		cell_rejected.emit(candidate, str(check.get("reason", "Posição inválida.")))
		return false

	_ensure_runtime_blueprint()
	if blueprint != null:
		var added := blueprint.set_or_add_cell(candidate, cell_scene, rotation_steps_y)
		if keep_cockpit_at_bow_front and cell_scene == null:
			_advance_bow_cockpit_if_needed(added)
	else:
		occupied_cells.append(candidate)

	rebuild_grid()
	return true


func has_window_at(coord: Vector3i, face_bit: int) -> bool:
	var cell_node := get_cell_node(coord)
	if cell_node is GridHullCell3D:
		return (cell_node as GridHullCell3D).has_window_on_face(face_bit)
	if blueprint != null:
		return blueprint.has_window_face(coord, face_bit)
	return (int(_runtime_window_masks.get(coord, 0)) & face_bit) != 0


func can_set_window(coord: Vector3i, face_bit: int, enabled: bool) -> Dictionary:
	var cell_node := get_cell_node(coord)
	if not (cell_node is GridHullCell3D):
		return {"valid": false, "reason": "Módulo de casco não encontrado."}
	var hull_cell := cell_node as GridHullCell3D
	var support := hull_cell.can_support_window_on_face(face_bit)
	if not bool(support.get("valid", false)):
		return support
	var already_window := hull_cell.has_window_on_face(face_bit)
	if enabled and already_window:
		return {"valid": false, "reason": "Esta face já possui janela."}
	if not enabled and not already_window:
		return {"valid": false, "reason": "Não há janela instalada nesta face."}
	return support


func try_set_window(coord: Vector3i, face_bit: int, enabled: bool) -> bool:
	var check := can_set_window(coord, face_bit, enabled)
	if not bool(check.get("valid", false)):
		cell_rejected.emit(coord, str(check.get("reason", "Operação de janela inválida.")))
		return false

	_ensure_runtime_blueprint()
	if blueprint != null:
		blueprint.set_window_face(coord, face_bit, enabled)
	else:
		var prev_mask := int(_runtime_window_masks.get(coord, 0))
		var next_mask := (prev_mask | face_bit) if enabled else (prev_mask & ~face_bit)
		if next_mask == 0:
			_runtime_window_masks.erase(coord)
		else:
			_runtime_window_masks[coord] = next_mask

	var cell_node := get_cell_node(coord)
	if cell_node is GridHullCell3D:
		(cell_node as GridHullCell3D).set_window_on_face(face_bit, enabled)
	window_changed.emit(coord, face_bit, enabled)
	return true


func try_install_window(coord: Vector3i, face_bit: int) -> bool:
	return try_set_window(coord, face_bit, true)


func try_remove_window(coord: Vector3i, face_bit: int) -> bool:
	return try_set_window(coord, face_bit, false)


func get_window_faces_map() -> Dictionary:
	if blueprint != null:
		return blueprint.get_window_faces_map()
	return _runtime_window_masks.duplicate()


func apply_window_faces_map(window_map: Dictionary) -> void:
	_ensure_runtime_blueprint()
	if blueprint != null:
		for entry in blueprint.cells:
			if entry != null:
				entry.window_faces_mask = int(window_map.get(entry.coord, 0))
	else:
		_runtime_window_masks = window_map.duplicate()

	for coord_key in spawned_cells_by_coord.keys():
		var cell: Variant = spawned_cells_by_coord[coord_key]
		if cell is GridHullCell3D:
			var mask := int(window_map.get(coord_key, 0))
			(cell as GridHullCell3D).apply_window_faces_mask(mask)


func has_thruster_at(coord: Vector3i, face_bit: int) -> bool:
	var cell_node := get_cell_node(coord)
	if cell_node is GridHullCell3D:
		return (cell_node as GridHullCell3D).has_thruster_on_face(face_bit)
	if blueprint != null:
		return blueprint.has_thruster_face(coord, face_bit)
	var d: Dictionary = _runtime_thruster_maps.get(coord, {})
	return d.has(face_bit)


func get_thruster_orientation_at(coord: Vector3i, face_bit: int) -> int:
	var cell_node := get_cell_node(coord)
	if cell_node is GridHullCell3D:
		return (cell_node as GridHullCell3D).get_thruster_orientation_on_face(face_bit)
	if blueprint != null:
		return blueprint.get_thruster_orientation(coord, face_bit)
	var d: Dictionary = _runtime_thruster_maps.get(coord, {})
	return int(d.get(face_bit, 0))


func can_set_thruster(coord: Vector3i, face_bit: int, enabled: bool) -> Dictionary:
	var cell_node := get_cell_node(coord)
	if not (cell_node is GridHullCell3D):
		return {"valid": false, "reason": "Módulo de casco não encontrado."}
	var hull_cell := cell_node as GridHullCell3D
	if not enabled:
		if not hull_cell.has_thruster_on_face(face_bit):
			return {"valid": false, "reason": "Não há propulsor instalado nesta face."}
		var face_node := hull_cell._get_local_face_node(CraftGridRules.rotate_face_bit_y(face_bit, -hull_cell.rotation_steps_y))
		var panel_sz := (face_node as CraftHullBlock3D).panel_size if face_node is CraftHullBlock3D else Vector3(2.0, 2.5, 0.14)
		return {"valid": true, "reason": "", "face_node": face_node, "panel_size": panel_sz}
	var support := hull_cell.can_support_thruster_on_face(face_bit)
	if not bool(support.get("valid", false)):
		return support
	if hull_cell.has_thruster_on_face(face_bit):
		return {"valid": false, "reason": "Esta face já possui propulsor instalado."}
	return support


func try_set_thruster(coord: Vector3i, face_bit: int, enabled: bool, orientation_mode: int = 0) -> bool:
	var check := can_set_thruster(coord, face_bit, enabled)
	if not bool(check.get("valid", false)):
		cell_rejected.emit(coord, str(check.get("reason", "Operação de propulsor inválida.")))
		return false

	_ensure_runtime_blueprint()
	var mode := posmod(orientation_mode, 2)
	if blueprint != null:
		blueprint.set_thruster_face(coord, face_bit, enabled, mode)
	else:
		var prev_dict: Dictionary = (_runtime_thruster_maps.get(coord, {}) as Dictionary).duplicate()
		if enabled:
			prev_dict[face_bit] = mode
		else:
			prev_dict.erase(face_bit)
		if prev_dict.is_empty():
			_runtime_thruster_maps.erase(coord)
		else:
			_runtime_thruster_maps[coord] = prev_dict

	var cell_node := get_cell_node(coord)
	if cell_node is GridHullCell3D:
		(cell_node as GridHullCell3D).set_thruster_on_face(face_bit, enabled, mode)
	thruster_changed.emit(coord, face_bit, enabled, mode)
	return true


func get_thruster_faces_map() -> Dictionary:
	if blueprint != null:
		return blueprint.get_thruster_faces_map()
	var out: Dictionary = {}
	for k in _runtime_thruster_maps.keys():
		out[k] = (_runtime_thruster_maps[k] as Dictionary).duplicate()
	return out


func apply_thruster_faces_map(thruster_map: Dictionary) -> void:
	_ensure_runtime_blueprint()
	if blueprint != null:
		for entry in blueprint.cells:
			if entry != null:
				var d: Variant = thruster_map.get(entry.coord, {})
				entry.thruster_faces = (d as Dictionary).duplicate() if d is Dictionary else {}
	else:
		_runtime_thruster_maps = {}
		for k in thruster_map.keys():
			if thruster_map[k] is Dictionary:
				_runtime_thruster_maps[k] = (thruster_map[k] as Dictionary).duplicate()

	for coord_key in spawned_cells_by_coord.keys():
		var cell: Variant = spawned_cells_by_coord[coord_key]
		if cell is GridHullCell3D:
			var hull := cell as GridHullCell3D
			var target_dict: Dictionary = thruster_map.get(coord_key, {}) if thruster_map.get(coord_key, {}) is Dictionary else {}
			for bit_val in [1, 2, 4, 8, 16, 32]:
				if not target_dict.has(bit_val) and hull.has_thruster_on_face(bit_val):
					hull.set_thruster_on_face(bit_val, false)
			if not target_dict.is_empty():
				hull.apply_thruster_faces_dict(target_dict)


func get_active_mounted_thrusters() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for coord_key in spawned_cells_by_coord.keys():
		var cell: Variant = spawned_cells_by_coord[coord_key]
		if cell is GridHullCell3D:
			for thr in (cell as GridHullCell3D).get_active_mounted_thrusters():
				out.append(thr)
	return out


func get_geometric_center_of_mass_local() -> Vector3:
	if spawned_cells_by_coord.is_empty():
		return Vector3(0.0, _active_cell_size.y * 0.5, 0.0)
	var sum := Vector3.ZERO
	var count := 0
	for coord_key in spawned_cells_by_coord.keys():
		var cell: Variant = spawned_cells_by_coord[coord_key]
		if cell is Node3D:
			sum += (cell as Node3D).position + Vector3(0.0, _active_cell_size.y * 0.5, 0.0)
			count += 1
	if count == 0:
		return Vector3(0.0, _active_cell_size.y * 0.5, 0.0)
	return sum / float(count)


func _advance_bow_cockpit_if_needed(added_entry: CraftGridCellEntry) -> void:
	if blueprint == null or added_entry == null:
		return
	for entry in blueprint.cells:
		if entry == null or entry == added_entry:
			continue
		if entry.cell_id == &"bow_cockpit" and entry.coord.x == added_entry.coord.x and entry.coord.y == added_entry.coord.y:
			if added_entry.coord.z < entry.coord.z:
				added_entry.cell_scene = entry.cell_scene
				added_entry.cell_id = &"bow_cockpit"
				added_entry.rotation_steps_y = entry.rotation_steps_y
				entry.cell_scene = null
				entry.cell_id = &"corridor_bow"
			break


func bake_children_to_blueprint() -> CraftGridBlueprint:
	var target_bp := blueprint if blueprint != null else CraftGridBlueprint.new()
	if target_bp.grid_rules == null:
		target_bp.grid_rules = grid_rules
	if target_bp.default_cell_scene == null:
		target_bp.default_cell_scene = default_cell_scene

	if cells_parent == null:
		return target_bp

	var cell_size := _get_active_cell_size()
	for child in cells_parent.get_children():
		if child is Node3D:
			var n3d := child as Node3D
			var coord := Vector3i(
				roundi(n3d.position.x / cell_size.x),
				roundi(n3d.position.y / cell_size.y),
				roundi(n3d.position.z / cell_size.z)
			)
			var rot_steps := posmod(roundi(n3d.rotation_degrees.y / 90.0), 4)
			var cid: StringName = (n3d as GridHullCell3D).cell_id if n3d is GridHullCell3D else &"hull_cell"
			var scene_res: PackedScene = null
			if not n3d.scene_file_path.is_empty():
				var loaded := load(n3d.scene_file_path)
				if loaded is PackedScene and loaded != target_bp.default_cell_scene:
					scene_res = loaded as PackedScene
			target_bp.set_or_add_cell(coord, scene_res, rot_steps, cid)

	return target_bp


func rebuild_grid() -> void:
	if craft_body == null or cells_parent == null:
		return

	if quantize_existing_children and not _quantized_once and cells_parent.get_child_count() > 0:
		_quantize_children_into_coords()
		_quantized_once = true

	var active_rules := _get_active_rules()
	var active_default_scene := _get_active_default_scene()
	if active_default_scene == null and (blueprint == null or blueprint.cells.is_empty()):
		return

	var runtime_snapshot: Dictionary = {}
	if not Engine.is_editor_hint() and not spawned_cells_by_coord.is_empty():
		runtime_snapshot = _capture_runtime_state()

	_clear_generated()

	var coords := _get_active_coords()
	if coords.is_empty():
		return

	_active_cell_size = active_rules.cell_size if active_rules != null else Vector3(2.0, 2.5, 2.0)

	var min_c: Vector3i = coords[0]
	var max_c: Vector3i = coords[0]
	for c in coords:
		min_c = min_c.min(c)
		max_c = max_c.max(c)
	_last_min_coord = min_c
	_last_max_coord = max_c

	if Engine.is_editor_hint() or not lock_center_offset_after_first_build or not _has_initial_center_offset:
		current_center_offset = Vector3(
			float(min_c.x + max_c.x) * 0.5 * _active_cell_size.x,
			float(min_c.y) * _active_cell_size.y,
			float(min_c.z + max_c.z) * 0.5 * _active_cell_size.z
		)
		if not Engine.is_editor_hint():
			_has_initial_center_offset = true

	var resolved_sockets_by_coord := _resolve_adaptive_socket_map(coords)
	var coord_set := {}
	for c in coords:
		coord_set[c] = true

	for cell_coord in coords:
		var entry := blueprint.get_entry_at(cell_coord) if blueprint != null else null
		var scene_to_spawn := entry.cell_scene if (entry != null and entry.cell_scene != null) else active_default_scene
		if scene_to_spawn == null:
			continue

		var instance := scene_to_spawn.instantiate()
		if not (instance is Node3D):
			instance.queue_free()
			continue

		var cell_node := instance as Node3D
		var rot_steps := posmod(entry.rotation_steps_y, 4) if entry != null else 0
		cell_node.position = Vector3(
			float(cell_coord.x) * _active_cell_size.x,
			float(cell_coord.y) * _active_cell_size.y,
			float(cell_coord.z) * _active_cell_size.z
		) - current_center_offset
		cell_node.rotation_degrees.y = float(rot_steps * 90)
		cell_node.set_meta(&"grid_coord", cell_coord)
		cells_parent.add_child(cell_node)

		if cell_node is GridHullCell3D:
			var hull_cell := cell_node as GridHullCell3D
			hull_cell.grid_coord = cell_coord
			hull_cell.rotation_steps_y = rot_steps
			var mask := _compute_neighbor_mask(coords, cell_coord, active_rules)
			var pos_z_coord := cell_coord + Vector3i(0, 0, 1)
			var pos_z_mask := _compute_neighbor_mask(coords, pos_z_coord, active_rules) if coords.has(pos_z_coord) else 0
			var convex_mask := _compute_convex_corner_mask(coords, cell_coord)
			var ext_trough_mask := _compute_exterior_trough_mask(coords, cell_coord)
			var local_neighbors := _compute_local_neighbors(coord_set, cell_coord, rot_steps)
			hull_cell.adapt_to_neighbors(mask, pos_z_mask, convex_mask, ext_trough_mask, local_neighbors)
			var w_mask := entry.window_faces_mask if entry != null else int(_runtime_window_masks.get(cell_coord, 0))
			if w_mask != 0:
				hull_cell.apply_window_faces_mask(w_mask)
			var t_dict: Dictionary = entry.thruster_faces if entry != null else (_runtime_thruster_maps.get(cell_coord, {}) as Dictionary)
			if not t_dict.is_empty():
				hull_cell.apply_thruster_faces_dict(t_dict)

		spawned_cells_by_coord[cell_coord] = cell_node

		if not Engine.is_editor_hint():
			_promote_cell_colliders(cell_node, cell_coord)
			_append_cell_zone(cell_node, cell_coord)
			var coord_sockets: Dictionary = resolved_sockets_by_coord.get(cell_coord, {})
			_spawn_socket_occupants(cell_node, coord_sockets)

	current_total_bounds = Vector3(
		float((max_c.x - min_c.x) + 1) * _active_cell_size.x,
		float((max_c.y - min_c.y) + 1) * _active_cell_size.y,
		float((max_c.z - min_c.z) + 1) * _active_cell_size.z
	)

	if not Engine.is_editor_hint():
		_resize_flood_plane()
		_autowire_modular_components()
		if not runtime_snapshot.is_empty():
			_restore_runtime_state(runtime_snapshot)

	grid_rebuilt.emit(coords.size(), current_total_bounds)


func local_to_grid_coord(local_pos: Vector3) -> Vector3i:
	var shifted := local_pos + current_center_offset
	return Vector3i(
		roundi(shifted.x / _active_cell_size.x),
		floori((shifted.y + 0.01) / _active_cell_size.y),
		roundi(shifted.z / _active_cell_size.z)
	)


func world_to_grid_coord(world_pos: Vector3) -> Vector3i:
	if craft_body == null:
		return local_to_grid_coord(world_pos)
	return local_to_grid_coord(craft_body.to_local(world_pos))


func grid_coord_to_local_pos(coord: Vector3i) -> Vector3:
	return Vector3(
		float(coord.x) * _active_cell_size.x,
		(float(coord.y) + 0.5) * _active_cell_size.y,
		float(coord.z) * _active_cell_size.z
	) - current_center_offset


func get_cell_node(coord: Vector3i) -> Node3D:
	var n: Variant = spawned_cells_by_coord.get(coord, null)
	return n as Node3D if n is Node3D and is_instance_valid(n) else null


func _quantize_children_into_coords() -> void:
	var cell_size := _get_active_cell_size()
	var quantized: Array[Vector3i] = []
	for child in cells_parent.get_children():
		if child is GridHullCell3D:
			var n3d := child as Node3D
			var coord := Vector3i(
				roundi(n3d.position.x / cell_size.x),
				roundi(n3d.position.y / cell_size.y),
				roundi(n3d.position.z / cell_size.z)
			)
			if not quantized.has(coord):
				quantized.append(coord)
	if not quantized.is_empty():
		occupied_cells = quantized


func _get_active_rules() -> CraftGridRules:
	if blueprint != null and blueprint.grid_rules != null:
		return blueprint.grid_rules
	return grid_rules


func _get_active_default_scene() -> PackedScene:
	if blueprint != null and blueprint.default_cell_scene != null:
		return blueprint.default_cell_scene
	return default_cell_scene


func _get_active_cell_size() -> Vector3:
	var rules := _get_active_rules()
	return rules.cell_size if rules != null else Vector3(2.0, 2.5, 2.0)


func _get_active_coords() -> Array[Vector3i]:
	if blueprint != null:
		var bp_coords := blueprint.get_occupied_coords()
		if not bp_coords.is_empty():
			return bp_coords
	return occupied_cells


func _compute_neighbor_mask(coords: Array[Vector3i], cell: Vector3i, rules: CraftGridRules) -> int:
	if rules != null:
		return rules.get_neighbor_mask(coords, cell)
	var mask := 0
	if coords.has(cell + Vector3i(1, 0, 0)):
		mask |= CraftGridRules.NeighborBit.POS_X
	if coords.has(cell + Vector3i(-1, 0, 0)):
		mask |= CraftGridRules.NeighborBit.NEG_X
	if coords.has(cell + Vector3i(0, 1, 0)):
		mask |= CraftGridRules.NeighborBit.POS_Y
	if coords.has(cell + Vector3i(0, -1, 0)):
		mask |= CraftGridRules.NeighborBit.NEG_Y
	if coords.has(cell + Vector3i(0, 0, 1)):
		mask |= CraftGridRules.NeighborBit.POS_Z
	if coords.has(cell + Vector3i(0, 0, -1)):
		mask |= CraftGridRules.NeighborBit.NEG_Z
	return mask


func _compute_local_neighbors(coord_set: Dictionary, cell: Vector3i, rot_steps_y: int) -> Dictionary:
	var out := {}
	var steps := posmod(rot_steps_y, 4)
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var local_off := Vector3i(dx, dy, dz)
				var craft_off := _rotate_offset_y(local_off, steps)
				if coord_set.has(cell + craft_off):
					out[local_off] = true
	return out


func _rotate_offset_y(offset: Vector3i, rot_steps_y: int) -> Vector3i:
	var v := offset
	for _i in range(posmod(rot_steps_y, 4)):
		v = Vector3i(v.z, v.y, -v.x)
	return v


func _compute_convex_corner_mask(coords: Array[Vector3i], cell: Vector3i) -> int:
	var mask := 0
	var has_px := coords.has(cell + Vector3i(1, 0, 0))
	var has_nx := coords.has(cell + Vector3i(-1, 0, 0))
	var has_pz := coords.has(cell + Vector3i(0, 0, 1))
	var has_nz := coords.has(cell + Vector3i(0, 0, -1))
	if has_px and has_pz and not coords.has(cell + Vector3i(1, 0, 1)):
		mask |= 1
	if has_px and has_nz and not coords.has(cell + Vector3i(1, 0, -1)):
		mask |= 2
	if has_nx and has_pz and not coords.has(cell + Vector3i(-1, 0, 1)):
		mask |= 4
	if has_nx and has_nz and not coords.has(cell + Vector3i(-1, 0, -1)):
		mask |= 8
	return mask


func _compute_exterior_trough_mask(coords: Array[Vector3i], cell: Vector3i) -> int:
	var mask := 0
	var has_below := coords.has(cell + Vector3i(0, -1, 0))
	if has_below:
		if not coords.has(cell + Vector3i(1, 0, 0)) and coords.has(cell + Vector3i(1, -1, 0)):
			mask |= 1
		if not coords.has(cell + Vector3i(-1, 0, 0)) and coords.has(cell + Vector3i(-1, -1, 0)):
			mask |= 2
		if not coords.has(cell + Vector3i(0, 0, 1)) and coords.has(cell + Vector3i(0, -1, 1)):
			mask |= 4
		if not coords.has(cell + Vector3i(0, 0, -1)) and coords.has(cell + Vector3i(0, -1, -1)):
			mask |= 8
	var has_px := coords.has(cell + Vector3i(1, 0, 0))
	var has_nx := coords.has(cell + Vector3i(-1, 0, 0))
	var has_pz := coords.has(cell + Vector3i(0, 0, 1))
	var has_nz := coords.has(cell + Vector3i(0, 0, -1))
	if not has_px and has_pz and coords.has(cell + Vector3i(1, 0, 1)):
		mask |= 16
	if not has_px and has_nz and coords.has(cell + Vector3i(1, 0, -1)):
		mask |= 32
	if not has_nx and has_pz and coords.has(cell + Vector3i(-1, 0, 1)):
		mask |= 64
	if not has_nx and has_nz and coords.has(cell + Vector3i(-1, 0, -1)):
		mask |= 128
	return mask


func _clear_generated() -> void:
	spawned_cells_by_coord.clear()
	spawned_colliders_by_coord.clear()
	for child in cells_parent.get_children():
		cells_parent.remove_child(child)
		child.queue_free()
	for child in craft_body.get_children():
		if child.has_meta(&"_generated_grid_col"):
			craft_body.remove_child(child)
			child.queue_free()
	if environment_zone != null:
		for child in environment_zone.get_children():
			if child.has_meta(&"_generated_grid_zone"):
				environment_zone.remove_child(child)
				child.queue_free()


func _promote_cell_colliders(cell: Node3D, coord: Vector3i) -> void:
	var entries: Array[Dictionary] = []
	if cell is GridHullCell3D:
		entries = (cell as GridHullCell3D).collect_active_collider_entries()
	else:
		var raw_cols: Array[Node] = []
		_collect_by_class(cell, CollisionShape3D, raw_cols)
		for c in raw_cols:
			entries.append({"collider": c, "face_bit": 0, "face_node": cell})

	var coord_colliders: Array[CollisionShape3D] = []
	for item in entries:
		var col := item["collider"] as CollisionShape3D
		var face_bit: int = item["face_bit"]
		var face_node := item["face_node"] as Node3D
		if col == null:
			continue

		var cloned := CollisionShape3D.new()
		cloned.name = "GridCol_%d_%d_%d_%s" % [coord.x, coord.y, coord.z, col.name]
		cloned.shape = col.shape
		cloned.transform = _compute_transform_relative_to(col, craft_body)
		cloned.set_meta(&"_generated_grid_col", true)
		cloned.set_meta(&"grid_coord", coord)
		cloned.set_meta(&"face_bit", face_bit)
		cloned.set_meta(&"cell_node_path", craft_body.get_path_to(cell))
		if face_node != null:
			cloned.set_meta(&"face_node_path", craft_body.get_path_to(face_node))
		craft_body.add_child(cloned)
		coord_colliders.append(cloned)
		col.disabled = true

	spawned_colliders_by_coord[coord] = coord_colliders


func _compute_transform_relative_to(node: Node3D, ancestor: Node3D) -> Transform3D:
	var xform := Transform3D.IDENTITY
	var curr: Node = node
	while curr != null and curr != ancestor:
		if curr is Node3D:
			xform = (curr as Node3D).transform * xform
		curr = curr.get_parent()
	return xform


func _append_cell_zone(cell: Node3D, coord: Vector3i) -> void:
	if environment_zone == null:
		return
	var zcol := CollisionShape3D.new()
	var box := BoxShape3D.new()
	if cell is GridHullCell3D:
		var hc := cell as GridHullCell3D
		box.size = hc.interior_bounds_size
		zcol.position = cell.position + hc.interior_bounds_offset
	else:
		box.size = Vector3(_active_cell_size.x - 0.18, _active_cell_size.y - 0.18, _active_cell_size.z - 0.18)
		zcol.position = cell.position + Vector3(0.0, _active_cell_size.y * 0.5, 0.0)
	zcol.shape = box
	zcol.set_meta(&"_generated_grid_zone", true)
	zcol.set_meta(&"grid_coord", coord)
	environment_zone.add_child(zcol)


func _resolve_adaptive_socket_map(coords: Array[Vector3i]) -> Dictionary:
	var out: Dictionary = {}
	if blueprint == null:
		return out
	for coord in coords:
		var entry := blueprint.get_entry_at(coord)
		if entry != null and not entry.socket_occupants.is_empty():
			out[coord] = entry.socket_occupants.duplicate()

	if not relocate_wall_sockets_on_expand:
		return out

	for coord in coords:
		var entry := blueprint.get_entry_at(coord)
		if entry == null or posmod(entry.rotation_steps_y, 4) != 0:
			continue
		var src_dict: Dictionary = out.get(coord, {})
		if src_dict.is_empty():
			continue

		if coords.has(coord + Vector3i(-1, 0, 0)):
			var left_occ := _pop_socket_value(src_dict, &"SocketWallLeft")
			if left_occ != null:
				var tx := coord.x - 1
				while coords.has(Vector3i(tx - 1, coord.y, coord.z)):
					tx -= 1
				var target_coord := Vector3i(tx, coord.y, coord.z)
				var dst: Dictionary = out.get(target_coord, {})
				if _get_socket_value(dst, &"SocketWallLeft") == null:
					dst[&"SocketWallLeft"] = left_occ
					out[target_coord] = dst

		if coords.has(coord + Vector3i(1, 0, 0)):
			var right_occ := _pop_socket_value(src_dict, &"SocketWallRight")
			if right_occ != null:
				var tx := coord.x + 1
				while coords.has(Vector3i(tx + 1, coord.y, coord.z)):
					tx += 1
				var target_coord := Vector3i(tx, coord.y, coord.z)
				var dst: Dictionary = out.get(target_coord, {})
				if _get_socket_value(dst, &"SocketWallRight") == null:
					dst[&"SocketWallRight"] = right_occ
					out[target_coord] = dst

		out[coord] = src_dict
	return out


func _get_socket_value(dict: Dictionary, socket_sn: StringName) -> Variant:
	if dict.has(socket_sn):
		return dict[socket_sn]
	var socket_str := String(socket_sn)
	if dict.has(socket_str):
		return dict[socket_str]
	return null


func _pop_socket_value(dict: Dictionary, socket_sn: StringName) -> PackedScene:
	var val: Variant = null
	if dict.has(socket_sn):
		val = dict[socket_sn]
		dict.erase(socket_sn)
	elif dict.has(String(socket_sn)):
		val = dict[String(socket_sn)]
		dict.erase(String(socket_sn))
	return val as PackedScene if val is PackedScene else null


func _spawn_socket_occupants(cell: Node3D, socket_map: Dictionary) -> void:
	var sockets: Array[Node] = []
	_collect_by_class(cell, CraftSocket3D, sockets)
	var cell_coord: Vector3i = cell.get_meta(&"_grid_coord", Vector3i.ZERO)
	var rot_map: Dictionary = _socket_rotations.get(cell_coord, {})
	for node in sockets:
		var socket := node as CraftSocket3D
		if socket.get_child_count() > 0:
			continue
		var occupant_scene: PackedScene = socket.optional_occupant_scene
		var sn := StringName(socket.name)
		if not socket_map.is_empty():
			if socket_map.has(sn):
				occupant_scene = socket_map[sn] as PackedScene
			elif socket_map.has(String(sn)):
				occupant_scene = socket_map[String(sn)] as PackedScene
		if occupant_scene != null:
			var occ := occupant_scene.instantiate()
			socket.add_child(occ)
			if occ is Node3D and rot_map.has(sn):
				(occ as Node3D).rotation_degrees.y = float(int(rot_map[sn])) * 90.0
			if not occupant_scene.resource_path.is_empty():
				occ.set_meta(&"_station_scene_path", occupant_scene.resource_path)
				socket.set_meta(&"_occupant_scene_path", occupant_scene.resource_path)


func get_all_cell_sockets(coord: Vector3i) -> Array[CraftSocket3D]:
	var out: Array[CraftSocket3D] = []
	var cell := get_cell_node(coord)
	if cell == null:
		return out
	var raw: Array[Node] = []
	_collect_by_class(cell, CraftSocket3D, raw)
	for n in raw:
		if n is CraftSocket3D:
			out.append(n as CraftSocket3D)
	return out


func get_socket_node(coord: Vector3i, socket_name: StringName) -> CraftSocket3D:
	for s in get_all_cell_sockets(coord):
		if StringName(s.name) == socket_name:
			return s
	return null


func get_socket_station_path(coord: Vector3i, socket_name: StringName) -> String:
	var s := get_socket_node(coord, socket_name)
	if s == null or s.get_child_count() == 0:
		return ""
	var child := s.get_child(0)
	if child.has_meta(&"_station_scene_path"):
		return str(child.get_meta(&"_station_scene_path", ""))
	if s.has_meta(&"_occupant_scene_path"):
		return str(s.get_meta(&"_occupant_scene_path", ""))
	if s.optional_occupant_scene != null and not s.optional_occupant_scene.resource_path.is_empty():
		return s.optional_occupant_scene.resource_path
	return child.scene_file_path


func can_set_socket_station(coord: Vector3i, socket_name: StringName, station_scene_path: String) -> Dictionary:
	var socket := get_socket_node(coord, socket_name)
	if socket == null:
		return {"valid": false, "reason": "Socket inexistente"}
	if station_scene_path.is_empty():
		if socket.get_child_count() == 0:
			return {"valid": false, "reason": "Socket vazio"}
		var existing_path := get_socket_station_path(coord, socket_name)
		return {"valid": true, "station_scene_path": existing_path, "socket": socket}
	if socket.get_child_count() > 0:
		return {"valid": false, "reason": "Socket já ocupado"}
	if not ResourceLoader.exists(station_scene_path):
		return {"valid": false, "reason": "Cena de estação inválida"}
	return {"valid": true, "station_scene_path": station_scene_path, "socket": socket}


func try_set_socket_station(
	coord: Vector3i,
	socket_name: StringName,
	station_scene_path: String,
	rotation_steps_y: int = 0
) -> bool:
	var check := can_set_socket_station(coord, socket_name, station_scene_path)
	if not bool(check.get("valid", false)):
		return false
	_ensure_runtime_blueprint()
	var socket: CraftSocket3D = check["socket"]
	var entry: CraftGridCellEntry = null
	if blueprint != null:
		for e in blueprint.cells:
			if e != null and e.coord == coord:
				entry = e
				break
	if entry == null:
		return false

	if station_scene_path.is_empty():
		entry.socket_occupants[socket_name] = null
		socket.optional_occupant_scene = null
		socket.remove_meta(&"_occupant_scene_path")
		if _socket_rotations.has(coord):
			(_socket_rotations[coord] as Dictionary).erase(socket_name)
		for child in socket.get_children():
			socket.remove_child(child)
			child.queue_free()
		return true

	var scene := load(station_scene_path) as PackedScene
	if scene == null:
		return false
	entry.socket_occupants[socket_name] = scene
	var steps := posmod(rotation_steps_y, 4)
	if not _socket_rotations.has(coord):
		_socket_rotations[coord] = {}
	(_socket_rotations[coord] as Dictionary)[socket_name] = steps

	var occ := scene.instantiate()
	socket.add_child(occ)
	if occ is Node3D:
		(occ as Node3D).rotation_degrees.y = float(steps) * 90.0
	occ.set_meta(&"_station_scene_path", station_scene_path)
	socket.set_meta(&"_occupant_scene_path", station_scene_path)
	_autowire_modular_components()
	return true


func _resize_flood_plane() -> void:
	if flood_water_plane == null:
		return
	var coords := _get_active_coords()
	_flood_meshes_by_layer = _build_flood_water_layer_meshes(coords)
	_active_flood_layer_y = -999999

	flood_water_plane.position.x = 0.0
	flood_water_plane.position.z = 0.0
	if flood_water_plane.position.y < 0.10:
		flood_water_plane.position.y = 0.10
	flood_water_plane.scale = Vector3.ONE

	for child in flood_water_plane.get_children():
		if child is ProceduralPartAnimator3D:
			var anim := child as ProceduralPartAnimator3D
			if anim.bind_resource_id == &"flood_water":
				anim.min_vector = Vector3(0.0, 0.10, 0.0)
				anim.max_vector = Vector3(0.0, maxf(0.5, current_total_bounds.y - 0.18), 0.0)

	_sync_flood_plane_state(true)


func _sync_flood_plane_state(force_mesh: bool = false) -> void:
	if flood_water_plane == null or not is_instance_valid(flood_water_plane):
		return
	var mi := flood_water_plane as MeshInstance3D
	if mi == null or _flood_meshes_by_layer.is_empty():
		return
	var water_y := flood_water_plane.position.y
	var layer_h := maxf(0.1, _active_cell_size.y)
	var target_layer := clampi(_flood_min_layer_y + floori(maxf(0.0, water_y) / layer_h), _flood_min_layer_y, _flood_max_layer_y)
	if not _flood_meshes_by_layer.has(target_layer):
		var fallback := _flood_min_layer_y
		for k in _flood_meshes_by_layer.keys():
			var ly := int(k)
			if ly <= target_layer and ly >= fallback:
				fallback = ly
		target_layer = fallback
	if (force_mesh or target_layer != _active_flood_layer_y) and _flood_meshes_by_layer.has(target_layer):
		_active_flood_layer_y = target_layer
		mi.mesh = _flood_meshes_by_layer[target_layer] as Mesh
	flood_water_plane.visible = water_y > 0.1405


func _build_flood_water_layer_meshes(coords: Array[Vector3i]) -> Dictionary:
	var out: Dictionary = {}
	if coords.is_empty():
		return out

	var coord_set: Dictionary = {}
	var by_layer: Dictionary = {}
	var min_ly := coords[0].y
	var max_ly := coords[0].y
	for c in coords:
		coord_set[c] = true
		min_ly = mini(min_ly, c.y)
		max_ly = maxi(max_ly, c.y)
		if not by_layer.has(c.y):
			var arr: Array[Vector3i] = []
			by_layer[c.y] = arr
		(by_layer[c.y] as Array[Vector3i]).append(c)

	_flood_min_layer_y = min_ly
	_flood_max_layer_y = max_ly

	var wall_t := 0.14
	var hx := _active_cell_size.x * 0.5
	var hz := _active_cell_size.z * 0.5
	var in_x := maxf(0.1, hx - wall_t)
	var in_z := maxf(0.1, hz - wall_t)

	for ly_key in by_layer.keys():
		var ly := int(ly_key)
		var layer_coords: Array[Vector3i] = by_layer[ly_key]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

		for c in layer_coords:
			var center := grid_coord_to_local_pos(c)
			var cx := center.x
			var cz := center.z
			var has_px := coord_set.has(c + Vector3i(1, 0, 0))
			var has_nx := coord_set.has(c + Vector3i(-1, 0, 0))
			var has_pz := coord_set.has(c + Vector3i(0, 0, 1))
			var has_nz := coord_set.has(c + Vector3i(0, 0, -1))

			# Faixa central em X: mescla continuamente para -Z e +Z se houver vizinhos
			var core_z0 := -hz if has_nz else -in_z
			var core_z1 := hz if has_pz else in_z
			_append_water_quad_cw(st, cx - in_x, cx + in_x, cz + core_z0, cz + core_z1)

			# Aba lateral -X (ponte com célula vizinha à esquerda, respeitando quinas em L vazias)
			if has_nx:
				var nx_z0 := -hz if (has_nz and coord_set.has(c + Vector3i(-1, 0, -1))) else -in_z
				var nx_z1 := hz if (has_pz and coord_set.has(c + Vector3i(-1, 0, 1))) else in_z
				_append_water_quad_cw(st, cx - hx, cx - in_x, cz + nx_z0, cz + nx_z1)

			# Aba lateral +X (ponte com célula vizinha à direita, respeitando quinas em L vazias)
			if has_px:
				var px_z0 := -hz if (has_nz and coord_set.has(c + Vector3i(1, 0, -1))) else -in_z
				var px_z1 := hz if (has_pz and coord_set.has(c + Vector3i(1, 0, 1))) else in_z
				_append_water_quad_cw(st, cx + in_x, cx + hx, cz + px_z0, cz + px_z1)

		out[ly] = st.commit()
	return out


func _append_water_quad_cw(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float) -> void:
	if x1 - x0 <= 0.001 or z1 - z0 <= 0.001:
		return
	var uv_scale := 0.5
	st.set_normal(Vector3.UP)
	st.set_uv(Vector2(x0 * uv_scale, z0 * uv_scale))
	st.add_vertex(Vector3(x0, 0.0, z0))
	st.set_uv(Vector2(x1 * uv_scale, z0 * uv_scale))
	st.add_vertex(Vector3(x1, 0.0, z0))
	st.set_uv(Vector2(x1 * uv_scale, z1 * uv_scale))
	st.add_vertex(Vector3(x1, 0.0, z1))

	st.set_normal(Vector3.UP)
	st.set_uv(Vector2(x0 * uv_scale, z0 * uv_scale))
	st.add_vertex(Vector3(x0, 0.0, z0))
	st.set_uv(Vector2(x1 * uv_scale, z1 * uv_scale))
	st.add_vertex(Vector3(x1, 0.0, z1))
	st.set_uv(Vector2(x0 * uv_scale, z1 * uv_scale))
	st.add_vertex(Vector3(x0, 0.0, z1))


func _autowire_modular_components() -> void:
	if thruster != null and thruster.grid_assembler == null:
		thruster.grid_assembler = self
	var containers_by_id: Dictionary = {}
	for child in craft_body.get_children():
		if child is ResourceContainerNode:
			var rc := child as ResourceContainerNode
			containers_by_id[rc.resource_id] = rc

	if impact_propagator != null:
		if impact_propagator.craft_body == null:
			impact_propagator.craft_body = craft_body
		if impact_propagator.grid_assembler == null:
			impact_propagator.grid_assembler = self
		var valid_modules: Array[HealthComponent] = []
		for existing in impact_propagator.breakable_modules:
			if is_instance_valid(existing) and not existing.is_queued_for_deletion() and existing.is_inside_tree():
				valid_modules.append(existing)
		impact_propagator.breakable_modules = valid_modules

	var all_nodes: Array[Node] = []
	_collect_all_nodes(craft_body, all_nodes)

	for node in all_nodes:
		if node is ResourceModifierNode:
			var mod := node as ResourceModifierNode
			if mod.target_container == null and mod.target_resource_id != &"" and containers_by_id.has(mod.target_resource_id):
				mod.target_container = containers_by_id[mod.target_resource_id]

		elif node is ResourceThresholdListener:
			var listener := node as ResourceThresholdListener
			if listener.target_container == null and listener.target_resource_id != &"" and containers_by_id.has(listener.target_resource_id):
				listener.bind_container(containers_by_id[listener.target_resource_id])

		elif node is ProceduralPartAnimator3D:
			var anim := node as ProceduralPartAnimator3D
			if anim.bind_thruster_speed and thruster != null:
				if not thruster.speed_ratio_changed.is_connected(anim.set_ratio):
					thruster.speed_ratio_changed.connect(anim.set_ratio)
			elif anim.bind_resource_id != &"" and containers_by_id.has(anim.bind_resource_id):
				var rc := containers_by_id[anim.bind_resource_id] as ResourceContainerNode
				if not rc.value_changed.is_connected(anim.on_resource_value_changed):
					rc.value_changed.connect(anim.on_resource_value_changed)
				anim.on_resource_value_changed(rc.current_value, rc.max_value, rc.get_ratio())

		elif node is CraftPilotSeat3D:
			var seat := node as CraftPilotSeat3D
			if seat.thruster == null and thruster != null:
				seat.thruster = thruster

		elif node is HealthComponent:
			var hc := node as HealthComponent
			if hc.get_meta(&"hull_face_inactive", false) == true:
				continue
			var owner_coord := _find_owning_grid_coord(hc)
			if owner_coord != null:
				hc.set_meta(&"grid_coord", owner_coord)
			var face_bit := _find_owning_face_bit(hc)
			if face_bit != 0 and not hc.has_meta(&"face_bit"):
				hc.set_meta(&"face_bit", face_bit)
			if impact_propagator != null and not impact_propagator.breakable_modules.has(hc):
				impact_propagator.breakable_modules.append(hc)
			if thruster != null and thruster.propulsion_jam_module == null and hc.is_in_group(&"propulsion_jam_modules"):
				thruster.propulsion_jam_module = hc


func _find_owning_grid_coord(node: Node) -> Variant:
	var curr: Node = node
	while curr != null and curr != craft_body:
		if curr.has_meta(&"grid_coord"):
			return curr.get_meta(&"grid_coord")
		if curr is GridHullCell3D:
			return (curr as GridHullCell3D).grid_coord
		curr = curr.get_parent()
	return null


func _find_owning_face_bit(node: Node) -> int:
	var curr: Node = node
	while curr != null and curr != craft_body:
		if curr.has_meta(&"face_bit"):
			return int(curr.get_meta(&"face_bit"))
		curr = curr.get_parent()
	return 0


func _collect_all_nodes(root_node: Node, out: Array[Node]) -> void:
	for child in root_node.get_children():
		out.append(child)
		_collect_all_nodes(child, out)


func _collect_by_class(root_node: Node, target_script: Variant, out: Array[Node]) -> void:
	for child in root_node.get_children():
		if is_instance_of(child, target_script):
			out.append(child)
		_collect_by_class(child, target_script, out)


func get_all_coords() -> Array[Vector3i]:
	return _get_active_coords().duplicate()


func _get_runtime_state_keys(cell_node: Node, coord: Vector3i, target: Node) -> Array[String]:
	var rel := str(cell_node.get_path_to(target))
	var keys: Array[String] = ["%s|%s" % [str(coord), rel]]
	var curr: Node = target
	while curr != null and curr != cell_node:
		if curr is CraftSocket3D and (curr.name == &"SocketWallLeft" or curr.name == &"SocketWallRight"):
			keys.append("row:%d,%d|%s" % [coord.y, coord.z, rel])
			break
		curr = curr.get_parent()
	return keys


func _capture_runtime_state() -> Dictionary:
	var health_map: Dictionary = {}
	var toggle_map: Dictionary = {}
	var stock_map: Dictionary = {}
	for coord_key in spawned_cells_by_coord.keys():
		var cell: Variant = spawned_cells_by_coord[coord_key]
		if not is_instance_valid(cell) or not (cell is Node):
			continue
		var cell_node := cell as Node
		var coord := coord_key as Vector3i
		var all_nodes: Array[Node] = []
		_collect_all_nodes(cell_node, all_nodes)
		for n in all_nodes:
			var keys := _get_runtime_state_keys(cell_node, coord, n)
			if n is HealthComponent:
				var hc := n as HealthComponent
				if hc.current_health < hc.max_health - 0.001:
					for k in keys:
						health_map[k] = hc.current_health
			elif n is ToggleStateNode:
				for k in keys:
					toggle_map[k] = (n as ToggleStateNode).is_active
			elif n is ItemDispenser3D:
				var disp := n as ItemDispenser3D
				if disp.finite_stock >= 0:
					for k in keys:
						stock_map[k] = disp.get_remaining_stock()
	return {"health": health_map, "toggles": toggle_map, "stocks": stock_map}


func _restore_runtime_state(snapshot: Dictionary) -> void:
	var health_map: Dictionary = snapshot.get("health", {})
	var toggle_map: Dictionary = snapshot.get("toggles", {})
	var stock_map: Dictionary = snapshot.get("stocks", {})
	for coord_key in spawned_cells_by_coord.keys():
		var cell: Variant = spawned_cells_by_coord[coord_key]
		if not is_instance_valid(cell) or not (cell is Node):
			continue
		var cell_node := cell as Node
		var coord := coord_key as Vector3i
		var all_nodes: Array[Node] = []
		_collect_all_nodes(cell_node, all_nodes)
		for n in all_nodes:
			var keys := _get_runtime_state_keys(cell_node, coord, n)
			var matched_key := ""
			if n is HealthComponent:
				var hc := n as HealthComponent
				if hc.get_meta(&"hull_face_inactive", false) == true:
					continue
				for k in keys:
					if health_map.has(k):
						matched_key = k
						break
				if not matched_key.is_empty():
					var saved_hp := float(health_map[matched_key])
					if saved_hp <= 0.001:
						hc.break_instantly()
					elif saved_hp < hc.current_health:
						hc.take_damage(hc.current_health - saved_hp)
			elif n is ToggleStateNode:
				for k in keys:
					if toggle_map.has(k):
						(n as ToggleStateNode).set_state(bool(toggle_map[k]))
						break
			elif n is ItemDispenser3D:
				for k in keys:
					if stock_map.has(k):
						(n as ItemDispenser3D).restore_remaining_stock(int(stock_map[k]))
						break
