@tool
class_name TerrainModRadialIsland
extends BiomeTerrainModifier
## Cria montes marinhos submersos (SEAMOUNT) OU ilhas reais emergindo acima de SEA_LEVEL_Y (ARCHIPELAGO)
## centrados na celula Voronoi, com suporte a ilhotas satelites.

@export var is_surface_archipelago: bool = false
@export var outer_radius: float = 155.0
@export var plateau_radius: float = 46.0
@export var dome_height: float = 68.0
@export var surface_peak_above_sea: float = 42.0
@export var enable_satellites: bool = false
@export var satellite_weight: float = 0.82
@export var clamp_below_sea_margin: float = 22.0


func apply(ctx: BiomeTerrainContext) -> void:
	if not enabled:
		return
	var d: float = ctx.dist_to_cell_center
	var main_dome: float = 0.0
	if d < outer_radius:
		var u: float = clampf((outer_radius - d) / maxf(1.0, outer_radius - plateau_radius), 0.0, 1.0)
		main_dome = u * u * (3.0 - 2.0 * u)

	if is_surface_archipelago:
		var island_mask: float = main_dome
		if enable_satellites:
			var sat_n: float = clampf((ctx.n_spire * 0.6 + ctx.n_fbm * 0.4) * 0.5 + 0.5, 0.0, 1.0)
			var sat_island: float = smoothstep(0.56, 0.84, sat_n)
			island_mask = maxf(main_dome, sat_island * satellite_weight)
		var sea_floor: float = ctx.base_depth - 14.0 + ctx.n_fbm * 8.0
		var island_top: float = BiomeTerrainContext.SEA_LEVEL_Y + surface_peak_above_sea + ctx.n_terrace * 12.0
		var target_y: float = lerpf(sea_floor, island_top, island_mask)
		ctx.floor_y = lerpf(ctx.floor_y, target_y, clampf(strength, 0.0, 1.0))
		ctx.custom_mask_a = maxf(ctx.custom_mask_a, island_mask)
	else:
		var target_sm: float = minf(
			BiomeTerrainContext.SEA_LEVEL_Y - clamp_below_sea_margin,
			ctx.base_depth - 12.0 + main_dome * dome_height + ctx.n_fbm * lerpf(9.0, 1.8, main_dome)
		)
		ctx.floor_y = lerpf(ctx.floor_y, target_sm, clampf(strength, 0.0, 1.0))
		ctx.custom_mask_a = maxf(ctx.custom_mask_a, main_dome)
