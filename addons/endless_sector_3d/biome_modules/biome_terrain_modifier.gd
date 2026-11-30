@tool
class_name BiomeTerrainModifier
extends Resource
## Classe base (Strategy Resource) para modificadores modulares de relevo empilhaveis em um .tres de bioma.
## Qualquer novo tipo de relevo pode herdar esta classe e ser arrastado diretamente no Inspector!

enum BlendMode {
	ADD = 0,
	REPLACE = 1,
	MAX = 2,
	MIN = 3,
	LERP_BY_MASK_A = 4,
}

@export var enabled: bool = true
@export var strength: float = 1.0
@export var blend_mode: BlendMode = BlendMode.ADD


func prepare_for_seed(_world_seed: int) -> void:
	pass


func apply(_ctx: BiomeTerrainContext) -> void:
	pass


func _combine_height(current_y: float, delta_or_target: float, mask_a: float = 0.0) -> float:
	var val: float = delta_or_target * strength
	match blend_mode:
		BlendMode.ADD:
			return current_y + val
		BlendMode.REPLACE:
			return lerpf(current_y, delta_or_target, clampf(strength, 0.0, 1.0))
		BlendMode.MAX:
			return maxf(current_y, delta_or_target)
		BlendMode.MIN:
			return minf(current_y, delta_or_target)
		BlendMode.LERP_BY_MASK_A:
			return lerpf(current_y, delta_or_target, clampf(mask_a * strength, 0.0, 1.0))
		_:
			return current_y + val
