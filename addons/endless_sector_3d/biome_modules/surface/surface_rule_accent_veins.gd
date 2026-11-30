@tool
class_name SurfaceRuleAccentVeins
extends BiomeSurfaceRule
## Desenha veios/fissuras emissivas controladas pelo accent_noise (lava, eletricidade, acido, bioluminescencia).

@export var use_biome_accent_color: bool = true
@export var override_color: Color = Color(0.32, 0.62, 1.0, 1.0)
@export var noise_threshold: float = 0.30
@export var gain: float = 2.5
@export var max_weight: float = 0.92
@export var emission_scale: float = 1.0
@export var min_biome_emit_strength: float = 0.0


func apply_to_color(
	base: Color,
	_avg_y: float,
	_up_dot: float,
	acc_noise: float,
	emit_strength: float,
	accent_color: Color,
	is_ceiling: bool
) -> Color:
	if not enabled or (is_ceiling and not apply_on_ceiling):
		return base
	if emit_strength < min_biome_emit_strength:
		return base
	if acc_noise <= noise_threshold:
		return base
	var mult: float = emit_strength if min_biome_emit_strength > 0.001 else 1.0
	var w: float = clampf((acc_noise - noise_threshold) * gain * mult, 0.0, max_weight)
	if w <= 0.001:
		return base
	var col: Color = accent_color if use_biome_accent_color else override_color
	var prev_a: float = base.a
	var out: Color = base.lerp(col, w * 0.88)
	out.a = maxf(prev_a, clampf(w * emission_scale, 0.0, 1.0))
	return out
