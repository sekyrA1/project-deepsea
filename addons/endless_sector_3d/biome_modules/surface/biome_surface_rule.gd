@tool
class_name BiomeSurfaceRule
extends Resource
## Regra modular de pintura e emissao por faceta low-poly (substitui os elif b_id == ... hardcoded).
## O canal alpha (base.a) controla a intensidade de emissao no shader abyssal_terrain_lowpoly.gdshader!

@export var enabled: bool = true
@export var apply_on_ceiling: bool = false


func apply_to_color(
	base: Color,
	_avg_y: float,
	_up_dot: float,
	_acc_noise: float,
	_emit_strength: float,
	_accent_color: Color,
	is_ceiling: bool
) -> Color:
	if not enabled:
		return base
	if is_ceiling and not apply_on_ceiling:
		return base
	return base
