@tool
class_name TerrainModTerraces
extends BiomeTerrainModifier
## Esculpe terracos / degraus organicos (recifes de corais, platôs calcarios, escadarias abissais).

@export var step_count: float = 5.0
@export var step_height: float = 9.5
@export var base_offset: float = -16.0
@export var edge_smooth_min: float = 0.32
@export var edge_smooth_max: float = 0.72
@export var fbm_detail: float = 3.5


func apply(ctx: BiomeTerrainContext) -> void:
	if not enabled:
		return
	var raw_step: float = clampf((ctx.n_terrace + 1.0) * (step_count * 0.5), 0.0, step_count)
	var frac: float = raw_step - floorf(raw_step)
	var stepped: float = floorf(raw_step) + smoothstep(edge_smooth_min, edge_smooth_max, frac)
	var delta_y: float = base_offset + stepped * step_height + ctx.n_fbm * fbm_detail
	ctx.floor_y = _combine_height(ctx.floor_y, delta_y, ctx.custom_mask_a)
