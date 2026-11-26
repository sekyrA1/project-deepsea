shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform vec4 rock_base_color : source_color = vec4(0.09, 0.105, 0.10, 1.0);
uniform vec4 rock_strata_color : source_color = vec4(0.045, 0.055, 0.055, 1.0);
uniform vec4 bio_moss_color : source_color = vec4(0.07, 0.13, 0.10, 1.0);
uniform vec4 caustic_color : source_color = vec4(0.16, 0.32, 0.34, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.22, 0.42, 0.56, 1.0);
uniform float strata_scale : hint_range(0.1, 4.0) = 0.65;
uniform float caustic_strength : hint_range(0.0, 1.2) = 0.025;
uniform float bio_emission : hint_range(0.0, 2.0) = 0.0;
uniform float normal_strength : hint_range(0.0, 0.6) = 0.28;
uniform float shade_cutoff : hint_range(0.1, 0.9) = 0.46;
uniform float shade_softness : hint_range(0.01, 0.35) = 0.12;
uniform float shadow_floor : hint_range(0.05, 0.65) = 0.22;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm2(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise2(p);
		p = p * 2.13 + vec2(9.2, 4.7);
		amp *= 0.5;
	}
	return v;
}

float caustic_wave(vec2 p, float t) {
	float a = sin(p.x * 1.3 + t * 0.65 + cos(p.y * 1.15 - t * 0.45));
	float b = cos(p.y * 1.4 - t * 0.55 + sin(p.x * 1.1 + t * 0.35));
	float v = 1.0 - abs(a + b) * 0.5;
	return smoothstep(0.68, 0.96, v) * 0.38;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 w = pow(abs(normalize(v_world_nrm)), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);

	float n_x = fbm2(v_world_pos.zy * 0.95);
	float n_y = fbm2(v_world_pos.xz * 0.95);
	float n_z = fbm2(v_world_pos.xy * 0.95);
	float rock_noise = n_x * w.x + n_y * w.y + n_z * w.z;

	float wave_y = v_world_pos.y + rock_noise * 1.45;
	float strata_band = sin(wave_y * strata_scale * PI) * 0.5 + 0.5;
	float strata_step = smoothstep(0.28, 0.72, strata_band * 0.65 + rock_noise * 0.45);
	vec3 col = mix(rock_strata_color.rgb, rock_base_color.rgb, strata_step);

	// Lodo escuro e algas mortas nas faces superiores
	float top_mask = smoothstep(0.25, 0.80, v_world_nrm.y);
	float silt_patch = smoothstep(0.45, 0.78, rock_noise) * top_mask;
	col = mix(col, bio_moss_color.rgb, silt_patch * 0.45);

	// Relevo tátil de basalto úmido sob a luz do holofote
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	float dhdx = dFdx(rock_noise);
	float dhdy = dFdy(rock_noise);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	if (abs(det) > 0.00001) {
		vec3 surf_grad = sign(det) * (dhdx * r1 + dhdy * r2);
		NORMAL = normalize(abs(det) * NORMAL - surf_grad * (0.35 * normal_strength));
	}

	float c1 = caustic_wave(v_world_pos.xz * 0.75, TIME);

	ALBEDO = col;
	ROUGHNESS = clamp(0.86 - top_mask * 0.22 + (1.0 - rock_noise) * 0.12, 0.42, 0.96);
	METALLIC = 0.03;
	SPECULAR = 0.38;
	EMISSION = caustic_color.rgb * c1 * top_mask * caustic_strength + bio_moss_color.rgb * silt_patch * bio_emission;
}
