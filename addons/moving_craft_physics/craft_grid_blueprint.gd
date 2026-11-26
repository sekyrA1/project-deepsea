@tool
class_name CraftGridBlueprint
extends Resource
## Blueprint data-driven de um veículo montado em Grid 3D (Vector3i).
## Armazena células, regras geométricas e ocupantes de sockets sem depender de código específico de jogo.

@export var blueprint_name: String = "Submarino Grid 3D"
@export var grid_rules: CraftGridRules
@export var default_cell_scene: PackedScene
@export var cells: Array[CraftGridCellEntry] = []


func get_occupied_coords() -> Array[Vector3i]:
	var coords: Array[Vector3i] = []
	for entry in cells:
		if entry != null and not coords.has(entry.coord):
			coords.append(entry.coord)
	return coords


func get_entry_at(coord: Vector3i) -> CraftGridCellEntry:
	for entry in cells:
		if entry != null and entry.coord == coord:
			return entry
	return null


func set_or_add_cell(
	coord: Vector3i,
	scene: PackedScene = null,
	rot_steps: int = 0,
	id: StringName = &"hull_cell",
	sockets: Dictionary = {}
) -> CraftGridCellEntry:
	var existing := get_entry_at(coord)
	if existing != null:
		existing.cell_scene = scene
		existing.rotation_steps_y = posmod(rot_steps, 4)
		existing.cell_id = id
		if not sockets.is_empty():
			existing.socket_occupants = sockets.duplicate()
		return existing

	var entry := CraftGridCellEntry.new()
	entry.coord = coord
	entry.cell_scene = scene
	entry.rotation_steps_y = posmod(rot_steps, 4)
	entry.cell_id = id
	entry.socket_occupants = sockets.duplicate()
	cells.append(entry)
	return entry


func has_window_face(coord: Vector3i, face_bit: int) -> bool:
	var entry := get_entry_at(coord)
	if entry == null:
		return false
	return (entry.window_faces_mask & face_bit) != 0


func set_window_face(coord: Vector3i, face_bit: int, enabled: bool) -> bool:
	var entry := get_entry_at(coord)
	if entry == null or face_bit <= 0:
		return false
	var next_mask := (entry.window_faces_mask | face_bit) if enabled else (entry.window_faces_mask & ~face_bit)
	if next_mask == entry.window_faces_mask:
		return false
	entry.window_faces_mask = next_mask
	return true


func get_window_faces_map() -> Dictionary:
	var result: Dictionary = {}
	for entry in cells:
		if entry != null and entry.window_faces_mask != 0:
			result[entry.coord] = entry.window_faces_mask
	return result


func has_thruster_face(coord: Vector3i, face_bit: int) -> bool:
	var entry := get_entry_at(coord)
	if entry == null:
		return false
	return entry.thruster_faces.has(face_bit)


func get_thruster_orientation(coord: Vector3i, face_bit: int) -> int:
	var entry := get_entry_at(coord)
	if entry == null or not entry.thruster_faces.has(face_bit):
		return 0
	return int(entry.thruster_faces[face_bit])


func set_thruster_face(coord: Vector3i, face_bit: int, enabled: bool, orientation_mode: int = 0) -> bool:
	var entry := get_entry_at(coord)
	if entry == null or face_bit <= 0:
		return false
	if enabled:
		var mode := posmod(orientation_mode, 2)
		if entry.thruster_faces.has(face_bit) and int(entry.thruster_faces[face_bit]) == mode:
			return false
		entry.thruster_faces[face_bit] = mode
		return true
	if not entry.thruster_faces.has(face_bit):
		return false
	entry.thruster_faces.erase(face_bit)
	return true


func get_thruster_faces_map() -> Dictionary:
	var result: Dictionary = {}
	for entry in cells:
		if entry != null and not entry.thruster_faces.is_empty():
			result[entry.coord] = entry.thruster_faces.duplicate()
	return result


func remove_cell_at(coord: Vector3i) -> bool:
	for i in range(cells.size()):
		if cells[i] != null and cells[i].coord == coord:
			cells.remove_at(i)
			return true
	return false


func validate_blueprint() -> Dictionary:
	var errors: Array[String] = []
	if cells.is_empty():
		errors.append("Blueprint não possui células.")
		return {"valid": false, "errors": errors}

	var seen: Dictionary = {}
	var coords: Array[Vector3i] = []
	for entry in cells:
		if entry == null:
			errors.append("Entrada nula encontrada em cells.")
			continue
		if seen.has(entry.coord):
			errors.append("Coordenada duplicada no blueprint: %s." % str(entry.coord))
		else:
			seen[entry.coord] = true
			coords.append(entry.coord)

	if coords.is_empty():
		errors.append("Nenhuma coordenada válida no blueprint.")
		return {"valid": false, "errors": errors}

	# Verifica conectividade (todos os blocos alcançáveis por vizinhança 6-direções)
	var visited: Dictionary = {}
	var queue: Array[Vector3i] = [coords[0]]
	visited[coords[0]] = true
	const DIRS := [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1),
	]
	while not queue.is_empty():
		var curr: Vector3i = queue.pop_front()
		for d in DIRS:
			var nxt: Vector3i = curr + d
			if seen.has(nxt) and not visited.has(nxt):
				visited[nxt] = true
				queue.append(nxt)

	if visited.size() < coords.size():
		errors.append("Existem células desconectadas do casco principal (%d/%d conectadas)." % [visited.size(), coords.size()])

	if grid_rules != null:
		var min_c: Vector3i = coords[0]
		var max_c: Vector3i = coords[0]
		for c in coords:
			min_c = min_c.min(c)
			max_c = max_c.max(c)
			if absf(c.x) > grid_rules.max_lateral_half_span:
				errors.append("Célula %s excede o limite lateral (%d)." % [str(c), grid_rules.max_lateral_half_span])

		var span_x: int = (max_c.x - min_c.x) + 1
		var span_y: int = (max_c.y - min_c.y) + 1
		var span_z: int = (max_c.z - min_c.z) + 1

		if span_y > grid_rules.max_height_y:
			errors.append("Altura do blueprint (%d) excede max_height_y (%d)." % [span_y, grid_rules.max_height_y])

		if span_x > 1:
			if span_z < grid_rules.min_length_z_before_widening:
				errors.append("Comprimento Z (%d) menor que min_length_z_before_widening (%d) para casco alargado." % [span_z, grid_rules.min_length_z_before_widening])
			var ratio := float(span_x) / float(span_z)
			if ratio > grid_rules.max_width_to_length_ratio:
				errors.append("Proporção largura/comprimento (%.2f) excede o limite (%.2f)." % [ratio, grid_rules.max_width_to_length_ratio])

	return {"valid": errors.is_empty(), "errors": errors}
