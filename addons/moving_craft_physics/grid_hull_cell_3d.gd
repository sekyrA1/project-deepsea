@tool
class_name GridHullCell3D
extends Node3D

const MountedThrusterScript := preload("res://addons/moving_craft_physics/craft_mounted_thruster_3d.gd")
## Célula 3D auto-adaptável (estilo Raft / Subnautica) para veículos em Grid 3D.
## Liga/desliga automaticamente paredes, piso, teto e suas colisões conforme os vizinhos adjacentes!

@export var cell_id: StringName = &"hull_cell"
@export var interior_bounds_size: Vector3 = Vector3(1.9, 2.35, 1.9)
@export var interior_bounds_offset: Vector3 = Vector3(0.0, 1.22, 0.0)
@export var hull_colliders_body: StaticBody3D

@export_group("Faces da Célula (Paredes / Pisos / Tetos)")
@export var face_pos_x: Node3D
@export var face_neg_x: Node3D
@export var face_pos_y: Node3D
@export var face_neg_y: Node3D
@export var face_pos_z: Node3D
@export var face_neg_z: Node3D

@export_group("Portas / Escadas Opcionais Entre Vizinhos")
@export var bulkhead_pos_z: Node3D
@export var ladder_pos_y: Node3D
@export var upper_deck_walkway_neg_y: Node3D
@export var curved_trim: HullCurvedTrim3D
@export var airlock_wall_group: Node3D
@export var airlock_face_bit: CraftGridRules.NeighborBit = CraftGridRules.NeighborBit.POS_X

var grid_coord: Vector3i = Vector3i.ZERO
var rotation_steps_y: int = 0
var _last_neighbor_mask: int = 0
var _thrusters_by_local_bit: Dictionary = {} # int local_bit -> CraftMountedThruster3D


func adapt_to_neighbors(
	neighbor_mask: int,
	pos_z_neighbor_mask: int = 0,
	convex_corner_mask: int = 0,
	exterior_trough_mask: int = 0,
	local_neighbors: Dictionary = {}
) -> void:
	if airlock_wall_group == null:
		airlock_wall_group = get_node_or_null("AirlockWallGroup") as Node3D
	_last_neighbor_mask = neighbor_mask
	var local_mask := CraftGridRules.rotate_mask_y(neighbor_mask, -rotation_steps_y)
	var local_pos_z_mask := CraftGridRules.rotate_mask_y(pos_z_neighbor_mask, -rotation_steps_y)
	var local_convex_mask := _rotate_convex_mask_y(convex_corner_mask, -rotation_steps_y)
	var local_ext_trough_mask := _rotate_exterior_trough_mask_y(exterior_trough_mask, -rotation_steps_y)

	var airlock_active := airlock_wall_group != null and (local_mask & airlock_face_bit) == 0
	if airlock_wall_group != null:
		airlock_wall_group.visible = airlock_active

	var face_defs := [
		[face_pos_x, CraftGridRules.NeighborBit.POS_X],
		[face_neg_x, CraftGridRules.NeighborBit.NEG_X],
		[face_pos_y, CraftGridRules.NeighborBit.POS_Y],
		[face_neg_y, CraftGridRules.NeighborBit.NEG_Y],
		[face_pos_z, CraftGridRules.NeighborBit.POS_Z],
		[face_neg_z, CraftGridRules.NeighborBit.NEG_Z],
	]
	var has_px: bool = (local_mask & CraftGridRules.NeighborBit.POS_X) == 0
	var has_nx: bool = (local_mask & CraftGridRules.NeighborBit.NEG_X) == 0
	var has_py: bool = (local_mask & CraftGridRules.NeighborBit.POS_Y) == 0
	var has_ny: bool = (local_mask & CraftGridRules.NeighborBit.NEG_Y) == 0
	var has_pz: bool = (local_mask & CraftGridRules.NeighborBit.POS_Z) == 0
	var has_nz: bool = (local_mask & CraftGridRules.NeighborBit.NEG_Z) == 0
	var hide_px: bool = airlock_active and airlock_face_bit == CraftGridRules.NeighborBit.POS_X
	var allow_px: bool = has_px
	if airlock_active:
		_adapt_airlock_wall_frame(has_ny, has_py, has_nz, has_pz)

	for pair in face_defs:
		var face: Node3D = pair[0]
		var local_bit: int = pair[1]
		var active := (local_mask & local_bit) == 0
		if airlock_active and local_bit == airlock_face_bit:
			active = false
		_set_face_active(face, active)
		if face != null:
			var craft_bit := CraftGridRules.rotate_face_bit_y(local_bit, rotation_steps_y)
			face.set_meta(&"face_bit", craft_bit)
			if face is CraftHullBlock3D:
				var trim_mask := _compute_panel_trim_mask(local_bit, allow_px, has_nx, has_py, has_ny, has_pz, has_nz) if active else 0
				var corner_cuts := _compute_panel_corner_cut_mask(local_bit, local_neighbors) if active else 0
				(face as CraftHullBlock3D).set_edge_trim_mask(trim_mask, 0.14, corner_cuts)
			for child in face.get_children():
				if child is HealthComponent:
					child.set_meta(&"face_bit", craft_bit)

	if bulkhead_pos_z != null:
		bulkhead_pos_z.visible = false
	if ladder_pos_y != null:
		var show_ladder := (local_mask & CraftGridRules.NeighborBit.POS_Y) != 0
		ladder_pos_y.visible = show_ladder
		if not Engine.is_editor_hint():
			for child in ladder_pos_y.get_children():
				if child is CraftLadderArea3D:
					(child as CraftLadderArea3D).set_ladder_active(show_ladder)
	if upper_deck_walkway_neg_y != null:
		upper_deck_walkway_neg_y.visible = (local_mask & CraftGridRules.NeighborBit.NEG_Y) != 0
	if curved_trim != null:
		curved_trim.update_for_neighbors(local_mask, local_pos_z_mask, local_convex_mask, Vector3(2.0, 2.5, 2.0), 0.14, hide_px, local_ext_trough_mask, local_neighbors)


