class_name ActiveArtifact3D
extends RigidBody3D
## Artefato Raro Ativo Low-Poly Suspense Semi-Horror Arcade:
## Combina alto valor no BunkerVendor3D com efeitos fisicos/sobrevivencia ao vivo:
## - ABYSSAL_CROWN (0): Regenera O2 para jogadores EVA proximos (<=7.5m), mas atrai criaturas (<=36m).
## - TESLA_CUBE (1): Injeta vapor/energia no submarino proximo (<=13m) com pulso eletrico.
## - CURSED_ANCHOR (2): Massa extrema (18kg, gravidade 2.4x), puxa o submarino para baixo se a bordo (<=9.5m).
## - KRAKEN_BELL (3): Ativar na mao (ou ring_kraken_bell) atordoa criaturas em 15m (apply_status_pin(2.4)).
## - MAGMA_CAULDRON (4): Gera vapor no submarino (<=11m), queima o portador se nao for resfriado com agua.
## - ADMIRAL_COMPASS (5): Agulha 3D fisica aponta continuamente para o tesouro/bau/cofre/pilar mais proximo.

signal artifact_triggered(artifact: ActiveArtifact3D, detail: String)

enum ArtifactType {
	ABYSSAL_CROWN = 0,
	TESLA_CUBE = 1,
	CURSED_ANCHOR = 2,
	KRAKEN_BELL = 3,
	MAGMA_CAULDRON = 4,
	ADMIRAL_COMPASS = 5,
}

@export var artifact_type: ArtifactType = ArtifactType.ABYSSAL_CROWN
@export var effect_tick_sec: float = 0.25

var cooled_remaining: float = 0.0
var bell_cooldown_remaining: float = 0.0

var _tick_accum: float = 0.0
var _burn_accum: float = 0.0
var _pulse_time: float = 0.0
var _grabbable: Grabbable3D = null
var _accent_light: OmniLight3D = null
var _sfx: SpatialSoundEmitter3D = null
var _needle_pivot: Node3D = null
var _visual_root: Node3D = null


func _ready() -> void:
	add_to_group(&"active_artifacts")
	if artifact_type == ArtifactType.CURSED_ANCHOR:
		mass = 18.0
		gravity_scale = 2.4
	_grabbable = get_node_or_null("Grabbable3D") as Grabbable3D
	if _grabbable != null and not _grabbable.activated_in_hand.is_connected(_on_activated_in_hand):
		_grabbable.activated_in_hand.connect(_on_activated_in_hand)
	_build_artifact_visuals()


func _process(delta: float) -> void:
	_pulse_time += delta
	if bell_cooldown_remaining > 0.0:
		bell_cooldown_remaining = maxf(0.0, bell_cooldown_remaining - delta)
	if cooled_remaining > 0.0:
		cooled_remaining = maxf(0.0, cooled_remaining - delta)
		if cooled_remaining <= 0.0 and artifact_type == ArtifactType.MAGMA_CAULDRON and _accent_light != null:
			_accent_light.light_color = Color(1.0, 0.36, 0.12, 1.0)
			_accent_light.light_energy = 2.6

	if artifact_type == ArtifactType.TESLA_CUBE and _accent_light != null:
		var pulse_wave: float = absf(sin(_pulse_time * PI * 0.5))
		_accent_light.light_energy = 1.6 + 2.8 * pow(pulse_wave, 4.0)
	elif artifact_type == ArtifactType.ADMIRAL_COMPASS and _needle_pivot != null:
		var target: Node3D = get_nearest_treasure_target()
		if target != null and is_instance_valid(target):
			var to_target: Vector3 = target.global_position - _needle_pivot.global_position
			to_target.y = 0.0
			if to_target.length_squared() > 0.01:
				var desired_yaw: float = atan2(to_target.x, to_target.z)
				_needle_pivot.global_rotation = Vector3(0.0, desired_yaw, 0.0)
		else:
			_needle_pivot.rotate_y(delta * 1.4)

	_tick_accum += delta
	if _tick_accum >= effect_tick_sec:
		var dt_tick: float = _tick_accum
		_tick_accum = 0.0
		_run_periodic_effect(dt_tick)


