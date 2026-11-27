shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;

// Shader Low-Poly Suspense Semi-Horror Arcade:
// - Preserva facetas planas (flat-shaded) com contraste dramatico sob farois
// - Usa COLOR.rgb como albedo facetado misturado por bioma e COLOR.a como mascara emissiva
// - Escurece paredes ingremes e adiciona leve brilho de contorno abissal

uniform float roughness_base : hint_range(0.2, 1.0) = 0.90;
uniform float slope_darken : hint_range(0.0, 0.65) = 0.28;
uniform float rim_strength : hint_range(0.0, 0.5) = 0.12;
uniform vec4 rim_tint : source_color = vec4(0.14, 0.38, 0.42, 1.0);
uniform float emissive_boost : hint_range(0.0, 4.0) = 1.65;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec4 v_vert_color;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_vert_color = COLOR;
}

void fragment() {
	// Normal geometrica plana garantida para estetica low-poly facetada
	vec3 flat_n = normalize(v_world_normal);
	float up_factor = clamp(abs(flat_n.y), 0.0, 1.0);

	// Estratificacao sutil por profundidade/altura em degraus (arcade suspense)
	float strata = sin(v_world_pos.y * 0.65) * 0.055;
	float slope_shade = mix(1.0 - slope_darken, 1.0 + 0.06, up_factor);

	vec3 base_col = v_vert_color.rgb * (slope_shade + strata);

	// Silhueta sutil em angulo rasante para destacar formas no escuro
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim = pow(1.0 - ndotv, 3.0) * rim_strength;

	ALBEDO = clamp(base_col, vec3(0.01), vec3(1.0));
	ROUGHNESS = mix(roughness_base, 0.62, clamp(v_vert_color.a, 0.0, 1.0));
	METALLIC = 0.06;

	// Emissivo pulsante para veios bioluminescentes / fissuras vulcanicas
	float emit_mask = clamp(v_vert_color.a, 0.0, 1.0);
	float pulse = 0.85 + 0.15 * sin(TIME * 1.9 + v_world_pos.x * 0.09 + v_world_pos.z * 0.09);
	EMISSION = v_vert_color.rgb * emit_mask * emissive_boost * pulse + rim_tint.rgb * rim;
}