func _compute_panel_trim_mask(
	local_bit: int,
	allow_px: bool,
	has_nx: bool,
	has_py: bool,
	has_ny: bool,
	has_pz: bool,
	has_nz: bool
) -> int:
	var m := 0
	match local_bit:
		CraftGridRules.NeighborBit.POS_X, CraftGridRules.NeighborBit.NEG_X:
			if has_nz: m |= 1
			if has_pz: m |= 2
			if has_ny: m |= 4
			if has_py: m |= 8
		CraftGridRules.NeighborBit.POS_Z, CraftGridRules.NeighborBit.NEG_Z:
			if has_nx: m |= 1
			if allow_px: m |= 2
			if has_ny: m |= 4
			if has_py: m |= 8
		CraftGridRules.NeighborBit.POS_Y, CraftGridRules.NeighborBit.NEG_Y:
			if has_nx: m |= 1
			if allow_px: m |= 2
			if has_nz: m |= 4
			if has_pz: m |= 8
	return m


func _compute_panel_corner_cut_mask(local_bit: int, nb: Dictionary) -> int:
	if nb.is_empty():
		return 0
	var corners := [
		[1, -1, 1],
		[2, 1, 1],
		[4, -1, -1],
		[8, 1, -1],
	]
	if local_bit == CraftGridRules.NeighborBit.POS_Y or local_bit == CraftGridRules.NeighborBit.NEG_Y:
		var ydir := 1 if local_bit == CraftGridRules.NeighborBit.POS_Y else -1
		var d_y := Vector3i(0, ydir, 0)
		var cuts_y := 0
		for c in corners:
			var bit: int = c[0]
			var sx: int = c[1]
			var sz: int = c[2]
			var px := Vector3i(sx, 0, 0)
			var pz := Vector3i(0, 0, sz)
			if nb.has(px) and nb.has(pz) and not nb.has(px + pz) and not nb.has(px + d_y) and not nb.has(pz + d_y) and not nb.has(px + pz + d_y):
				cuts_y |= bit
		return cuts_y
	var d := Vector3i.ZERO
	var u_axis := Vector3i.ZERO
	match local_bit:
		CraftGridRules.NeighborBit.POS_X:
			d = Vector3i(1, 0, 0)
			u_axis = Vector3i(0, 0, 1)
		CraftGridRules.NeighborBit.NEG_X:
			d = Vector3i(-1, 0, 0)
			u_axis = Vector3i(0, 0, 1)
		CraftGridRules.NeighborBit.POS_Z:
			d = Vector3i(0, 0, 1)
			u_axis = Vector3i(1, 0, 0)
		CraftGridRules.NeighborBit.NEG_Z:
			d = Vector3i(0, 0, -1)
			u_axis = Vector3i(1, 0, 0)
		_:
			return 0
	var cuts := 0
	for c in corners:
		var bit: int = c[0]
		var su: int = c[1]
		var ydir: int = c[2]
		var p := u_axis * su
		if nb.has(p) and not nb.has(p + d) and nb.has(Vector3i(0, ydir, 0)) and not nb.has(d + Vector3i(0, ydir, 0)) and not nb.has(p + Vector3i(0, ydir, 0)):
			cuts |= bit
	return cuts


