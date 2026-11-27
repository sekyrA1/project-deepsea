class_name BiomeCreature3D
extends SeaCreature3D
## Criatura abissal especializada por bioma (Low-Poly Suspense Semi-Horror Arcade).
## Gera silhuetas 3D low-poly articuladas distintas por arquetipo e adiciona habilidades de combate
## tematicas (Emboscada, Teleporte do Vazio, Pulso Criogenico, Choque EMP, Nuvem de Esporos).

enum BiomeArchetype {
	RUST_CRAWLER,
	FROST_JELLY,
	CRYSTAL_ANGLER,
	ACID_LEECH,
	SPORE_DRIFTER,
	VOLT_EEL,
	MAGMA_SERPENT,
	BONE_STALKER,
	VOID_WATCHER,
}

@export var archetype: BiomeArchetype = BiomeArchetype.RUST_CRAWLER
@export var primary_color: Color = Color(0.28, 0.20, 0.16, 1.0)
@export var secondary_color: Color = Color(0.14, 0.11, 0.10, 1.0)
@export var glow_color: Color = Color(1.0, 0.62, 0.18, 1.0)
@export var glow_energy: float = 2.6
@export var visual_scale: float = 1.0

var _anim_time: float = 0.0
var _special_cooldown_until: float = 0.0
var _lunge_until: float = 0.0
var _tail_segments: Array[Node3D] = []
var _orbit_rings: Array[Node3D] = []
var _lure_light: OmniLight3D = null
var _jaw_node: Node3D = null


func _ready() -> void:
	super._ready()
	add_to_group(&"biome_creatures")
	_anim_time = randf() * TAU
	if visual_root == null:
		visual_root = get_node_or_null("VisualRoot") as Node3D
	if visual_root != null:
		_build_archetype_mesh()


func _process(delta: float) -> void:
	if _is_defeated:
		return
	_anim_time += delta * (2.6 if current_state == AIState.PATROL else 5.2)
	_animate_procedural_parts(delta)


func _physics_process(delta: float) -> void:
	if _is_defeated or definition == null:
		return
	var now: float = Time.get_ticks_msec() * 0.001
	if _is_authoritative() and current_state == AIState.CHASE and now >= _special_cooldown_until:
		_run_biome_chase_ability(now)
	super._physics_process(delta)
	# Boost de velocidade durante emboscada do Peixe-Lanterna
	if _is_authoritative() and now < _lunge_until:
		var fwd: Vector3 = -global_basis.z
		apply_central_force(fwd * mass * 22.0)


func _run_biome_chase_ability(now: float) -> void:
	var target: Node3D = _find_nearest_swimmer()
	if target == null:
		target = _find_nearest_craft()
	if target == null:
		return
	var dist: float = global_position.distance_to(target.global_position)

	match archetype:
		BiomeArchetype.CRYSTAL_ANGLER:
			if dist > 3.5 and dist < 13.5:
				_lunge_until = now + 0.65
				_special_cooldown_until = now + 3.8
				_play_preset_sfx(&"creature_chirp")
		BiomeArchetype.VOID_WATCHER:
			if dist > 6.5 and dist < 24.0:
				var dir: Vector3 = (target.global_position - global_position).normalized()
				var side: Vector3 = dir.cross(Vector3.UP).normalized()
				if side.length_squared() < 0.01:
					side = Vector3.RIGHT
				var blink_pos: Vector3 = global_position + dir * minf(7.5, dist - 3.2) + side * randf_range(-2.2, 2.2)
				global_position = blink_pos
				linear_velocity *= 0.2
				_special_cooldown_until = now + 4.4
				_play_preset_sfx(&"creature_pop")
		BiomeArchetype.VOLT_EEL:
			if dist > 3.0 and dist < 11.0:
				var dash_dir: Vector3 = (target.global_position - global_position).normalized()
				apply_central_impulse(dash_dir * mass * 9.5)
				_special_cooldown_until = now + 3.2
		BiomeArchetype.SPORE_DRIFTER:
			if dist < 6.2:
				_special_cooldown_until = now + 4.2
				if hurt_particles != null:
					hurt_particles.restart()
					hurt_particles.emitting = true
				if target.has_method(&"apply_external_jolt"):
					var push: Vector3 = (target.global_position - global_position).normalized()
					target.call(&"apply_external_jolt", push * 5.2, 0.32, false)
		_:
			pass


