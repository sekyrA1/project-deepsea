shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, fog_disabled;

// Low-Cost Volumetric Light Shader (Projeto Delta — Low-Poly Suspense Semi-Horror Arcade)
// Zero raymarching, zero shadowmaps: usa Fresnel suave + gradiente axial + profundidade suave + poeira animada.

uniform vec4 beam_color : source_color = vec4(0.55, 0.88, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 4.0) = 0.42;
uniform float edge_softness : hint_range(0.5, 6.0) = 2.4;
uniform float length_falloff : hint_range(0.5, 4.0) = 1.65;
uniform float near_fade_start : hint_range(0.0, 4.0) = 0.25;
uniform float near_fade_end : hint_range(0.1, 8.0) = 1.65;
uniform float camera_fade_distance : hint_range(0.1, 10.0) = 1.8;
uniform float dust_strength : hint_range(0.0, 1.0) = 0.26;
uniform float dust_speed : hint_range(0.0, 4.0) = 0.45;
uniform float dust_scale : hint_range(0.5, 16.0) = 4.2;
uniform float depth_softness : hint_range(0.05, 8.0) = 1.8;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

varying float v_axial;
varying vec3 v_world_pos;

void vertex() {
	// UV.y = 0 na origem (lente/topo) -> 1 na extremidade distante do cone
	v_axial = UV.y;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// 1. Fresnel suave nas bordas do cone (elimina silhueta dura low-poly)
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge_mask = pow(clamp(ndotv, 0.0, 1.0), edge_softness);

	// 2. Gradiente axial: nasce suave perto da lente e dissolve ate 0 na ponta
	float start_fade = smoothstep(0.0, max(0.02, near_fade_start * 0.25), v_axial);
	float end_fade = pow(clamp(1.0 - v_axial, 0.0, 1.0), length_falloff);
	float axial_mask = start_fade * end_fade;

	// 3. Camera-near fade para nao ofuscar a visao em primeira pessoa
	float cam_dist = length(VERTEX);
	float cam_fade = smoothstep(0.15, max(0.25, camera_fade_distance), cam_dist);

	// 4. Soft intersection com geometria/terreno via depth buffer
	float raw_depth = texture(depth_texture, SCREEN_UV).r;
	vec4 upos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	float scene_z = -upos.z / max(0.0001, upos.w);
	float frag_z = -VERTEX.z;
	float depth_diff = max(0.0, scene_z - frag_z);
	float soft_depth = clamp(depth_diff / max(0.05, depth_softness), 0.0, 1.0);

	// 5. Poeira / plancton subaquatico barato (2 ondas trigonometricas sem textura)
	float t = TIME * dust_speed;
	float w1 = sin(v_world_pos.x * dust_scale * 0.35 + v_world_pos.y * dust_scale * 0.55 - t * 1.4);
	float w2 = cos(v_world_pos.z * dust_scale * 0.42 - v_world_pos.y * dust_scale * 0.30 + t * 0.9);
	float dust = 1.0 - dust_strength * 0.5 + (w1 * w2) * dust_strength * 0.5;

	float alpha = edge_mask * axial_mask * cam_fade * soft_depth * dust * intensity * beam_color.a;
	// Suporta instance color em MultiMeshInstance3D (god-rays)
	vec3 final_col = beam_color.rgb * COLOR.rgb;
	ALBEDO = final_col * alpha;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
