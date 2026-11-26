shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(0.14, 0.16, 0.155, 1.0);
uniform vec4 seam_color : source_color = vec4(0.045, 0.04, 0.035, 1.0);
uniform vec4 wear_color : source_color = vec4(0.32, 0.18, 0.09, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.28, 0.44, 0.58, 1.0);
uniform float panel_scale : hint_range(0.5, 6.0) = 1.45;
uniform float seam_width : hint_range(0.005, 0.08) = 0.025;
uniform float panel_contrast : hint_range(0.0, 0.35) = 0.16;
uniform float wear_amount : hint_range(0.0, 1.0) = 0.48;
uniform float grime_strength : hint_range(0.0, 1.0) = 0.55;
uniform float normal_strength : hint_range(0.0, 0.6) = 0.18;
uniform float metal_metallic : hint_range(0.0, 0.95) = 0.48;
uniform float metal_roughness : hint_range(0.15, 0.98) = 0.76;
uniform float shade_cutoff : hint_range(0.1, 0.9) = 0.46;
uniform float shade_softness : hint_range(0.01, 0.35) = 0.10;
uniform float shadow_floor : hint_range(0.05, 0.65) = 0.24;
uniform float specular_strength : hint_range(0.0, 1.0) = 0.35;
uniform float rim_strength : hint_range(0.0, 0.5) = 0.0;
uniform vec4 rim_color : source_color = vec4(0.32, 0.72, 0.88, 1.0);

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
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise2(p);
		p = p * 2.07 + vec2(13.7, 7.3);
		amp *= 0.5;
	}
	return v;
}

vec3 panel_pattern(vec2 p) {
	vec2 q = p * panel_scale;
	vec2 id = floor(q);
	vec2 f = fract(q);
	float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
	float seam = 1.0 - smoothstep(seam_width * 0.35, seam_width * 1.6, edge);
	float tile_var = hash21(id) - 0.5;

	// Rebites industriais ao longo das bordas internas dos painéis
	vec2 riv_grid = fract(q * 6.0) - 0.5;
	float near_border = smoothstep(0.18, 0.10, abs(edge - 0.09));
	float rivet = (1.0 - smoothstep(0.14, 0.24, length(riv_grid))) * near_border * (1.0 - seam);
	return vec3(seam, tile_var, rivet);
}

void vertex() {
	v_obj_pos = VERTEX;
	v_obj_nrm = NORMAL;
}

void fragment() {
	vec3 w = pow(abs(normalize(v_obj_nrm)), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);

	vec3 px = panel_pattern(v_obj_pos.zy);
	vec3 py = panel_pattern(v_obj_pos.xz);
	vec3 pz = panel_pattern(v_obj_pos.xy);
	float seam = px.x * w.x + py.x * w.y + pz.x * w.z;
	float tile_var = px.y * w.x + py.y * w.y + pz.y * w.z;
	float rivet = px.z * w.x + py.z * w.y + pz.z * w.z;

	// Sujeira, manchas de óleo e corrosão triplanar fBm
	float gx = fbm2(v_obj_pos.zy * 2.6 + vec2(3.1, 1.7));
	float gy = fbm2(v_obj_pos.xz * 2.6 + vec2(7.4, 2.9));
	float gz = fbm2(v_obj_pos.xy * 2.6 + vec2(1.2, 5.8));
	float grime = gx * w.x + gy * w.y + gz * w.z;

	float streak = fbm2(vec2(v_obj_pos.x + v_obj_pos.z, v_obj_pos.y * 0.45) * 3.8);
	float rust_mask = clamp(smoothstep(0.46, 0.78, grime * 0.72 + streak * 0.35 + seam * 0.45) * wear_amount, 0.0, 1.0);
	float oil_dark = smoothstep(0.32, 0.72, grime) * grime_strength;

	vec3 col = base_color.rgb * (1.0 + tile_var * panel_contrast);
	col = mix(col, col * 0.56, oil_dark * 0.65);
	col = mix(col, wear_color.rgb, rust_mask * 0.78);
	col = mix(col, seam_color.rgb, seam * 0.85);
	col = mix(col, base_color.rgb * 1.28, rivet * 0.45);

	// Micro-relevo procedural nas normais (costuras, rebites e rugosidade da chapa)
	float bump_h = (grime - 0.5) * 0.65 - seam * 0.8 + rivet * 0.7;
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	float dhdx = dFdx(bump_h);
	float dhdy = dFdy(bump_h);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	if (abs(det) > 0.00001) {
		vec3 surf_grad = sign(det) * (dhdx * r1 + dhdy * r2);
		NORMAL = normalize(abs(det) * NORMAL - surf_grad * (0.28 * normal_strength));
	}

	ALBEDO = col;
	METALLIC = clamp(metal_metallic * (1.0 - rust_mask * 0.75 - seam * 0.65) + rivet * 0.2, 0.02, 0.92);
	ROUGHNESS = clamp(metal_roughness + rust_mask * 0.20 + seam * 0.16 - oil_dark * 0.14 - tile_var * 0.05, 0.22, 0.96);
	SPECULAR = specular_strength;
	EMISSION = vec3(0.0);
}