func collect_active_colliders() -> Array[CollisionShape3D]:
	var result: Array[CollisionShape3D] = []
	for entry in collect_active_collider_entries():
		result.append(entry["collider"] as CollisionShape3D)
	return result


func collect_active_collider_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var face_pairs := [
		[face_pos_x, CraftGridRules.NeighborBit.POS_X],
		[face_neg_x, CraftGridRules.NeighborBit.NEG_X],
		[face_pos_y, CraftGridRules.NeighborBit.POS_Y],
		[face_neg_y, CraftGridRules.NeighborBit.NEG_Y],
		[face_pos_z, CraftGridRules.NeighborBit.POS_Z],
		[face_neg_z, CraftGridRules.NeighborBit.NEG_Z],
	]
	for pair in face_pairs:
		var face: Node3D = pair[0]
		var local_bit: int = pair[1]
		if face != null and face.visible:
			var cols: Array[CollisionShape3D] = []
			_gather_colliders_recursive(face, cols)
			var craft_bit := CraftGridRules.rotate_face_bit_y(local_bit, rotation_steps_y)
			for col in cols:
				entries.append({
					"collider": col,
					"face_bit": craft_bit,
					"face_node": face,
				})

	if upper_deck_walkway_neg_y != null and upper_deck_walkway_neg_y.visible:
		var walkway_cols: Array[CollisionShape3D] = []
		_gather_colliders_recursive(upper_deck_walkway_neg_y, walkway_cols)
		for col in walkway_cols:
			entries.append({
				"collider": col,
				"face_bit": 0,
				"face_node": upper_deck_walkway_neg_y,
			})

	if airlock_wall_group != null and airlock_wall_group.visible:
		var airlock_cols: Array[CollisionShape3D] = []
		_gather_colliders_recursive(airlock_wall_group, airlock_cols)
		for col in airlock_cols:
			entries.append({
				"collider": col,
				"face_bit": 0,
				"face_node": airlock_wall_group,
			})

	if hull_colliders_body != null:
		var fixed_cols: Array[CollisionShape3D] = []
		_gather_colliders_recursive(hull_colliders_body, fixed_cols)
		for col in fixed_cols:
			entries.append({
				"collider": col,
				"face_bit": 0,
				"face_node": self,
			})

	return entries


func _set_face_active(face_node: Node3D, active: bool) -> void:
	if face_node == null:
		return
	if face_node.has_method("set_face_active"):
		face_node.call("set_face_active", active)
	else:
		face_node.visible = active


func _gather_colliders_recursive(node: Node, out: Array[CollisionShape3D]) -> void:
	for child in node.get_children():
		if child is CollisionShape3D:
			out.append(child as CollisionShape3D)
		elif not (child is PhysicsBody3D) and not (child is Area3D):
			_gather_colliders_recursive(child, out)


func _rotate_exterior_trough_mask_y(mask: int, steps: int) -> int:
	if mask == 0:
		return 0
	var low_cardinal := _rotate_cardinal_xz_y(mask & 15, steps)
	var high_quads := _rotate_convex_mask_y((mask >> 4) & 15, steps) << 4
	return low_cardinal | high_quads


func _rotate_cardinal_xz_y(mask: int, steps: int) -> int:
	var s := posmod(steps, 4)
	var out := mask
	for _i in range(s):
		var next := 0
		if (out & 1) != 0:
			next |= 8 # +X -> -Z
		if (out & 8) != 0:
			next |= 2 # -Z -> -X
		if (out & 2) != 0:
			next |= 4 # -X -> +Z
		if (out & 4) != 0:
			next |= 1 # +Z -> +X
		out = next
	return out


