@tool
class_name CraftGridRules
extends Resource
## Regras modulares para expansão em Grid 3D (estilo Raft / Subnautica) mantendo a silhueta do veículo.
## Impede que a largura lateral (eixo X) se aproxime do comprimento (eixo Z), preservando o formato de submarino.

enum NeighborBit {
	POS_X = 1,
	NEG_X = 2,
	POS_Y = 4,
	NEG_Y = 8,
	POS_Z = 16,
	NEG_Z = 32,
}

@export var cell_size: Vector3 = Vector3(2.0, 2.5, 2.0)
@export_range(0.15, 0.85) var max_width_to_length_ratio: float = 0.65
@export_range(0.0, 0.85) var min_rectangular_fill_ratio: float = 0.40
@export var min_length_z_before_widening: int = 3
@export var max_height_y: int = 2
@export var max_lateral_half_span: int = 2
@export var require_lower_deck_support: bool = true


func can_place_cell(occupied_cells: Array[Vector3i], candidate: Vector3i) -> Dictionary:
	if occupied_cells.has(candidate):
		return {"valid": false, "reason": "Célula já ocupada."}

	if candidate.y < 0:
		return {"valid": false, "reason": "Não é possível expandir abaixo da quilha (Y < 0)."}

	if not occupied_cells.is_empty() and not _is_adjacent_to_any(occupied_cells, candidate):
		return {"valid": false, "reason": "Precisa encaixar em um módulo vizinho."}

	if require_lower_deck_support and candidate.y > 0 and not occupied_cells.has(candidate + Vector3i(0, -1, 0)):
		return {
			"valid": false,
			"reason": "Andar superior exige módulo de apoio abaixo em %s." % str(candidate + Vector3i(0, -1, 0))
		}

	var simulated: Array[Vector3i] = occupied_cells.duplicate()
	simulated.append(candidate)

	var min_c: Vector3i = simulated[0]
	var max_c: Vector3i = simulated[0]
	var min_y0 := Vector3i(999999, 0, 999999)
	var max_y0 := Vector3i(-999999, 0, -999999)
	var count_y0: int = 0
	for c in simulated:
		min_c = min_c.min(c)
		max_c = max_c.max(c)
		if c.y == 0:
			min_y0 = min_y0.min(c)
			max_y0 = max_y0.max(c)
			count_y0 += 1

	var span_x: int = (max_c.x - min_c.x) + 1
	var span_y: int = (max_c.y - min_c.y) + 1
	var span_z: int = (max_c.z - min_c.z) + 1

	if span_y > max_height_y:
		return {"valid": false, "reason": "Altura máxima atingida (%d andares)." % max_height_y}

	if absi(candidate.x) > max_lateral_half_span:
		return {"valid": false, "reason": "Limite lateral atingido (máximo ±%d do eixo central)." % max_lateral_half_span}

	if span_x > 1:
		if span_z < min_length_z_before_widening:
			return {"valid": false, "reason": "Alongue o casco (proa/popa) para %d+ blocos antes de alargar." % min_length_z_before_widening}
		var ratio := float(span_x) / float(span_z)
		if ratio > max_width_to_length_ratio:
			return {
				"valid": false,
				"reason": "Proporção pouco retangular: largura %d (%.0f%%) excede limite %.0f%% do comprimento (%d). Alongue a proa ou popa primeiro." % [
					span_x, ratio * 100.0, max_width_to_length_ratio * 100.0, span_z
				]
			}
		if candidate.y == 0 and min_rectangular_fill_ratio > 0.0 and count_y0 > 0:
			var y0_span_x := (max_y0.x - min_y0.x) + 1
			var y0_span_z := (max_y0.z - min_y0.z) + 1
			var fill_ratio := float(count_y0) / float(maxi(1, y0_span_x * y0_span_z))
			if fill_ratio < min_rectangular_fill_ratio:
				return {
					"valid": false,
					"reason": "Formato pouco retangular (preenchimento %.0f%% < %.0f%%): complete os compartimentos ao lado antes de estender pontas." % [
						fill_ratio * 100.0, min_rectangular_fill_ratio * 100.0
					]
				}

	return {"valid": true, "reason": ""}


func get_neighbor_mask(occupied_cells: Array[Vector3i], cell: Vector3i) -> int:
	var mask := 0
	if occupied_cells.has(cell + Vector3i(1, 0, 0)):
		mask |= NeighborBit.POS_X
	if occupied_cells.has(cell + Vector3i(-1, 0, 0)):
		mask |= NeighborBit.NEG_X
	if occupied_cells.has(cell + Vector3i(0, 1, 0)):
		mask |= NeighborBit.POS_Y
	if occupied_cells.has(cell + Vector3i(0, -1, 0)):
		mask |= NeighborBit.NEG_Y
	if occupied_cells.has(cell + Vector3i(0, 0, 1)):
		mask |= NeighborBit.POS_Z
	if occupied_cells.has(cell + Vector3i(0, 0, -1)):
		mask |= NeighborBit.NEG_Z
	return mask


static func rotate_mask_y(mask: int, rotation_steps_y: int) -> int:
	var steps := posmod(rotation_steps_y, 4)
	if steps == 0:
		return mask
	var out_mask := mask & (NeighborBit.POS_Y | NeighborBit.NEG_Y)
	for bit in [NeighborBit.POS_X, NeighborBit.NEG_X, NeighborBit.POS_Z, NeighborBit.NEG_Z]:
		if (mask & bit) != 0:
			out_mask |= rotate_face_bit_y(bit, steps)
	return out_mask


static func rotate_face_bit_y(face_bit: int, rotation_steps_y: int) -> int:
	var steps := posmod(rotation_steps_y, 4)
	var current := face_bit
	for _i in range(steps):
		match current:
			NeighborBit.POS_X:
				current = NeighborBit.NEG_Z
			NeighborBit.NEG_Z:
				current = NeighborBit.NEG_X
			NeighborBit.NEG_X:
				current = NeighborBit.POS_Z
			NeighborBit.POS_Z:
				current = NeighborBit.POS_X
			_:
				break
	return current


func _is_adjacent_to_any(occupied_cells: Array[Vector3i], candidate: Vector3i) -> bool:
	const DIRS := [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1),
	]
	for d in DIRS:
		if occupied_cells.has(candidate + d):
			return true
	return false
