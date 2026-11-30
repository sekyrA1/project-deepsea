@tool
class_name TerrainModCurveRemap
extends BiomeTerrainModifier
## Modificador criativo: remapeia a altura acumulada (relativa a base_depth) usando uma Curve visual do Godot!
## Permite criar platôs perfeitos, degraus assimetricos ou fossas abruptas direto no Inspector.

@export var input_min_offset: float = -45.0
@export var input_max_offset: float = 65.0
@export var output_min_offset: float = -45.0
@export var output_max_offset: float = 65.0
@export var height_curve: Curve = null


func apply(ctx: BiomeTerrainContext) -> void:
	if not enabled or height_curve == null:
		return
	var rel_y: float = ctx.floor_y - ctx.base_depth
	var span_in: float = maxf(0.001, input_max_offset - input_min_offset)
	var u: float = clampf((rel_y - input_min_offset) / span_in, 0.0, 1.0)
	var sampled: float = height_curve.sample_baked(u)
	var target_y: float = ctx.base_depth + lerpf(output_min_offset, output_max_offset, sampled)
	ctx.floor_y = lerpf(ctx.floor_y, target_y, clampf(strength, 0.0, 1.0))
