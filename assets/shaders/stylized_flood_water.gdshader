shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

uniform vec4 shallow_color : source_color = vec4(0.04, 0.10, 0.095, 0.74);
uniform vec4 deep_color : source_color = vec4(0.008, 0.032, 0.036, 0.90);
uniform vec4 foam_color : source_color = vec4(0.24, 0.30, 0.28, 0.48);
uniform float wave_speed : hint_range(0.1, 4.0) = 1.25;
uniform float wave_height : hint_range(0.0, 0.08) = 0.015;
uniform float foam_distance : hint_range(0.02, 0.6) = 0.14;

varying vec3 v_world_pos;

float linearize_depth(float raw_d, mat4 inv_proj, vec2 uv) {
	vec4 ndc = vec4(uv * 2.0 - 1.0, raw_d, 1.0);
	vec4 vp = inv_proj * ndc;
	return -vp.z / max(vp.w, 0.0001);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = sin(wp.x * 2.4 + TIME * wave_speed) * cos(wp.z * 2.1 - TIME * wave_speed * 0.8);
	VERTEX.y += w * wave_height;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float scene_d = linearize_depth(texture(depth_tex, SCREEN_UV).r, INV_PROJECTION_MATRIX, SCREEN_UV);
	float water_d = -VERTEX.z;
	float depth_diff = max(scene_d - water_d, 0.0);

	float shore_foam = 1.0 - smoothstep(foam_distance * 0.45, foam_distance, depth_diff);
	float ripple = sin(v_world_pos.x * 4.5 + TIME * 1.6) * cos(v_world_pos.z * 4.5 - TIME * 1.3) * 0.5 + 0.5;
	float caustic_line = smoothstep(0.76, 0.94, ripple);

	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.8);

	vec3 col = mix(shallow_color.rgb, deep_color.rgb, smoothstep(0.0, 0.9, depth_diff));
	col = mix(col, foam_color.rgb, clamp(shore_foam * 0.65 + fresnel * 0.28 + caustic_line * 0.14, 0.0, 1.0));

	ALBEDO = col;
	ROUGHNESS = 0.16;
	SPECULAR = 0.72;
	EMISSION = vec3(0.0);
	ALPHA = clamp(mix(shallow_color.a, deep_color.a, smoothstep(0.0, 0.8, depth_diff)) + shore_foam * 0.2, 0.55, 0.94);
}