func _physics_process(_delta: float) -> void:
	if artifact_type != ArtifactType.CURSED_ANCHOR or not is_inside_tree():
		return
	var crafts: Array[Node] = get_tree().get_nodes_in_group(&"craft_bodies")
	for c in crafts:
		if c is RigidBody3D and is_instance_valid(c):
			var craft_rb := c as RigidBody3D
			if craft_rb.global_position.distance_to(global_position) <= 9.5:
				craft_rb.apply_central_force(Vector3(0.0, -320.0, 0.0))


func _run_periodic_effect(dt: float) -> void:
	if not is_inside_tree():
		return
	match artifact_type:
		ArtifactType.ABYSSAL_CROWN:
			_tick_abyssal_crown(dt)
		ArtifactType.TESLA_CUBE:
			_inject_steam_to_nearby_craft(13.0, 3.5 * dt)
		ArtifactType.MAGMA_CAULDRON:
			_tick_magma_cauldron(dt)
		_:
			pass


func _tick_abyssal_crown(dt: float) -> void:
	var players: Array[Node] = get_tree().get_nodes_in_group(&"players")
	for p in players:
		if p is Node3D and is_instance_valid(p):
			var p3 := p as Node3D
			if p3.global_position.distance_to(global_position) <= 7.5:
				var vitals: PlayerVitals3D = _find_vitals(p)
				if vitals != null:
					vitals.current_oxygen = minf(vitals.max_oxygen, vitals.current_oxygen + 6.5 * dt)
					vitals.oxygen_changed.emit(vitals.current_oxygen, vitals.max_oxygen, vitals.get_oxygen_ratio())

	var creatures: Array[Node] = get_tree().get_nodes_in_group(&"sea_creatures")
	for cr in creatures:
		if cr is Node3D and is_instance_valid(cr):
			var c3 := cr as Node3D
			var dist: float = c3.global_position.distance_to(global_position)
			if dist > 2.5 and dist <= 36.0:
				var dir: Vector3 = (global_position - c3.global_position).normalized()
				if c3 is RigidBody3D:
					(c3 as RigidBody3D).apply_central_impulse(dir * (1.8 * dt))
				if "target_position" in c3:
					c3.set(&"target_position", global_position)


func _tick_magma_cauldron(dt: float) -> void:
	if cooled_remaining > 0.0:
		return
	_inject_steam_to_nearby_craft(11.0, 4.5 * dt)
	if _grabbable != null and _grabbable.current_holder != null and is_instance_valid(_grabbable.current_holder):
		_burn_accum += dt
		if _burn_accum >= 1.0:
			var burn_dmg: float = 3.0 * _burn_accum
			_burn_accum = 0.0
			var holder: Node = _grabbable.current_holder
			if holder.has_method(&"take_damage"):
				holder.call(&"take_damage", burn_dmg, "Calor do Núcleo Incandescente")
			else:
				var vitals: PlayerVitals3D = _find_vitals(holder)
				if vitals != null and vitals.has_method(&"take_damage"):
					vitals.call(&"take_damage", burn_dmg, "Calor do Núcleo Incandescente")
	else:
		_burn_accum = 0.0


func _inject_steam_to_nearby_craft(radius: float, amount: float) -> void:
	var crafts: Array[Node] = get_tree().get_nodes_in_group(&"craft_bodies")
	for c in crafts:
		if c is Node3D and is_instance_valid(c):
			var c3 := c as Node3D
			if c3.global_position.distance_to(global_position) <= radius:
				var container: ResourceContainerNode = _find_craft_energy_container(c3)
				if container != null and container.has_method(&"add_amount"):
					container.add_amount(amount)


func ring_kraken_bell(activator: Node = null) -> int:
	if bell_cooldown_remaining > 0.0 or not is_inside_tree():
		return 0
	bell_cooldown_remaining = 6.0
	if _sfx != null:
		_sfx.play_sfx()
	if _accent_light != null:
		_accent_light.light_energy = 7.5
		_accent_light.omni_range = 20.0

	var stunned: int = 0
	var creatures: Array[Node] = get_tree().get_nodes_in_group(&"sea_creatures")
	for cr in creatures:
		if cr is Node3D and is_instance_valid(cr):
			var c3 := cr as Node3D
			if c3.global_position.distance_to(global_position) <= 15.0:
				if c3.has_method(&"apply_status_pin"):
					c3.call(&"apply_status_pin", 2.4, global_position)
					stunned += 1
	artifact_triggered.emit(self, "kraken_bell_stun=%d actor=%s" % [stunned, str(activator)])
	return stunned


