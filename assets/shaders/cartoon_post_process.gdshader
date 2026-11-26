shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest;

group_uniforms CartoonOutlines;
uniform vec4 outline_color : source_color = vec4(0.012, 0.022, 0.025, 1.0);
uniform float outline_thickness : hint_range(0.5, 3.0) = 1.0;
uniform float depth_edge_threshold : hint_range(0.05, 2.0) = 0.4;
uniform float normal_edge_threshold : hint_range(0.1, 2.0) = 0.5;
uniform float outline_strength : hint_range(0.0, 1.0) = 0.0;
uniform float outline_fade_start : hint_range(2.0, 40.0) = 12.0;
uniform float outline_fade_end : hint_range(10.0, 120.0) = 32.0;

group_uniforms StylizedGrading;
uniform float shadow_lift : hint_range(0.0, 0.25) = 0.0;
uniform vec4 deep_shadow_tint : source_color = vec4(0.015, 0.045, 0.050, 1.0);
uniform vec4 warm_highlight_tint : source_color = vec4(1.06, 0.94, 0.80, 1.0);
uniform float saturation_boost : hint_range(0.4, 1.6) = 0.78;
uniform float contrast_amount : hint_range(0.8, 1.6) = 1.18;
uniform float toon_quantize_blend : hint_range(0.0, 0.6) = 0.0;
uniform float toon_steps : hint_range(4.0, 24.0) = 16.0;
uniform float vignette_strength : hint_range(0.0, 0.75) = 0.36;

group_uniforms AbyssalFilmTexture;
uniform float grain_strength : hint_range(0.0, 0.12) = 0.026;
uniform float dither_strength : hint_range(0.0, 0.08) = 0.016;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float bayer4x4(vec2 frag_coord) {
	int x = int(mod(frag_coord.x, 4.0));
	int y = int(mod(frag_coord.y, 4.0));
	int idx = x + y * 4;
	const float m[16] = float[16](
		0.0/16.0, 8.0/16.0, 2.0/16.0, 10.0/16.0,
		12.0/16.0, 4.0/16.0, 14.0/16.0, 6.0/16.0,
		3.0/16.0, 11.0/16.0, 1.0/16.0, 9.0/16.0,
		15.0/16.0, 7.0/16.0, 13.0/16.0, 5.0/16.0
	);
	return m[idx] - 0.5;
}

vec3 lin_to_perc(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

vec3 perc_to_lin(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(2.2));
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 col = texture(screen_tex, uv).rgb;

	// Grading Gritty Industrial / Abyssal Film em espaço perceptual
	vec3 perc = lin_to_perc(col);
	float p_lum = dot(perc, vec3(0.2126, 0.7152, 0.0722));

	// S-curve suave para contraste firme sem perder leitura perto de lâmpadas
	vec3 clamped = clamp(perc, vec3(0.0), vec3(1.0));
	vec3 scurve = clamped * clamped * (3.0 - 2.0 * clamped);
	float curve_w = clamp(contrast_amount - 1.0, 0.0, 0.55);
	vec3 graded_p = mix(perc, scurve, curve_w);

	// Desaturação controlada
	float g_lum = dot(graded_p, vec3(0.2126, 0.7152, 0.0722));
	graded_p = max(mix(vec3(g_lum), graded_p, saturation_boost), vec3(0.0));

	// Split-toning: sombras em azul-petróleo escuro, realces em âmbar industrial quente
	float shadow_w = 1.0 - smoothstep(0.03, 0.28, g_lum);
	float hi_w = smoothstep(0.32, 0.85, g_lum);
	vec3 shadow_col = lin_to_perc(deep_shadow_tint.rgb);
	graded_p = mix(graded_p, graded_p * 0.72 + shadow_col * (0.45 + shadow_lift), shadow_w * 0.65);
	graded_p *= mix(vec3(1.0), warm_highlight_tint.rgb, hi_w * 0.55);

	// Film grain sutil + Bayer dithering contra banding em degradês escuros
	float t_step = floor(TIME * 18.0) * 0.37;
	float grain = (hash12(FRAGCOORD.xy + vec2(t_step, -t_step * 1.3)) - 0.5) * grain_strength;
	float dither = bayer4x4(FRAGCOORD.xy) * dither_strength;
	float dark_boost = mix(1.0, 0.55, hi_w);
	graded_p = clamp(graded_p + vec3((grain + dither) * dark_boost), vec3(0.0), vec3(1.5));

	vec3 final_lin = perc_to_lin(graded_p);

	// Vinheta pesada de escafandro / câmera industrial abissal
	float radial = length((uv - 0.5) * vec2(1.18, 1.0));
	float vig = smoothstep(0.34, 0.92, radial) * vignette_strength;
	ALBEDO = mix(final_lin, outline_color.rgb * 0.25, vig);
}