func _rotate_convex_mask_y(mask: int, steps: int) -> int:
	var s := posmod(steps, 4)
	var out := mask
	for _i in range(s):
		var next := 0
		if (out & 1) != 0:
			next |= 2
		if (out & 2) != 0:
			next |= 8
		if (out & 8) != 0:
			next |= 4
		if (out & 4) != 0:
			next |= 1
		out = next
	return out


func _get_local_face_node(local_bit: int) -> Node3D:
	match local_bit:
		CraftGridRules.NeighborBit.POS_X:
			return face_pos_x
		CraftGridRules.NeighborBit.NEG_X:
			return face_neg_x
		CraftGridRules.NeighborBit.POS_Y:
			return face_pos_y
		CraftGridRules.NeighborBit.NEG_Y:
			return face_neg_y
		CraftGridRules.NeighborBit.POS_Z:
			return face_pos_z
		CraftGridRules.NeighborBit.NEG_Z:
			return face_neg_z
	return null


func can_support_window_on_face(craft_face_bit: int) -> Dictionary:
	if craft_face_bit <= 0:
		return {"valid": false, "reason": "Face do casco inválida."}
	var local_bit := CraftGridRules.rotate_face_bit_y(craft_face_bit, -rotation_steps_y)
	if local_bit == CraftGridRules.NeighborBit.NEG_Y:
		return {"valid": false, "reason": "Não é possível instalar janela no piso."}
	if cell_id == &"bow_cockpit" and local_bit == CraftGridRules.NeighborBit.NEG_Z:
		return {"valid": false, "reason": "O vidro frontal da cabine já é fixo."}
	var local_mask := CraftGridRules.rotate_mask_y(_last_neighbor_mask, -rotation_steps_y)
	if (local_mask & local_bit) != 0:
		return {"valid": false, "reason": "Só é possível instalar janelas em faces externas."}
	if airlock_wall_group != null and airlock_wall_group.visible and local_bit == airlock_face_bit:
		return {"valid": false, "reason": "Não é possível instalar janela na escotilha."}
	var face_node := _get_local_face_node(local_bit)
	if face_node == null or not face_node.visible:
		return {"valid": false, "reason": "Esta face não possui parede disponível."}
	if not (face_node is CraftHullBlock3D):
		return {"valid": false, "reason": "Este painel não aceita janela modular."}
	if has_thruster_on_face(craft_face_bit):
		return {"valid": false, "reason": "Já existe um propulsor montado nesta face."}
	var block := face_node as CraftHullBlock3D
	return {
		"valid": true,
		"reason": "",
		"face_node": block,
		"panel_size": block.panel_size,
		"inward_normal": block.inward_normal,
	}


func apply_window_faces_mask(craft_window_mask: int) -> void:
	var local_window_mask := CraftGridRules.rotate_mask_y(craft_window_mask, -rotation_steps_y)
	var face_bits := [
		CraftGridRules.NeighborBit.POS_X,
		CraftGridRules.NeighborBit.NEG_X,
		CraftGridRules.NeighborBit.POS_Y,
		CraftGridRules.NeighborBit.POS_Z,
		CraftGridRules.NeighborBit.NEG_Z,
	]
	for raw_bit in face_bits:
		var local_bit: int = int(raw_bit)
		var craft_bit: int = CraftGridRules.rotate_face_bit_y(local_bit, rotation_steps_y)
		var wants_window: bool = (local_window_mask & local_bit) != 0
		var face_node := _get_local_face_node(local_bit)
		if face_node is CraftHullBlock3D:
			var allow: bool = wants_window and bool(can_support_window_on_face(craft_bit).get("valid", false))
			(face_node as CraftHullBlock3D).set_window_enabled(allow)


func set_window_on_face(craft_face_bit: int, enabled: bool) -> bool:
	var local_bit := CraftGridRules.rotate_face_bit_y(craft_face_bit, -rotation_steps_y)
	var face_node := _get_local_face_node(local_bit)
	if not (face_node is CraftHullBlock3D):
		return false
	if enabled and not bool(can_support_window_on_face(craft_face_bit).get("valid", false)):
		return false
	(face_node as CraftHullBlock3D).set_window_enabled(enabled)
	return true


func has_window_on_face(craft_face_bit: int) -> bool:
	var local_bit := CraftGridRules.rotate_face_bit_y(craft_face_bit, -rotation_steps_y)
	var face_node := _get_local_face_node(local_bit)
	if face_node is CraftHullBlock3D:
		return (face_node as CraftHullBlock3D).is_window and face_node.visible
	return false


