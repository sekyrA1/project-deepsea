@tool
class_name TerrainModCraterField
extends BiomeTerrainModifier
## Modificador criativo: esculpe campos de crateras circulares deterministicas com borda elevada
## e fundo rebaixado (otimo para abismos vulcanicos, ossarios e biomas alienigenas).

@export var cell_size: float = 135.0
@export var crater_radius_min: float = 22.0
@export var crater_radius_max: float = 48.0
@export var crater_depth: float = 20.0
@export var rim_height: float = 8.5
@export var crater_density: float = 0.65

var _seed: int = 4242


func prepare_for_seed(world_seed: int) -> void:
	_seed = world_seed ^ 0x51C7A


func apply(ctx: BiomeTerrainContext) -> void:
	if not enabled or cell_size <= 1.0:
		return
	var gx: int = floori(ctx.world_x / cell_size)
	var gz: int = floori(ctx.world_z / cell_size)
	var best_delta: float = 0.0
	var max_mask: float = 0.0

	for ox: int in range(-1, 2):
		for oz: int in range(-1, 2):
			var cx_i: int = gx + ox
			var cz_i: int = gz + oz
			var h: int = posmod((cx_i * 73856093) ^ (cz_i * 19349663) ^ _seed, 10000)
			if float(h) / 10000.0 > crater_density:
				continue
			var jx: float = 0.25 + float(posmod(h * 17, 500)) / 1000.0
			var jz: float = 0.25 + float(posmod(h * 31, 500)) / 1000.0
			var ccx: float = (float(cx_i) + jx) * cell_size
			var ccz: float = (float(cz_i) + jz) * cell_size
			var rad: float = lerpf(crater_radius_min, crater_radius_max, float(posmod(h * 13, 1000)) / 1000.0)
			var dx: float = ctx.world_x - ccx
			var dz: float = ctx.world_z - ccz
			var dist: float = sqrt(dx * dx + dz * dz)
			var rim_outer: float = rad * 1.35
			if dist >= rim_outer:
				continue
			var rn: float = dist / maxf(1.0, rad)
			var delta_c: float = 0.0
			if rn < 1.0:
				var bowl: float = 1.0 - rn * rn
				delta_c = -crater_depth * bowl + rim_height * smoothstep(0.68, 1.0, rn)
				max_mask = maxf(max_mask, bowl)
			else:
				var rim_falloff: float = 1.0 - smoothstep(1.0, 1.35, rn)
				delta_c = rim_height * rim_falloff
			if absf(delta_c) > absf(best_delta):
				best_delta = delta_c

	if absf(best_delta) > 0.001:
		ctx.floor_y = _combine_height(ctx.floor_y, best_delta, ctx.custom_mask_a)
		ctx.custom_mask_b = maxf(ctx.custom_mask_b, max_mask)
