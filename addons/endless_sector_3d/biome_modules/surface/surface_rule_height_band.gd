@tool
class_name SurfaceRuleHeightBand
extends BiomeSurfaceRule
## Pinta e opcionalmente acende emissao (base.a) dentro de uma faixa de altitude e/ou inclinacao (up_dot).
## Exemplos: rios de lava (max_y = -82, min_up_dot = 0.78), crosta glacial (min_up_dot = 0.78), pocas acidas.

@export var tint_color: Color = Color(1.0, 0.36, 0.04, 1.0)
@export var blend_weight: float = 0.85
@export var emission_alpha: float = 0.0
@export var min_y: float = -9999.0
@export var max_y: float = 9999.0
@export var min_up_dot: float = 0.0
@export var max_up_dot: float = 1.0
@export var min_accent_noise: float = -2.0


func apply_to_color(
	base: Color,
	avg_y: float,
	up_dot: float,
	acc_noise: float,
	_emit_strength: float,
	_accent_color: Color,
	is_ceiling: bool
) -> Color:
	if not enabled or (is_ceiling and not apply_on_ceiling):
		return base
	if avg_y < min_y or avg_y > max_y:
		return base
	if up_dot < min_up_dot or up_dot > max_up_dot:
		return base
	if acc_noise < min_accent_noise:
		return base
	var prev_a: float = base.a
	var out: Color = base.lerp(tint_color, clampf(blend_weight, 0.0, 1.0))
	out.a = maxf(prev_a, clampf(emission_alpha, 0.0, 1.0))
	return out