func _try_bite_player(player: Node3D, now: float) -> void:
	var prev_next: float = _next_attack_sec
	super._try_bite_player(player, now)
	if _next_attack_sec <= prev_next:
		return
	# Efeitos tematicos adicionais no contato bem-sucedido
	match archetype:
		BiomeArchetype.FROST_JELLY:
			if player.has_method(&"drain_oxygen"):
				player.call(&"drain_oxygen", 8.0)
			elif "current_oxygen" in player:
				player.set(&"current_oxygen", maxf(5.0, float(player.get(&"current_oxygen")) - 8.0))
		BiomeArchetype.ACID_LEECH:
			if hurt_particles != null:
				hurt_particles.restart()
				hurt_particles.emitting = true
		BiomeArchetype.VOLT_EEL:
			if player.has_method(&"apply_external_jolt"):
				player.call(&"apply_external_jolt", Vector3.UP * 3.5, 0.38, true)
		_:
			pass


func _make_mat(col: Color, rough: float = 0.78, metal: float = 0.12, emissive: bool = false, e_energy: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if emissive:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = e_energy
	return m


func _build_archetype_mesh() -> void:
	var existing: Node = visual_root.get_node_or_null("ProceduralBody")
	if existing != null:
		existing.queue_free()

	var body := Node3D.new()
	body.name = "ProceduralBody"
	body.scale = Vector3.ONE * visual_scale
	visual_root.add_child(body)

	var mat_main: StandardMaterial3D = _make_mat(primary_color, 0.72, 0.15)
	var mat_sec: StandardMaterial3D = _make_mat(secondary_color, 0.82, 0.25)
	var mat_glow: StandardMaterial3D = _make_mat(glow_color, 0.22, 0.0, true, glow_energy)

	_tail_segments.clear()
	_orbit_rings.clear()
	_jaw_node = null

	match archetype:
		BiomeArchetype.RUST_CRAWLER:
			_build_rust_crawler(body, mat_main, mat_sec, mat_glow)
		BiomeArchetype.FROST_JELLY:
			_build_frost_jelly(body, mat_main, mat_sec, mat_glow)
		BiomeArchetype.CRYSTAL_ANGLER:
			_build_crystal_angler(body, mat_main, mat_sec, mat_glow)
		BiomeArchetype.ACID_LEECH:
			_build_segmented_serpent(body, mat_main, mat_sec, mat_glow, 6, 0.34, 0.52, true)
		BiomeArchetype.SPORE_DRIFTER:
			_build_spore_drifter(body, mat_main, mat_sec, mat_glow)
		BiomeArchetype.VOLT_EEL:
			_build_segmented_serpent(body, mat_main, mat_sec, mat_glow, 8, 0.28, 0.56, false)
		BiomeArchetype.MAGMA_SERPENT:
			_build_segmented_serpent(body, mat_main, mat_sec, mat_glow, 7, 0.44, 0.68, true)
		BiomeArchetype.BONE_STALKER:
			_build_bone_stalker(body, mat_main, mat_sec, mat_glow)
		BiomeArchetype.VOID_WATCHER:
			_build_void_watcher(body, mat_main, mat_sec, mat_glow)

	_lure_light = OmniLight3D.new()
	_lure_light.light_color = glow_color
	_lure_light.light_energy = 1.6
	_lure_light.omni_range = 7.5
	_lure_light.position = Vector3(0.0, 0.2, -0.6)
	body.add_child(_lure_light)


func _build_rust_crawler(body: Node3D, mat_main: Material, mat_sec: Material, mat_glow: Material) -> void:
	# Carapaca blindada de sucata + visor luminoso + 2 pincas serrilhadas
	var hull := MeshInstance3D.new()
	var hull_m := BoxMesh.new()
	hull_m.size = Vector3(1.15, 0.62, 1.35)
	hull.mesh = hull_m
	hull.material_override = mat_main
	body.add_child(hull)

	var plate := MeshInstance3D.new()
	var plate_m := PrismMesh.new()
	plate_m.size = Vector3(1.05, 0.42, 1.1)
	plate.mesh = plate_m
	plate.material_override = mat_sec
	plate.position = Vector3(0.0, 0.48, 0.05)
	body.add_child(plate)

	var visor := MeshInstance3D.new()
	var visor_m := BoxMesh.new()
	visor_m.size = Vector3(0.76, 0.18, 0.14)
	visor.mesh = visor_m
	visor.material_override = mat_glow
	visor.position = Vector3(0.0, 0.08, -0.68)
	body.add_child(visor)

	for side: float in [-1.0, 1.0]:
		var claw := MeshInstance3D.new()
		var claw_m := CylinderMesh.new()
		claw_m.top_radius = 0.06
		claw_m.bottom_radius = 0.20
		claw_m.height = 0.95
		claw_m.radial_segments = 5
		claw.mesh = claw_m
		claw.material_override = mat_sec
		claw.position = Vector3(side * 0.72, -0.08, -0.82)
		claw.rotation_degrees = Vector3(-82.0, side * 18.0, 0.0)
		body.add_child(claw)
		_tail_segments.append(claw)


func _build_frost_jelly(body: Node3D, mat_main: Material, mat_sec: Material, mat_glow: Material) -> void:
	var bell := MeshInstance3D.new()
	var bell_m := CylinderMesh.new()
	bell_m.top_radius = 0.18
	bell_m.bottom_radius = 0.92
	bell_m.height = 0.88
	bell_m.radial_segments = 7
	bell.mesh = bell_m
	bell.material_override = mat_main
	bell.position = Vector3(0.0, 0.32, 0.0)
	body.add_child(bell)

	var core := MeshInstance3D.new()
	var core_m := SphereMesh.new()
	core_m.radius = 0.34
	core_m.height = 0.68
	core_m.radial_segments = 6
	core_m.rings = 3
	core.mesh = core_m
	core.material_override = mat_glow
	core.position = Vector3(0.0, 0.08, 0.0)
	body.add_child(core)

	for i: int in range(5):
		var a: float = (float(i) / 5.0) * TAU
		var tent := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = 0.08
		tm.bottom_radius = 0.02
		tm.height = 1.45
		tm.radial_segments = 5
		tent.mesh = tm
		tent.material_override = mat_sec if i % 2 == 0 else mat_glow
		tent.position = Vector3(cos(a) * 0.45, -0.78, sin(a) * 0.45)
		body.add_child(tent)
		_tail_segments.append(tent)


func _build_crystal_angler(body: Node3D, mat_main: Material, mat_sec: Material, mat_glow: Material) -> void:
	var torso := MeshInstance3D.new()
	var torso_m := SphereMesh.new()
	torso_m.radius = 0.72
	torso_m.height = 1.35
	torso_m.radial_segments = 6
	torso_m.rings = 4
	torso.mesh = torso_m
	torso.material_override = mat_main
	torso.scale = Vector3(0.85, 0.95, 1.35)
	body.add_child(torso)

	# Mandibula inferior
	var jaw := MeshInstance3D.new()
	var jaw_m := BoxMesh.new()
	jaw_m.size = Vector3(0.88, 0.22, 0.78)
	jaw.mesh = jaw_m
	jaw.material_override = mat_sec
	jaw.position = Vector3(0.0, -0.34, -0.64)
	body.add_child(jaw)
	_jaw_node = jaw

	# Antena com lanterna bioluminescente na ponta
	var stalk := MeshInstance3D.new()
	var stalk_m := CylinderMesh.new()
	stalk_m.top_radius = 0.03
	stalk_m.bottom_radius = 0.05
	stalk_m.height = 1.15
	stalk_m.radial_segments = 5
	stalk.mesh = stalk_m
	stalk.material_override = mat_sec
	stalk.position = Vector3(0.0, 0.65, -0.68)
	stalk.rotation_degrees = Vector3(-52.0, 0.0, 0.0)
	body.add_child(stalk)

	var bulb := MeshInstance3D.new()
	var bulb_m := SphereMesh.new()
	bulb_m.radius = 0.20
	bulb_m.height = 0.40
	bulb_m.radial_segments = 6
	bulb_m.rings = 3
	bulb.mesh = bulb_m
	bulb.material_override = mat_glow
	bulb.position = Vector3(0.0, 0.88, -1.28)
	body.add_child(bulb)
	_tail_segments.append(bulb)

	for side: float in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.11
		em.height = 0.22
		em.radial_segments = 5
		em.rings = 3
		eye.mesh = em
		eye.material_override = mat_glow
		eye.position = Vector3(side * 0.42, 0.18, -0.72)
		body.add_child(eye)


func _build_segmented_serpent(
	body: Node3D,
	mat_main: Material,
	mat_sec: Material,
	mat_glow: Material,
	seg_count: int,
	base_radius: float,
	seg_spacing: float,
	has_spines: bool
) -> void:
	# Cabeca
	var head := MeshInstance3D.new()
	var head_m := CylinderMesh.new()
	head_m.top_radius = base_radius * 0.45
	head_m.bottom_radius = base_radius * 1.15
	head_m.height = seg_spacing * 1.45
	head_m.radial_segments = 6
	head.mesh = head_m
	head.material_override = mat_main
	head.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	head.position = Vector3(0.0, 0.0, -seg_spacing * 0.6)
	body.add_child(head)

	for side: float in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var em := BoxMesh.new()
		em.size = Vector3(0.14, 0.12, 0.22)
		eye.mesh = em
		eye.material_override = mat_glow
		eye.position = Vector3(side * base_radius * 0.72, base_radius * 0.35, -seg_spacing * 0.85)
		body.add_child(eye)

	for i: int in range(seg_count):
		var frac: float = float(i) / float(maxi(1, seg_count - 1))
		var r: float = lerpf(base_radius, base_radius * 0.28, frac)
		var seg := Node3D.new()
		seg.position = Vector3(0.0, 0.0, float(i) * seg_spacing)
		body.add_child(seg)

		var mesh_i := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = r
		sm.height = r * 2.1
		sm.radial_segments = 6
		sm.rings = 3
		mesh_i.mesh = sm
		mesh_i.material_override = mat_main if i % 2 == 0 else mat_sec
		seg.add_child(mesh_i)

		if has_spines or i % 2 == 0:
			var spine := MeshInstance3D.new()
			var spm := CylinderMesh.new()
			spm.top_radius = 0.02
			spm.bottom_radius = r * 0.35
			spm.height = r * 1.45
			spm.radial_segments = 4
			spine.mesh = spm
			spine.material_override = mat_glow
			spine.position = Vector3(0.0, r * 0.95, 0.0)
			seg.add_child(spine)

		_tail_segments.append(seg)


func _build_spore_drifter(body: Node3D, mat_main: Material, mat_sec: Material, mat_glow: Material) -> void:
	# Chapeu de cogumelo-arraia gigante
	var cap := MeshInstance3D.new()
	var cap_m := CylinderMesh.new()
	cap_m.top_radius = 0.28
	cap_m.bottom_radius = 1.25
	cap_m.height = 0.62
	cap_m.radial_segments = 8
	cap.mesh = cap_m
	cap.material_override = mat_main
	cap.position = Vector3(0.0, 0.28, 0.0)
	body.add_child(cap)

	var gill := MeshInstance3D.new()
	var gill_m := CylinderMesh.new()
	gill_m.top_radius = 1.05
	gill_m.bottom_radius = 0.36
	gill_m.height = 0.38
	gill_m.radial_segments = 8
	gill.mesh = gill_m
	gill.material_override = mat_glow
	gill.position = Vector3(0.0, -0.14, 0.0)
	body.add_child(gill)

	for i: int in range(3):
		var ex: float = (float(i) - 1.0) * 0.32
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.11
		em.height = 0.22
		em.radial_segments = 5
		em.rings = 3
		eye.mesh = em
		eye.material_override = mat_sec
		eye.position = Vector3(ex, 0.12, -0.95)
		body.add_child(eye)

	for i: int in range(4):
		var a: float = (float(i) / 4.0) * TAU + 0.4
		var fil := MeshInstance3D.new()
		var fm := CylinderMesh.new()
		fm.top_radius = 0.07
		fm.bottom_radius = 0.02
		fm.height = 1.15
		fm.radial_segments = 5
		fil.mesh = fm
		fil.material_override = mat_sec
		fil.position = Vector3(cos(a) * 0.55, -0.72, sin(a) * 0.55)
		body.add_child(fil)
		_tail_segments.append(fil)


func _build_bone_stalker(body: Node3D, mat_main: Material, mat_sec: Material, mat_glow: Material) -> void:
	# Cranio osseo afiado + costelas expostas + cauda serrilhada
	var skull := MeshInstance3D.new()
	var sk_m := PrismMesh.new()
	sk_m.size = Vector3(0.92, 0.72, 1.45)
	skull.mesh = sk_m
	skull.material_override = mat_main
	skull.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	skull.position = Vector3(0.0, 0.06, -0.65)
	body.add_child(skull)

	for side: float in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.12
		em.height = 0.24
		em.radial_segments = 5
		em.rings = 3
		eye.mesh = em
		eye.material_override = mat_glow
		eye.position = Vector3(side * 0.34, 0.14, -0.82)
		body.add_child(eye)

	# Costelas ao longo da espinha
	for i: int in range(4):
		var rib_root := Node3D.new()
		rib_root.position = Vector3(0.0, 0.0, float(i) * 0.58)
		body.add_child(rib_root)

		var spine := MeshInstance3D.new()
		var sp_m := BoxMesh.new()
		sp_m.size = Vector3(0.24, 0.26, 0.52)
		spine.mesh = sp_m
		spine.material_override = mat_sec
		rib_root.add_child(spine)

		var rib := MeshInstance3D.new()
		var r_m := TorusMesh.new()
		r_m.inner_radius = 0.36 - float(i) * 0.05
		r_m.outer_radius = 0.46 - float(i) * 0.05
		r_m.rings = 8
		r_m.ring_segments = 5
		rib.mesh = r_m
		rib.material_override = mat_main
		rib.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		rib_root.add_child(rib)
		_tail_segments.append(rib_root)


func _build_void_watcher(body: Node3D, mat_main: Material, mat_sec: Material, mat_glow: Material) -> void:
	# Monolito octaedrico de obsidiana + 2 aneis runicos rotativos + olho dourado central
	var core := MeshInstance3D.new()
	var core_m := SphereMesh.new()
	core_m.radius = 0.68
	core_m.height = 1.65
	core_m.radial_segments = 4
	core_m.rings = 2
	core.mesh = core_m
	core.material_override = mat_main
	body.add_child(core)

	var eye := MeshInstance3D.new()
	var eye_m := SphereMesh.new()
	eye_m.radius = 0.26
	eye_m.height = 0.52
	eye_m.radial_segments = 6
	eye_m.rings = 4
	eye.mesh = eye_m
	eye.material_override = mat_glow
	eye.position = Vector3(0.0, 0.0, -0.58)
	body.add_child(eye)

	for r_idx: int in range(2):
		var ring_holder := Node3D.new()
		body.add_child(ring_holder)
		var ring := MeshInstance3D.new()
		var rm := TorusMesh.new()
		rm.inner_radius = 0.96 + float(r_idx) * 0.34
		rm.outer_radius = 1.08 + float(r_idx) * 0.34
		rm.rings = 10
		rm.ring_segments = 5
		ring.mesh = rm
		ring.material_override = mat_glow if r_idx == 0 else mat_sec
		ring.rotation_degrees = Vector3(45.0 if r_idx == 0 else -45.0, 0.0, 30.0 * float(r_idx))
		ring_holder.add_child(ring)
		_orbit_rings.append(ring_holder)


func _animate_procedural_parts(delta: float) -> void:
	for i: int in range(_tail_segments.size()):
		var seg: Node3D = _tail_segments[i]
		if not is_instance_valid(seg):
			continue
		var phase: float = _anim_time - float(i) * 0.65
		if archetype == BiomeArchetype.FROST_JELLY or archetype == BiomeArchetype.SPORE_DRIFTER:
			seg.rotation.z = sin(phase) * 0.22
			seg.rotation.x = cos(phase * 0.8) * 0.16
		elif archetype == BiomeArchetype.RUST_CRAWLER:
			seg.rotation.y = (0.32 if i == 0 else -0.32) + sin(phase * 1.4) * 0.20
		else:
			seg.position.x = sin(phase) * (0.10 + float(i) * 0.05)
			seg.rotation.y = cos(phase) * 0.18

	for j: int in range(_orbit_rings.size()):
		var r: Node3D = _orbit_rings[j]
		if is_instance_valid(r):
			var spd: float = 1.4 if j == 0 else -1.05
			r.rotate_y(delta * spd)
			r.rotate_x(delta * spd * 0.65)

	if _jaw_node != null and is_instance_valid(_jaw_node):
		_jaw_node.rotation.x = 0.18 + sin(_anim_time * 1.6) * 0.22

	if _lure_light != null and is_instance_valid(_lure_light):
		_lure_light.light_energy = 1.4 + sin(_anim_time * 1.8) * 0.55
