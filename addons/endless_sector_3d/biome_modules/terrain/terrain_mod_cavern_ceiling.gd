@tool
class_name TerrainModCavernCeiling
extends BiomeTerrainModifier
## Ativa teto de caverna (Double-Heightmap) com estalactites e altura livre minima navegavel.

@export var floor_offset: float = -14.0
@export var floor_fbm_amp: float = 11.0
@export var ceiling_height_above_base: float = 40.0
@export var stalactite_amplitude: float = 16.0
@export var min_headroom: float = 32.0
@export var ceiling_coverage: float = 1.0


func apply(ctx: BiomeTerrainContext) -> void:
	if not enabled:
		return
	var delta_f: float = floor_offset + ctx.n_fbm * floor_fbm_amp
	ctx.floor_y = _combine_height(ctx.floor_y, delta_f, ctx.custom_mask_a)
	var cy: float = maxf(ctx.floor_y + min_headroom, ctx.base_depth + ceiling_height_above_base + ctx.n_ceil * stalactite_amplitude)
	ctx.ceiling_y = cy
	ctx.ceiling_mask = maxf(ctx.ceiling_mask, clampf(ceiling_coverage * strength, 0.0, 1.0))
