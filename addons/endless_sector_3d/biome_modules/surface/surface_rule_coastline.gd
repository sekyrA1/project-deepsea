@tool
class_name SurfaceRuleCoastline
extends BiomeSurfaceRule
## Pinta automaticamente faixas de areia, vegetacao seca e rocha exposta em ilhas acima do nivel do mar.

@export var sea_level_y: float = 120.0
@export var sand_color: Color = Color(0.56, 0.50, 0.36, 1.0)
@export var grass_color: Color = Color(0.20, 0.36, 0.19, 1.0)
@export var cliff_color: Color = Color(0.26, 0.27, 0.30, 1.0)
@export var beach_below_margin: float = 1.8
@export var beach_above_margin: float = 3.2
@export var flat_up_dot_threshold: float = 0.72


func apply_to_color(
	base: Color,
	avg_y: float,
	up_dot: float,
	_acc_noise: float,
	_emit_strength: float,
	_accent_color: Color,
	is_ceiling: bool
) -> Color:
	if not enabled or (is_ceiling and not apply_on_ceiling):
		return base
	if avg_y < sea_level_y - beach_below_margin:
		return base
	var prev_a: float = base.a
	var out: Color = base
	if avg_y <= sea_level_y + beach_above_margin:
		out = base.lerp(sand_color, 0.72)
	elif up_dot > flat_up_dot_threshold:
		out = base.lerp(grass_color, 0.76)
	else:
		out = base.lerp(cliff_color, 0.60)
	out.a = prev_a
	return out