func can_support_thruster_on_face(craft_face_bit: int) -> Dictionary:
	if craft_face_bit <= 0:
		return {"valid": false, "reason": "Face do casco inválida."}
	var local_bit := CraftGridRules.rotate_face_bit_y(craft_face_bit, -rotation_steps_y)
	if cell_id == &"bow_cockpit" and local_bit == CraftGridRules.NeighborBit.NEG_Z:
		return {"valid": false, "reason": "Não é possível montar propulsor no para-brisa frontal."}
	var local_mask := CraftGridRules.rotate_mask_y(_last_neighbor_mask, -rotation_steps_y)
	if (local_mask & local_bit) != 0:
		return {"valid": false, "reason": "Só é possível montar propulsores em faces externas."}
	if airlock_wall_group != null and airlock_wall_group.visible and local_bit == airlock_face_bit:
		return {"valid": false, "reason": "Não é possível montar propulsor na escotilha."}
	var face_node := _get_local_face_node(local_bit)
	if face_node == null or not face_node.visible:
		return {"valid": false, "reason": "Esta face não possui parede externa disponível."}
	if has_window_on_face(craft_face_bit):
		return {"valid": false, "reason": "Remova a janela antes de montar um propulsor."}
	var panel_sz := (face_node as CraftHullBlock3D).panel_size if face_node is CraftHullBlock3D else Vector3(2.0, 2.5, 0.14)
	var inward: Vector3 = (face_node as CraftHullBlock3D).inward_normal if face_node is CraftHullBlock3D else -MountedThrusterScript.outward_normal_from_face_bit(local_bit)
	return {
		"valid": true,
		"reason": "",
		"face_node": face_node,
		"panel_size": panel_sz,
		"inward_normal": inward,
	}


func has_thruster_on_face(craft_face_bit: int) -> bool:
	var local_bit := CraftGridRules.rotate_face_bit_y(craft_face_bit, -rotation_steps_y)
	return _thrusters_by_local_bit.has(local_bit) and is_instance_valid(_thrusters_by_local_bit[local_bit])


func get_thruster_orientation_on_face(craft_face_bit: int) -> int:
	var local_bit := CraftGridRules.rotate_face_bit_y(craft_face_bit, -rotation_steps_y)
	var inst: Variant = _thrusters_by_local_bit.get(local_bit, null)
	if inst is Node3D and is_instance_valid(inst) and "orientation_mode" in inst:
		return int(inst.get("orientation_mode"))
	return 0


func set_thruster_on_face(craft_face_bit: int, enabled: bool, orientation_mode: int = 0) -> bool:
	var local_bit := CraftGridRules.rotate_face_bit_y(craft_face_bit, -rotation_steps_y)
	if not enabled:
		var existing: Variant = _thrusters_by_local_bit.get(local_bit, null)
		_thrusters_by_local_bit.erase(local_bit)
		if existing is Node and is_instance_valid(existing):
			(existing as Node).queue_free()
		return true

	if not bool(can_support_thruster_on_face(craft_face_bit).get("valid", false)):
		return false

	var thr: Node3D = _thrusters_by_local_bit.get(local_bit, null) as Node3D
	if thr == null or not is_instance_valid(thr):
		thr = MountedThrusterScript.new()
		thr.name = "MountedThruster_%d" % craft_face_bit
		add_child(thr)
		_thrusters_by_local_bit[local_bit] = thr
	thr.call("configure_mount", grid_coord, craft_face_bit, orientation_mode, rotation_steps_y)
	return true


func apply_thruster_faces_dict(craft_thrusters: Dictionary) -> void:
	for k in craft_thrusters.keys():
		var craft_bit := int(k)
		var mode := int(craft_thrusters[k])
		set_thruster_on_face(craft_bit, true, mode)


func get_active_mounted_thrusters() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for local_bit in _thrusters_by_local_bit.keys():
		var thr: Variant = _thrusters_by_local_bit[local_bit]
		if thr is Node3D and is_instance_valid(thr):
			var face_node := _get_local_face_node(int(local_bit))
			if face_node != null and face_node.visible:
				out.append(thr as Node3D)
	return out


