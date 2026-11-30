@tool
class_name TerrainModWaveRidges
extends BiomeTerrainModifier
## Modificador criativo: gera dunas submarinas, ondas geologicas ou costelas paralelas distorcidas por ruido.

@export var wave_direction_deg: float = 35.0
@export var wavelength: float = 64.0
@export var amplitude: float = 12.0
@export var warp_strength: float = 22.0
@export var sharpness: float = 1.6


func apply(ctx: BiomeTerrainContext) -> void:
	if not enabled or wavelength <= 0.1:
		return
	var rad: float = deg_to_rad(wave_direction_deg)
	var proj: float = ctx.world_x * cos(rad) + ctx.world_z * sin(rad)
	proj += ctx.n_fbm * warp_strength
	var phase: float = (proj / wavelength) * TAU
	var wave: float = sin(phase) * 0.5 + 0.5
	var shaped: float = pow(clampf(wave, 0.0, 1.0), sharpness) * 2.0 - 1.0
	ctx.floor_y = _combine_height(ctx.floor_y, shaped * amplitude, ctx.custom_mask_a)
