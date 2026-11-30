@tool
class_name TerrainModCanyon
extends BiomeTerrainModifier
## Rasga canions navegaveis profundos com paredoes escalonados dramaticos.

@export var chasm_depth: float = 32.0
@export var wall_height: float = 92.0
@export var chasm_min_width: float = 0.11
@export var chasm_max_width: float = 0.34
@export var terrace_steps: float = 3.0
@export var terrace_weight: float = 0.14
@export var fbm_roughness: float = 8.0


func apply(ctx: BiomeTerrainContext) -> void:
	if not enabled:
		return
	var dist_chasm: float = absf(ctx.n_canyon)
	var wall_t: float = smoothstep(chasm_min_width, chasm_max_width, dist_chasm)
	var terrace_lip: float = floorf(wall_t * terrace_steps) * terrace_weight + wall_t * (1.0 - terrace_weight)
	var delta_y: float = -chasm_depth + terrace_lip * wall_height + ctx.n_fbm * fbm_roughness
	ctx.floor_y = _combine_height(ctx.floor_y, delta_y, ctx.custom_mask_a)
	ctx.custom_mask_a = maxf(ctx.custom_mask_a, 1.0 - wall_t)