func _adapt_airlock_wall_frame(has_ny: bool, has_py: bool, has_nz: bool, has_pz: bool) -> void:
	if airlock_wall_group == null:
		return
	var z0 := -0.86 if has_nz else -1.0
	var z1 := 0.86 if has_pz else 1.0
	var y0 := 0.14 if has_ny else 0.0
	var y1 := 2.36 if has_py else 2.5

	var frame_mi := airlock_wall_group.get_node_or_null("AirlockFrameMesh") as MeshInstance3D
	if frame_mi != null:
		frame_mi.mesh = _build_airlock_frame_mesh(0.86, 1.0, y0, y1, z0, z1, has_ny)

	var col_header := airlock_wall_group.get_node_or_null("ColHeader") as CollisionShape3D
	if col_header != null:
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.14, maxf(0.05, y1 - 2.14), 1.28)
		col_header.shape = bs
		col_header.position = Vector3(0.93, (2.14 + y1) * 0.5, 0.0)

	var col_pf := airlock_wall_group.get_node_or_null("ColPillarFront") as CollisionShape3D
	if col_pf != null:
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.14, maxf(0.05, y1 - y0), maxf(0.05, -0.64 - z0))
		col_pf.shape = bs
		col_pf.position = Vector3(0.93, (y0 + y1) * 0.5, (z0 - 0.64) * 0.5)

	var col_pr := airlock_wall_group.get_node_or_null("ColPillarRear") as CollisionShape3D
	if col_pr != null:
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.14, maxf(0.05, y1 - y0), maxf(0.05, z1 - 0.64))
		col_pr.shape = bs
		col_pr.position = Vector3(0.93, (y0 + y1) * 0.5, (0.64 + z1) * 0.5)


