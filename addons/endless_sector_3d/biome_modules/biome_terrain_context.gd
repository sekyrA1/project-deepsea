@tool
class_name BiomeTerrainContext
extends RefCounted
## Contexto reutilizavel (zero alocacao de Dictionary por vertice!) passado para o stack
## de BiomeTerrainModifier durante a amostragem de terreno.

const SEA_LEVEL_Y: float = 120.0
const MIN_CAVERN_HEADROOM: float = 32.0

var world_x: float = 0.0
var world_z: float = 0.0
var cell_cx: float = 0.0
var cell_cz: float = 0.0
var dist_to_cell_center: float = 0.0
var tier: int = 1
var base_depth: float = -20.0

# Noises compartilhados pre-amostrados pelo AbyssalTerrainSampler
var n_fbm: float = 0.0
var n_canyon: float = 0.0
var n_spire: float = 0.0
var n_terrace: float = 0.0
var n_ceil: float = 0.0
var n_accent: float = 0.0

# Estado mutado pela pilha de modificadores
var floor_y: float = -20.0
var ceiling_y: float = 44.0
var ceiling_mask: float = 0.0
var custom_mask_a: float = 0.0 # Ex: mascara de ilha / rio / platô
var custom_mask_b: float = 0.0 # Ex: mascara de cratera / fissura


func reset_for_eval(
	p_wx: float,
	p_wz: float,
	p_cx: float,
	p_cz: float,
	p_tier: int,
	p_base_depth: float,
	p_fbm: float,
	p_canyon: float,
	p_spire: float,
	p_terrace: float,
	p_ceil: float,
	p_accent: float
) -> void:
	world_x = p_wx
	world_z = p_wz
	cell_cx = p_cx
	cell_cz = p_cz
	var dx: float = p_wx - p_cx
	var dz: float = p_wz - p_cz
	dist_to_cell_center = sqrt(dx * dx + dz * dz)
	tier = p_tier
	base_depth = p_base_depth
	n_fbm = p_fbm
	n_canyon = p_canyon
	n_spire = p_spire
	n_terrace = p_terrace
	n_ceil = p_ceil
	n_accent = p_accent
	floor_y = p_base_depth
	ceiling_y = p_base_depth + 64.0
	ceiling_mask = 0.0
	custom_mask_a = 0.0
	custom_mask_b = 0.0
