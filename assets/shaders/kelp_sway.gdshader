shader_type spatial;
render_mode cull_disabled, diffuse_lambert;

// Shader Low-Poly para algas/kelp em MultiMeshInstance3D balancando na correnteza
uniform float sway_speed : hint_range(0.1, 5.0) = 1.45;
uniform float sway_amount : hint_range(0.0, 1.5) = 0.42;
uniform float emission_strength : hint_range(0.0, 2.0) = 0.08;

varying vec4 v_color;

void vertex() {
	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float height_factor = clamp(VERTEX.y * 0.16, 0.0, 1.8);
	float phase = world_origin.x * 0.17 + world_origin.z * 0.13 + INSTANCE_CUSTOM.x * 6.2831;
	float sway_x = sin(TIME * sway_speed + phase + VERTEX.y * 0.35) * sway_amount * height_factor;
	float sway_z = cos(TIME * sway_speed * 0.82 + phase * 1.3 + VERTEX.y * 0.28) * sway_amount * 0.65 * height_factor;
	VERTEX.x += sway_x;
	VERTEX.z += sway_z;
	v_color = INSTANCE_CUSTOM.y > 0.001 ? vec4(COLOR.rgb, INSTANCE_CUSTOM.y) : COLOR;
}

void fragment() {
	ALBEDO = v_color.rgb;
	ROUGHNESS = 0.84;
	METALLIC = 0.02;
	EMISSION = v_color.rgb * emission_strength;
}
