shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_opaque, diffuse_lambert, specular_schlick_ggx;

// Superficie real do oceano Low-Poly Suspense Arcade:
// - Vista de cima: ondas facetadas escuras com espuma sutil nas cristas
// - Vista de baixo (submerso): janela de luz lunar/fria filtrando pela agua ondulante

uniform vec4 surface_deep_color : source_color = vec4(0.03, 0.11, 0.15, 0.88);
uniform vec4 surface_crest_color : source_color = vec4(0.16, 0.34, 0.38, 0.92);
uniform vec4 underside_color : source_color = vec4(0.18, 0.44, 0.48, 0.62);
uniform float wave_height : hint_range(0.0, 3.0) = 0.85;
uniform float wave_speed : hint_range(0.1, 4.0) = 1.05;

varying float v_wave;
varying vec3 v_world_pos;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	float w1 = sin(wp.x * 0.055 + t * 1.1) * cos(wp.z * 0.048 - t * 0.85);
	float w2 = sin((wp.x + wp.z) * 0.095 - t * 1.45) * 0.45;
	float h = (w1 + w2) * wave_height;
	VERTEX.y += h;
	v_wave = clamp((h / max(wave_height, 0.01)) * 0.5 + 0.5, 0.0, 1.0);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Normal facetada low-poly via derivadas de tela
	vec3 face_n = normalize(cross(dFdx(v_world_pos), dFdy(v_world_pos)));
	float fres = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.5);

	if (FRONT_FACING) {
		// Olhando DE CIMA para o mar
		vec3 col = mix(surface_deep_color.rgb, surface_crest_color.rgb, smoothstep(0.45, 0.92, v_wave));
		col += vec3(0.06, 0.14, 0.16) * fres;
		ALBEDO = col;
		ALPHA = mix(surface_deep_color.a, 0.96, fres);
		ROUGHNESS = 0.28;
		METALLIC = 0.12;
		EMISSION = surface_crest_color.rgb * (v_wave * 0.08 + fres * 0.10);
	} else {
		// Olhando DE BAIXO (submerso olhando para a superficie acima)
		float ripple = 0.65 + 0.35 * sin(v_world_pos.x * 0.12 + TIME * 1.6) * cos(v_world_pos.z * 0.12 - TIME * 1.3);
		vec3 col = mix(surface_deep_color.rgb * 1.2, underside_color.rgb, clamp(v_wave * 0.65 + (1.0 - fres) * 0.45, 0.0, 1.0));
		ALBEDO = col;
		ALPHA = mix(0.50, 0.88, fres);
		ROUGHNESS = 0.35;
		METALLIC = 0.05;
		EMISSION = underside_color.rgb * (0.28 * ripple + (1.0 - fres) * 0.22);
	}
}
