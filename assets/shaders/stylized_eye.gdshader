shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

group_uniforms IrisAndPupil;
uniform vec4 sclera_color : source_color = vec4(0.95, 0.96, 0.98, 1.0);
uniform vec4 sclera_shadow_color : source_color = vec4(0.68, 0.74, 0.84, 1.0);
uniform vec4 iris_outer_color : source_color = vec4(0.08, 0.34, 0.44, 1.0);
uniform vec4 iris_inner_color : source_color = vec4(0.24, 0.72, 0.76, 1.0);
uniform vec4 limbal_ring_color : source_color = vec4(0.03, 0.11, 0.16, 1.0);
uniform vec4 pupil_color : source_color = vec4(0.015, 0.02, 0.03, 1.0);
uniform float iris_radius : hint_range(0.12, 0.65) = 0.34;
uniform float pupil_radius : hint_range(0.05, 0.45) = 0.18;
uniform float limbal_width : hint_range(0.01, 0.15) = 0.045;
uniform float iris_fiber_strength : hint_range(0.0, 1.0) = 0.38;
uniform float parallax_depth : hint_range(0.0, 0.25) = 0.055;
uniform float iris_emission : hint_range(0.0, 1.5) = 0.18;

group_uniforms GazeAndAnimation;
uniform vec2 look_offset = vec2(0.0, 0.0);
uniform float auto_saccade_strength : hint_range(0.0, 0.12) = 0.035;
uniform float pupil_pulse_strength : hint_range(0.0, 0.25) = 0.06;
uniform vec4 eyelid_color : source_color = vec4(0.84, 0.63, 0.53, 1.0);
uniform float blink_override : hint_range(0.0, 1.0) = 0.0;
uniform float auto_blink_interval : hint_range(0.0, 12.0) = 4.2;

group_uniforms SurfaceFinish;
uniform float cornea_roughness : hint_range(0.01, 0.5) = 0.06;
uniform float catchlight_strength : hint_range(0.0, 2.0) = 0.85;

varying float v_node_seed;

void vertex() {
	v_node_seed = fract(sin(dot(NODE_POSITION_WORLD.xz, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	// UV esferica (Blender Z-up): polo superior UV.y=0, equador frontal em UV=(0.25, 0.5)
	float theta = UV.y * PI;
	float phi = UV.x * TAU;
	float eye_forward = sin(theta) * sin(phi);
	float front_mask = smoothstep(-0.05, 0.20, eye_forward);

	// X horizontal do olho, Y vertical real (+1 topo, -1 base)
	vec2 eye_xy = vec2(-sin(theta) * cos(phi), cos(theta));

	// Micro-movimentos naturais de olhar dessincronizados por instancia
	float t = TIME + v_node_seed * 19.7;
	float sac_x = sin(t * 0.85) * 0.6 + sin(t * 2.35) * 0.4;
	float sac_y = cos(t * 0.68) * 0.6 + sin(t * 1.92) * 0.4;
	vec2 gaze = look_offset + vec2(sac_x, sac_y * 0.55) * auto_saccade_strength;

	// Paralaxe sutil da cornea para dar profundidade interna ao olhar de lado
	vec2 view_tangent = vec2(dot(VIEW, TANGENT), dot(VIEW, BINORMAL));
	vec2 iris_xy = (eye_xy - gaze) + view_tangent * parallax_depth * front_mask;

	float r = length(iris_xy);
	float angle = atan(iris_xy.y, iris_xy.x);

	// Dilatacao sutil da pupila
	float cur_pupil = pupil_radius * (1.0 + sin(t * 1.4) * pupil_pulse_strength);

	// Mascaras suaves (anti-aliasing limpo)
	float iris_mask = (1.0 - smoothstep(iris_radius - 0.012, iris_radius + 0.012, r)) * front_mask;
	float pupil_mask = (1.0 - smoothstep(cur_pupil - 0.010, cur_pupil + 0.010, r)) * iris_mask;

	// Fibras radiais e gradiente da iris
	float radial_t = clamp((r - cur_pupil) / max(iris_radius - cur_pupil, 0.001), 0.0, 1.0);
	float fibers = 0.5 + 0.5 * sin(angle * 22.0 + sin(angle * 7.0) * 1.6);
	vec3 iris_rgb = mix(iris_inner_color.rgb, iris_outer_color.rgb, pow(radial_t, 0.8));
	iris_rgb *= mix(1.0 - iris_fiber_strength * 0.45, 1.0 + iris_fiber_strength * 0.35, fibers);

	// Anel limbal escuro na borda da iris
	float limbal_t = smoothstep(iris_radius - limbal_width, iris_radius, r);
	iris_rgb = mix(iris_rgb, limbal_ring_color.rgb, limbal_t * 0.88);

	// Sombreado ambiente suave nas bordas da esclera e parte superior (sombra da palpebra)
	float edge_ao = smoothstep(0.65, -0.25, eye_forward);
	float upper_lid_ao = smoothstep(0.20, 0.78, eye_xy.y);
	vec3 sclera_rgb = mix(sclera_color.rgb, sclera_shadow_color.rgb, clamp(edge_ao * 0.48 + upper_lid_ao * 0.35, 0.0, 1.0));

	vec3 eye_rgb = mix(sclera_rgb, iris_rgb, iris_mask);
	eye_rgb = mix(eye_rgb, pupil_color.rgb, pupil_mask);

	// Catchlight estilizado duplo (brilho umido vivo mesmo no escuro)
	float hl1 = 1.0 - smoothstep(0.032, 0.052, length(iris_xy - vec2(-0.11, 0.12)));
	float hl2 = 1.0 - smoothstep(0.016, 0.030, length(iris_xy - vec2(0.09, -0.09)));
	float catchlight = clamp(hl1 + hl2 * 0.6, 0.0, 1.0) * front_mask * catchlight_strength;

	// Piscada procedural suave fechando verticalmente de cima e de baixo
	float auto_blink = 0.0;
	if (auto_blink_interval > 0.25) {
		float phase = mod(t, auto_blink_interval);
		float blink_dur = 0.16;
		float start_t = auto_blink_interval - blink_dur;
		if (phase > start_t) {
			auto_blink = sin(((phase - start_t) / blink_dur) * PI);
		}
	}
	float blink = clamp(max(blink_override, auto_blink), 0.0, 1.0);
	float lid_edge = mix(1.05, -0.05, blink);
	float lid_mask = smoothstep(lid_edge - 0.035, lid_edge + 0.035, abs(eye_xy.y)) * step(0.001, blink);

	vec3 final_rgb = mix(eye_rgb + vec3(catchlight * 0.35), eyelid_color.rgb, lid_mask);
	ALBEDO = final_rgb;
	ROUGHNESS = mix(cornea_roughness, 0.86, lid_mask);
	SPECULAR = mix(0.85, 0.25, lid_mask);
	CLEARCOAT = mix(0.92, 0.0, lid_mask);
	CLEARCOAT_ROUGHNESS = 0.05;
	EMISSION = mix(iris_rgb * iris_mask * (1.0 - pupil_mask) * iris_emission + vec3(catchlight * 0.48), vec3(0.0), lid_mask);
}
