shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform vec4 dorsal_color : source_color = vec4(0.16, 0.20, 0.18, 1.0);
uniform vec4 ventral_color : source_color = vec4(0.42, 0.39, 0.36, 1.0);
uniform vec4 spot_color : source_color = vec4(0.07, 0.09, 0.08, 1.0);
uniform float scale_freq : hint_range(2.0, 40.0) = 14.0;
uniform float skin_roughness : hint_range(0.15, 0.95) = 0.46;
uniform float normal_strength : hint_range(0.0, 0.5) = 0.16;

varying vec3 v_obj_pos;
varying vec3 v_obj_nrm;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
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

void vertex() {
	v_obj_pos = VERTEX;
	v_obj_nrm = NORMAL;
}

void fragment() {
	vec3 n_obj = normalize(v_obj_nrm);
	vec3 w = pow(abs(n_obj), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);

	float cell_x = vnoise2(v_obj_pos.zy * scale_freq);
	float cell_y = vnoise2(v_obj_pos.xz * scale_freq);
	float cell_z = vnoise2(v_obj_pos.xy * scale_freq);
	float pat = cell_x * w.x + cell_y * w.y + cell_z * w.z;

	float macro_x = vnoise2(v_obj_pos.zy * (scale_freq * 0.25));
	float macro_z = vnoise2(v_obj_pos.xy * (scale_freq * 0.25));
	float mottle = macro_x * w.x + cell_y * w.y + macro_z * w.z;

	float ventral_t = smoothstep(0.15, -0.55, n_obj.y);
	vec3 base = mix(dorsal_color.rgb, ventral_color.rgb, ventral_t);
	float spot_mask = smoothstep(0.56, 0.78, mottle) * (1.0 - ventral_t * 0.7);
	vec3 col = mix(base, spot_color.rgb, spot_mask * 0.75);
	col *= 0.90 + pat * 0.20;

	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	float dhdx = dFdx(pat);
	float dhdy = dFdy(pat);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	if (abs(det) > 0.00001) {
		vec3 surf_grad = sign(det) * (dhdx * r1 + dhdy * r2);
		NORMAL = normalize(abs(det) * NORMAL - surf_grad * (0.25 * normal_strength));
	}

	ALBEDO = col;
	ROUGHNESS = clamp(skin_roughness + (1.0 - pat) * 0.14, 0.20, 0.92);
	METALLIC = 0.02;
	SPECULAR = 0.45;
	EMISSION = vec3(0.0);
}
