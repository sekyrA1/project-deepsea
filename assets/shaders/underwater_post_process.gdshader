shader_type canvas_item;

uniform sampler2D SCREEN_TEXTURE : hint_screen_texture, filter_linear_mipmap;
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform vec4 water_tint : source_color = vec4(0.04, 0.24, 0.28, 1.0);
uniform float distortion_strength : hint_range(0.0, 0.025) = 0.0055;
uniform float chromatic_strength : hint_range(0.0, 0.015) = 0.0032;

void fragment() {
	if (intensity <= 0.001) {
		COLOR = texture(SCREEN_TEXTURE, SCREEN_UV);
	} else {
		vec2 uv = SCREEN_UV;
		vec2 centered = uv - vec2(0.5);
		float edge_dist = length(centered) * 1.4142;

		// Organic underwater refraction ripple
		float t = TIME;
		float wave_x = sin(uv.y * 16.0 + t * 2.1) * cos(uv.x * 11.0 - t * 1.4);
		float wave_y = cos(uv.x * 14.0 + t * 1.8) * sin(uv.y * 12.0 + t * 1.2);
		float ripple_mask = mix(0.35, 1.0, clamp(edge_dist, 0.0, 1.0));
		vec2 offset = vec2(wave_x, wave_y) * distortion_strength * intensity * ripple_mask;

		// Subtle chromatic aberration toward mask/viewport edges
		vec2 dir = edge_dist > 0.0001 ? normalize(centered) : vec2(0.0);
		float chroma = chromatic_strength * intensity * edge_dist * edge_dist;
		vec2 uv_r = clamp(uv + offset + dir * chroma, vec2(0.001), vec2(0.999));
		vec2 uv_g = clamp(uv + offset, vec2(0.001), vec2(0.999));
		vec2 uv_b = clamp(uv + offset - dir * chroma, vec2(0.001), vec2(0.999));

		float r = texture(SCREEN_TEXTURE, uv_r).r;
		float g = texture(SCREEN_TEXTURE, uv_g).g;
		float b = texture(SCREEN_TEXTURE, uv_b).b;
		vec3 col = vec3(r, g, b);

		// Subtle floating caustic shimmer & cool underwater grade
		float caustic = sin(uv.x * 24.0 + t * 1.7 + sin(uv.y * 18.0 - t * 1.3))
			* cos(uv.y * 20.0 - t * 1.1);
		col += vec3(0.02, 0.06, 0.07) * max(0.0, caustic) * intensity * 0.45;
		col = mix(col, col * vec3(0.76, 0.96, 1.04) + water_tint.rgb * 0.14, intensity * 0.48);

		// Soft teal-dark abyssal edge vignette
		float vig = smoothstep(0.35, 1.15, edge_dist);
		col = mix(col, water_tint.rgb * 0.25, vig * intensity * 0.62);

		COLOR = vec4(col, 1.0);
	}
}
