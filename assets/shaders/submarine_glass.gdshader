shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform vec4 tint_color : source_color = vec4(0.05, 0.11, 0.11, 1.0);
uniform vec4 fresnel_color : source_color = vec4(0.22, 0.34, 0.32, 1.0);
uniform float base_alpha : hint_range(0.0, 1.0) = 0.16;
uniform float fresnel_alpha : hint_range(0.0, 1.0) = 0.48;
uniform float fresnel_power : hint_range(0.5, 6.0) = 2.6;
uniform float sheen_strength : hint_range(0.0, 2.0) = 0.08;
uniform float emission_strength : hint_range(0.0, 2.0) = 0.04;
uniform float glass_roughness : hint_range(0.0, 1.0) = 0.14;
uniform float glass_metallic : hint_range(0.0, 1.0) = 0.12;

varying vec3 v_local_pos;

void vertex() {
	v_local_pos = VERTEX;
}

void fragment() {
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, fresnel_power);

	float dirt = sin(v_local_pos.x * 7.5 + cos(v_local_pos.y * 6.3)) * cos(v_local_pos.z * 8.1);
	float smudge = smoothstep(0.35, 0.85, dirt) * 0.18;
	float edge_glow = fresnel * 0.55;

	vec3 glass_rgb = mix(tint_color.rgb, fresnel_color.rgb, clamp(fresnel * 0.75 + smudge * 0.4, 0.0, 1.0));
	ALBEDO = glass_rgb;
	METALLIC = glass_metallic;
	ROUGHNESS = clamp(glass_roughness + smudge * 0.35, 0.05, 0.65);
	SPECULAR = 0.75;

	EMISSION = glass_rgb * (sheen_strength * 0.18 + edge_glow * emission_strength);
	ALPHA = clamp(base_alpha + fresnel * fresnel_alpha + smudge * 0.18, 0.14, 0.76);
}
