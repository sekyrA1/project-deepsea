@tool
class_name TerrainModNoiseLayer
extends BiomeTerrainModifier
## Camada de ruido configuravel no Inspector: pode usar o FBM compartilhado ou um FastNoiseLite proprio,
## com suporte a modo Ridge (cristas afiadas), expoente e remapeamento por Curve visual.

@export var use_shared_fbm: bool = true
@export var custom_noise: FastNoiseLite = null
@export var seed_offset: int = 1337
@export var amplitude: float = 8.0
@export var y_offset: float = 0.0
@export var ridge_mode: bool = false
@export var power_exponent: float = 1.0
@export var remap_curve: Curve = null
@export var clamp_max_y: float = 9999.0


func prepare_for_seed(world_seed: int) -> void:
	if not use_shared_fbm and custom_noise != null:
		custom_noise.seed = world_seed + seed_offset


func apply(ctx: BiomeTerrainContext) -> void:
	if not enabled:
		return
	var n: float = ctx.n_fbm
	if not use_shared_fbm and custom_noise != null:
		n = custom_noise.get_noise_2d(ctx.world_x, ctx.world_z)

	var shaped: float = n
	if ridge_mode:
		shaped = 1.0 - absf(n)
		if power_exponent > 1.001 or power_exponent < 0.999:
			shaped = pow(clampf(shaped, 0.0, 1.0), power_exponent)
	elif remap_curve != null:
		var u: float = clampf(n * 0.5 + 0.5, 0.0, 1.0)
		shaped = remap_curve.sample_baked(u) * 2.0 - 1.0
	elif power_exponent > 1.001 or power_exponent < 0.999:
		var sign_n: float = -1.0 if n < 0.0 else 1.0
		shaped = sign_n * pow(absf(n), power_exponent)

	var val: float = y_offset + shaped * amplitude
	ctx.floor_y = minf(clamp_max_y, _combine_height(ctx.floor_y, val, ctx.custom_mask_a))