func apply_weapon_hit(hit_info: Dictionary) -> void:
	if artifact_type != ArtifactType.MAGMA_CAULDRON:
		return
	var cleans: bool = bool(hit_info.get("cleans_surfaces", false))
	var wid: String = str(hit_info.get("weapon_id", ""))
	if cleans or wid == "water_pistol":
		cooled_remaining = 15.0
		_burn_accum = 0.0
		if _accent_light != null:
			_accent_light.light_color = Color(0.32, 0.90, 1.0, 1.0)
			_accent_light.light_energy = 1.4
		if _sfx != null:
			_sfx.play_sfx()
		artifact_triggered.emit(self, "magma_cooled")


func get_nearest_treasure_target() -> Node3D:
	if not is_inside_tree():
		return null
	var best: Node3D = null
	var best_d2: float = INF
	for grp: StringName in [&"loot_chests", &"rare_relic_shrines", &"hull_vaults", &"void_pillars"]:
		var nodes: Array[Node] = get_tree().get_nodes_in_group(grp)
		for n in nodes:
			if not (n is Node3D) or not is_instance_valid(n):
				continue
			if _is_flag_true(n, &"is_opened") or _is_flag_true(n, &"is_claimed") or _is_flag_true(n, &"is_unlocked"):
				continue
			var n3 := n as Node3D
			var d2: float = n3.global_position.distance_squared_to(global_position)
			if d2 < best_d2:
				best_d2 = d2
				best = n3
	return best


func _is_flag_true(obj: Object, prop: StringName) -> bool:
	var val: Variant = obj.get(prop)
	return val is bool and val == true


func _on_activated_in_hand(holder: Node3D) -> void:
	if artifact_type == ArtifactType.KRAKEN_BELL:
		ring_kraken_bell(holder)
	elif artifact_type == ArtifactType.ADMIRAL_COMPASS:
		var t: Node3D = get_nearest_treasure_target()
		artifact_triggered.emit(self, "compass_target=%s" % (t.name if t != null else "none"))


func _find_vitals(node: Node) -> PlayerVitals3D:
	if node == null:
		return null
	if node is PlayerVitals3D:
		return node as PlayerVitals3D
	if "vitals" in node and node.get(&"vitals") is PlayerVitals3D:
		return node.get(&"vitals") as PlayerVitals3D
	return node.find_child("PlayerVitals3D", true, false) as PlayerVitals3D


func _find_craft_energy_container(craft: Node) -> ResourceContainerNode:
	if craft == null:
		return null
	var candidates: Array[Node] = craft.find_children("*", "ResourceContainerNode", true, false)
	for c in candidates:
		var rc := c as ResourceContainerNode
		if rc != null and (rc.resource_id == &"steam" or rc.resource_id == &"power" or rc.resource_id == &"energy" or rc.resource_id == &"boiler"):
			return rc
	return candidates[0] as ResourceContainerNode if not candidates.is_empty() else null


