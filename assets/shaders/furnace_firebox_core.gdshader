shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float heat_intensity : hint_range(0.0, 1.5) = 0.7;
uniform float ignited : hint_range(0.0, 1.0) = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.45);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * noise2d(p);
		p *= 2.07;
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 c_uv = UV * 2.0 - 1.0;
	float rad = length(c_uv);
	float rim_mask = 1.0 - smoothstep(0.68, 1.0, rad);

	// Camada de carvões em brasa rachados + labaredas subindo
	float t = TIME;
	float coal_cells = fbm(UV * 6.5 + vec2(0.0, -t * 0.22));
	float fissures = smoothstep(0.38, 0.68, coal_cells);
	float flame_waves = fbm(UV * 4.5 + vec2(sin(t * 1.4) * 0.18, -t * 2.15));
	float flicker = 0.86 + 0.14 * sin(t * 13.7) * cos(t * 8.3);

	float thermal = clamp(heat_intensity, 0.0, 1.5);
	float fire_mix = clamp((fissures * 0.68 + flame_waves * 0.62) * flicker * (0.55 + thermal * 0.72), 0.0, 1.6);

	vec3 ash_dark = vec3(0.035, 0.025, 0.02);
	vec3 ember_red = vec3(0.85, 0.14, 0.02);
	vec3 flame_orange = vec3(1.6, 0.52, 0.06);
	vec3 core_gold = vec3(2.8, 1.65, 0.45);

	vec3 hot_col = mix(ash_dark, ember_red, smoothstep(0.12, 0.42, fire_mix));
	hot_col = mix(hot_col, flame_orange, smoothstep(0.38, 0.82, fire_mix));
	hot_col = mix(hot_col, core_gold, smoothstep(0.78, 1.32, fire_mix) * clamp(thermal, 0.25, 1.35));

	// Brasa fraca residual quando desligada e ainda quente
	vec3 cold_ash = mix(vec3(0.02, 0.02, 0.022), vec3(0.28, 0.05, 0.015), smoothstep(0.50, 0.80, fissures) * clamp(thermal * 0.8, 0.0, 1.0));
	vec3 col = mix(cold_ash, hot_col, clamp(ignited, 0.0, 1.0));

	ALBEDO = col * (0.28 + 0.72 * rim_mask);
}
