@tool
class_name TerrainModSpires
extends BiomeTerrainModifier
## Gera cordilheiras afiadas, picos de basalto e agulhas montanhosas submersas.

@export var base_offset: float = -12.0
@export var peak_height: float = 105.0
@export var sharpness_exp: float = 2.1
@export var macro_mountain_height: float = 28.0
@export var headroom_below_sea: float = 16.0


func apply(ctx: BiomeTerrainContext) -> void:
	if not enabled:
		return
	var ridge: float = 1.0 - absf(ctx.n_spire)
	var peak_sharp: float = pow(clampf(ridge, 0.0, 1.0), sharpness_exp)
	var macro_mtn: float = clampf(ctx.n_fbm * 0.5 + 0.5, 0.0, 1.0)
	var delta_y: float = base_offset + peak_sharp * peak_height + macro_mtn * macro_mountain_height
	var next_y: float = _combine_height(ctx.floor_y, delta_y, ctx.custom_mask_a)
	ctx.floor_y = minf(BiomeTerrainContext.SEA_LEVEL_Y - headroom_below_sea, next_y)
	ctx.ceiling_y = maxf(ctx.ceiling_y, ctx.floor_y + 80.0)
