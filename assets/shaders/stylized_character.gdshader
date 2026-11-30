shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap;
uniform sampler2D metallic_tex : hint_default_black, filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform float use_pbr_maps : hint_range(0.0, 1.0) = 0.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.75;
uniform vec4 tint_color : source_color = vec4(0.84, 0.80, 0.74, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.32, 0.48, 0.62, 1.0);
uniform float shade_cutoff : hint_range(0.1, 0.9) = 0.48;
uniform float shade_softness : hint_range(0.01, 0.35) = 0.12;
uniform float shadow_floor : hint_range(0.05, 0.65) = 0.28;
uniform float specular_strength : hint_range(0.0, 0.8) = 0.22;
uniform float rim_strength : hint_range(0.0, 0.8) = 0.0;
uniform float rim_power : hint_range(1.0, 6.0) = 3.2;
uniform vec4 rim_color : source_color = vec4(0.36, 0.78, 0.92, 1.0);
uniform float char_roughness : hint_range(0.2, 1.0) = 0.84;
uniform float use_vertex_color : hint_range(0.0, 1.0) = 0.0;

group_uniforms CameraProximityFade;
uniform float near_fade_enabled : hint_range(0.0, 1.0) = 1.0;
uniform float near_fade_start : hint_range(0.05, 0.5) = 0.22;
uniform float near_fade_end : hint_range(0.15, 0.7) = 0.35;
uniform float near_fade_dot_size : hint_range(2.0, 12.0) = 3.6;
uniform float wall_body_max_dot_density : hint_range(0.0, 0.5) = 0.16;

instance uniform float wall_body_fade : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void fragment() {
	if (near_fade_enabled > 0.5) {
		float cam_dist = length(VERTEX);
		float w_fade = clamp(wall_body_fade, 0.0, 1.0);
		float fade_t = smoothstep(near_fade_start, near_fade_end, cam_dist);
		if (w_fade > 0.001) {
			float close_clear = smoothstep(0.16, 0.42, cam_dist);
			float whole_body_density = close_clear * wall_body_max_dot_density;
			fade_t = mix(fade_t, min(fade_t, whole_body_density), w_fade);
		}
		if (fade_t < 0.999) {
			// Screen-Door / Halftone dot dithering diagonal perto da lente ou corpo inteiro contra parede
			vec2 grid_uv = FRAGCOORD.xy / max(near_fade_dot_size, 2.0);
			if (mod(floor(grid_uv.y), 2.0) > 0.5) {
				grid_uv.x += 0.5;
			}
			vec2 cell = fract(grid_uv) - 0.5;
			float dot_r = length(cell) * 1.4142135;
			if (fade_t < dot_r) {
				discard;
			}
		}
	}

	vec3 col;
	float grime = 0.0;
	if (use_vertex_color > 0.5) {
		col = COLOR.rgb * tint_color.rgb;
	} else if (use_pbr_maps > 0.5) {
		col = texture(albedo_tex, UV).rgb * tint_color.rgb;
	} else {
		vec4 tex = texture(albedo_tex, UV);
		float weave = (hash21(floor(UV * 180.0)) - 0.5) * 0.08;
		grime = smoothstep(0.2, 0.9, sin(UV.x * 19.0) * cos(UV.y * 23.0)) * 0.12;
		col = tex.rgb * tint_color.rgb * (1.0 + weave - grime);
	}

	ALBEDO = col;
	if (use_pbr_maps > 0.5) {
		ROUGHNESS = clamp(texture(roughness_tex, UV).r, 0.12, 0.98);
		METALLIC = clamp(texture(metallic_tex, UV).r, 0.0, 1.0);
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	} else {
		ROUGHNESS = clamp(char_roughness + grime * 0.12, 0.35, 0.96);
		METALLIC = 0.05;
	}
	SPECULAR = specular_strength;
	EMISSION = vec3(0.0);
}