func _build_airlock_frame_mesh(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, skip_bot_sill: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dz0 := -0.64
	var dz1 := 0.64
	var dy0 := 0.14
	var dy1 := 2.14
	var r := 0.025
	var segs := 4
	var rz0 := dz0 - r
	var rz1 := dz1 + r
	var ry0 := maxf(y0, dy0 - r)
	var ry1 := dy1 + r

	var bands := [
		[z0, rz0, ry1, y1, true],
		[rz0, rz1, ry1, y1, true],
		[rz1, z1, ry1, y1, true],
		[z0, rz0, ry0, ry1, true],
		[rz1, z1, ry0, ry1, true],
	]
	if ry0 > y0 + 0.002:
		bands.append([z0, rz0, y0, ry0, true])
		bands.append([rz0, rz1, y0, ry0, false])
		bands.append([rz1, z1, y0, ry0, true])

	for b in bands:
		var bz0: float = b[0]
		var bz1: float = b[1]
		var by0: float = b[2]
		var by1: float = b[3]
		var inc_bot: bool = b[4]
		if bz1 - bz0 < 0.001 or by1 - by0 < 0.001:
			continue
		if not skip_bot_sill or inc_bot:
			_add_airlock_quad_cw(st, Vector3(x1, by0, bz0), Vector3.RIGHT, Vector3(x1, by0, bz1), Vector3.RIGHT, Vector3(x1, by1, bz1), Vector3.RIGHT, Vector3(x1, by1, bz0), Vector3.RIGHT)
		_add_airlock_quad_cw(st, Vector3(x0, by0, bz0), Vector3.LEFT, Vector3(x0, by1, bz0), Vector3.LEFT, Vector3(x0, by1, bz1), Vector3.LEFT, Vector3(x0, by0, bz1), Vector3.LEFT)

	_add_airlock_quad_cw(st, Vector3(x0, y1, z0), Vector3.UP, Vector3(x1, y1, z0), Vector3.UP, Vector3(x1, y1, z1), Vector3.UP, Vector3(x0, y1, z1), Vector3.UP)
	_add_airlock_quad_cw(st, Vector3(x0, y0, z0), Vector3.FORWARD, Vector3(x0, y1, z0), Vector3.FORWARD, Vector3(x1, y1, z0), Vector3.FORWARD, Vector3(x1, y0, z0), Vector3.FORWARD)
	_add_airlock_quad_cw(st, Vector3(x0, y0, z1), Vector3.BACK, Vector3(x1, y0, z1), Vector3.BACK, Vector3(x1, y1, z1), Vector3.BACK, Vector3(x0, y1, z1), Vector3.BACK)
	if not skip_bot_sill:
		_add_airlock_quad_cw(st, Vector3(x0, y0, z0), Vector3.DOWN, Vector3(x0, y0, z1), Vector3.DOWN, Vector3(x1, y0, z1), Vector3.DOWN, Vector3(x1, y0, z0), Vector3.DOWN)
	else:
		_add_airlock_quad_cw(st, Vector3(x0, dy0, dz0), Vector3.UP, Vector3(x1, dy0, dz0), Vector3.UP, Vector3(x1, dy0, dz1), Vector3.UP, Vector3(x0, dy0, dz1), Vector3.UP)

	var ix0 := x0 + r
	var ix1 := x1 - r
	var jamb_sides := [
		[Vector3(0, dy0, dz0), Vector3(0, dy1, dz0), Vector3(0, ry0, rz0), Vector3(0, ry1, rz0), Vector3.BACK],
		[Vector3(0, dy1, dz1), Vector3(0, dy0, dz1), Vector3(0, ry1, rz1), Vector3(0, ry0, rz1), Vector3.FORWARD],
		[Vector3(0, dy1, dz0), Vector3(0, dy1, dz1), Vector3(0, ry1, rz0), Vector3(0, ry1, rz1), Vector3.DOWN],
	]
	if not skip_bot_sill:
		jamb_sides.append([Vector3(0, dy0, dz1), Vector3(0, dy0, dz0), Vector3(0, ry0, rz1), Vector3(0, ry0, rz0), Vector3.UP])

	for js in jamb_sides:
		var a_in: Vector3 = js[0]
		var b_in: Vector3 = js[1]
		var a_out: Vector3 = js[2]
		var b_out: Vector3 = js[3]
		var nj: Vector3 = js[4]
		_add_airlock_quad_cw(st, a_in + Vector3(ix0, 0, 0), nj, a_in + Vector3(ix1, 0, 0), nj, b_in + Vector3(ix1, 0, 0), nj, b_in + Vector3(ix0, 0, 0), nj)
		for sx in [1.0, -1.0]:
			var side_x: float = sx
			var bx: float = x1 - r if side_x > 0.0 else x0 + r
			var xdir: Vector3 = Vector3.RIGHT * side_x
			for i in range(segs):
				var t0 := (float(i) / float(segs)) * PI * 0.5
				var t1 := (float(i + 1) / float(segs)) * PI * 0.5
				var n0 := (nj * cos(t0) + xdir * sin(t0)).normalized()
				var n1 := (nj * cos(t1) + xdir * sin(t1)).normalized()
				var fa0 := (1.0 - cos(t0))
				var fa1 := (1.0 - cos(t1))
				var q00 := a_in.lerp(a_out, fa0) + Vector3(bx + side_x * r * sin(t0), 0, 0)
				var q10 := b_in.lerp(b_out, fa0) + Vector3(bx + side_x * r * sin(t0), 0, 0)
				var q11 := b_in.lerp(b_out, fa1) + Vector3(bx + side_x * r * sin(t1), 0, 0)
				var q01 := a_in.lerp(a_out, fa1) + Vector3(bx + side_x * r * sin(t1), 0, 0)
				_add_airlock_quad_cw(st, q00, n0, q10, n0, q11, n1, q01, n1)
	return st.commit()


func _add_airlock_quad_cw(st: SurfaceTool, p00: Vector3, n00: Vector3, p10: Vector3, n10: Vector3, p11: Vector3, n11: Vector3, p01: Vector3, n01: Vector3) -> void:
	_add_airlock_tri_cw(st, p00, n00, p10, n10, p11, n11)
	_add_airlock_tri_cw(st, p00, n00, p11, n11, p01, n01)


func _add_airlock_tri_cw(st: SurfaceTool, p0: Vector3, n0: Vector3, p1: Vector3, n1: Vector3, p2: Vector3, n2: Vector3) -> void:
	var cn := (p1 - p0).cross(p2 - p0)
	if cn.length_squared() < 1e-12:
		return
	var an := (n0 + n1 + n2).normalized()
	if cn.dot(an) < 0.0:
		st.set_normal(n0); st.add_vertex(p0)
		st.set_normal(n1); st.add_vertex(p1)
		st.set_normal(n2); st.add_vertex(p2)
	else:
		st.set_normal(n0); st.add_vertex(p0)
		st.set_normal(n2); st.add_vertex(p2)
		st.set_normal(n1); st.add_vertex(p1)