func _build_artifact_visuals() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "ArtifactVisuals"
	add_child(_visual_root)

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(0.95, 0.76, 0.22, 1.0)
	gold_mat.metallic = 0.85
	gold_mat.roughness = 0.25

	var glow_col: Color = Color(0.32, 0.92, 1.0, 1.0)
	match artifact_type:
		ArtifactType.ABYSSAL_CROWN:
			glow_col = Color(0.24, 0.96, 0.84, 1.0)
			_add_part(CylinderMesh.new(), gold_mat, Vector3.ZERO, Vector3(0.36, 0.12, 0.36))
			for i: int in range(5):
				var a: float = float(i) * TAU / 5.0
				_add_box(Vector3(0.05, 0.16, 0.05), gold_mat, Vector3(cos(a) * 0.15, 0.11, sin(a) * 0.15))
		ArtifactType.TESLA_CUBE:
			glow_col = Color(0.28, 0.86, 1.0, 1.0)
			var core_mat := StandardMaterial3D.new()
			core_mat.albedo_color = Color(0.18, 0.22, 0.28, 1.0)
			core_mat.metallic = 0.8
			core_mat.emission_enabled = true
			core_mat.emission = glow_col
			core_mat.emission_energy_multiplier = 1.5
			_add_box(Vector3(0.34, 0.34, 0.34), core_mat, Vector3.ZERO)
		ArtifactType.CURSED_ANCHOR:
			glow_col = Color(0.52, 0.26, 0.92, 1.0)
			var iron_mat := StandardMaterial3D.new()
			iron_mat.albedo_color = Color(0.24, 0.20, 0.28, 1.0)
			iron_mat.metallic = 0.85
			iron_mat.roughness = 0.48
			_add_box(Vector3(0.09, 0.62, 0.09), iron_mat, Vector3.ZERO)
			_add_box(Vector3(0.46, 0.09, 0.09), iron_mat, Vector3(0.0, -0.22, 0.0))
			_add_box(Vector3(0.28, 0.06, 0.06), iron_mat, Vector3(0.0, 0.20, 0.0))
		ArtifactType.KRAKEN_BELL:
			glow_col = Color(1.0, 0.78, 0.24, 1.0)
			var bell_m := CylinderMesh.new()
			bell_m.top_radius = 0.12
			bell_m.bottom_radius = 0.24
			bell_m.height = 0.34
			bell_m.radial_segments = 7
			_add_part(bell_m, gold_mat, Vector3.ZERO, Vector3.ONE)
		ArtifactType.MAGMA_CAULDRON:
			glow_col = Color(1.0, 0.36, 0.12, 1.0)
			var magma_mat := StandardMaterial3D.new()
			magma_mat.albedo_color = Color(0.98, 0.34, 0.10, 1.0)
			magma_mat.emission_enabled = true
			magma_mat.emission = glow_col
			magma_mat.emission_energy_multiplier = 2.1
			var sph := SphereMesh.new()
			sph.radius = 0.22
			sph.height = 0.42
			sph.radial_segments = 7
			sph.rings = 3
			_add_part(sph, magma_mat, Vector3.ZERO, Vector3.ONE)
		ArtifactType.ADMIRAL_COMPASS:
			glow_col = Color(0.42, 0.96, 1.0, 1.0)
			var disc := CylinderMesh.new()
			disc.top_radius = 0.22
			disc.bottom_radius = 0.24
			disc.height = 0.08
			disc.radial_segments = 8
			_add_part(disc, gold_mat, Vector3.ZERO, Vector3.ONE)
			_needle_pivot = Node3D.new()
			_needle_pivot.name = "CompassNeedlePivot"
			_needle_pivot.position = Vector3(0.0, 0.07, 0.0)
			_visual_root.add_child(_needle_pivot)
			var needle_mat := StandardMaterial3D.new()
			needle_mat.albedo_color = glow_col
			needle_mat.emission_enabled = true
			needle_mat.emission = glow_col
			needle_mat.emission_energy_multiplier = 2.0
			var needle_mi := MeshInstance3D.new()
			var nm := BoxMesh.new()
			nm.size = Vector3(0.05, 0.04, 0.28)
			needle_mi.mesh = nm
			needle_mi.material_override = needle_mat
			needle_mi.position = Vector3(0.0, 0.0, 0.10)
			_needle_pivot.add_child(needle_mi)

	_accent_light = OmniLight3D.new()
	_accent_light.light_color = glow_col
	_accent_light.light_energy = 2.0
	_accent_light.omni_range = 7.5
	_accent_light.shadow_enabled = false
	_accent_light.distance_fade_enabled = true
	_accent_light.distance_fade_begin = 18.0
	_accent_light.distance_fade_length = 8.0
	add_child(_accent_light)

	_sfx = SpatialSoundEmitter3D.new()
	_sfx.name = "ArtifactSound"
	_sfx.preset_id = &"sonar_ping"
	_sfx.base_volume_db = 0.0
	_sfx.max_distance = 28.0
	add_child(_sfx)


func _add_box(sz: Vector3, mat: Material, pos: Vector3) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	_add_part(bm, mat, pos, Vector3.ONE)


func _add_part(m: Mesh, mat: Material, pos: Vector3, scl: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	_visual_root.add_child(mi)
