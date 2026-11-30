class_name RareRelicShrine3D
extends StaticBody3D
## Santuario raro escondido nos biomas contendo a espada lendaria Excalibur Abissal cravada na pedra!
## Interagir segurando [E] puxa a Excalibur da pedra e libera o item fisico valioso/colecionavel.

signal relic_claimed(interactor: Node, spawned_item: Node3D)

const SCENE_EXCALIBUR: String = "res://game/submarine_coop/items/item_excalibur.tscn"

@export var relic_scene_path: String = SCENE_EXCALIBUR
@export var relic_name: String = "Excalibur Abissal"
@export var pull_hold_duration: float = 2.0
@export var accent_color: Color = Color(0.35, 0.88, 1.0, 1.0)

var is_claimed: bool = false
var _embedded_sword: Node3D = null
var _shrine_light: OmniLight3D = null
var _shrine_beam: VolumetricLightBeam3D = null
var _interactable: Interactable3D = null
var _beacon: SonarBeacon3D = null
var _sfx: SpatialSoundEmitter3D = null
var _time: float = 0.0


func _ready() -> void:
	add_to_group(&"rare_relic_shrines")
	collision_layer = 1
	collision_mask = 0
	_build_shrine_visuals()


func _process(delta: float) -> void:
	_time += delta
	if _shrine_light != null and not is_claimed:
		_shrine_light.light_energy = 4.2 + sin(_time * 2.8) * 1.1


func claim_relic(interactor: Node = null) -> Node3D:
	if is_claimed:
		return null
	is_claimed = true
	_apply_claimed_state()

	var spawned: Node3D = null
	if _is_authoritative() and ResourceLoader.exists(relic_scene_path):
		var ps: PackedScene = load(relic_scene_path) as PackedScene
		if ps != null:
			spawned = ps.instantiate() as Node3D
			if spawned != null:
				spawned.set_meta(&"_dynamic_sync", true)
				var parent_t: Node = get_tree().current_scene if get_tree() != null else null
				if parent_t == null:
					parent_t = get_parent()
				if parent_t != null:
					parent_t.add_child(spawned)
					spawned.global_position = global_position + Vector3(0.0, 2.3, 0.0)
					if spawned is RigidBody3D:
						var rb := spawned as RigidBody3D
						rb.gravity_scale = 0.06
						rb.apply_central_impulse(Vector3(0.0, 2.4, 0.0))

	if _is_authoritative() and _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_mark_claimed.rpc()

	relic_claimed.emit(interactor, spawned)
	return spawned


func _on_interacted(interactor: Node) -> void:
	if is_claimed or not _is_authoritative():
		return
	claim_relic(interactor)


@rpc("authority", "call_remote", "reliable")
func _rpc_mark_claimed() -> void:
	if multiplayer.is_server() or is_claimed:
		return
	is_claimed = true
	_apply_claimed_state()


func _apply_claimed_state() -> void:
	if _embedded_sword != null:
		_embedded_sword.visible = not is_claimed
	if _interactable != null:
		_interactable.is_enabled = not is_claimed
	if _beacon != null:
		_beacon.is_active = not is_claimed
	if _shrine_light != null:
		_shrine_light.light_energy = 0.4 if is_claimed else 4.5
	if _shrine_beam != null:
		_shrine_beam.visible = not is_claimed
	if _sfx != null:
		_sfx.play_sfx()


func _build_shrine_visuals() -> void:
	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_color = Color(0.24, 0.27, 0.30, 1.0)
	stone_mat.roughness = 0.92

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(0.95, 0.78, 0.24, 1.0)
	gold_mat.metallic = 0.85
	gold_mat.roughness = 0.28
	gold_mat.emission_enabled = true
	gold_mat.emission = Color(0.95, 0.74, 0.20, 1.0)
	gold_mat.emission_energy_multiplier = 0.6

	var blade_mat := StandardMaterial3D.new()
	blade_mat.albedo_color = accent_color.lightened(0.45)
	blade_mat.metallic = 0.9
	blade_mat.roughness = 0.16
	blade_mat.emission_enabled = true
	blade_mat.emission = accent_color
	blade_mat.emission_energy_multiplier = 1.85

	# Pedestal de pedra antigo low-poly
	var col := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 1.8
	cs.height = 1.6
	col.shape = cs
	col.position = Vector3(0.0, 0.8, 0.0)
	add_child(col)

	var base_mi := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 1.35
	bm.bottom_radius = 2.05
	bm.height = 1.45
	bm.radial_segments = 7
	base_mi.mesh = bm
	base_mi.material_override = stone_mat
	base_mi.position = Vector3(0.0, 0.72, 0.0)
	add_child(base_mi)

	# Espada Excalibur cravada na pedra
	_embedded_sword = Node3D.new()
	_embedded_sword.name = "EmbeddedExcalibur"
	_embedded_sword.position = Vector3(0.0, 1.42, 0.0)
	_embedded_sword.rotation = Vector3(0.08, 0.35, -0.06)
	add_child(_embedded_sword)

	var blade := MeshInstance3D.new()
	var blm := BoxMesh.new()
	blm.size = Vector3(0.14, 1.25, 0.045)
	blade.mesh = blm
	blade.material_override = blade_mat
	blade.position = Vector3(0.0, 0.52, 0.0)
	_embedded_sword.add_child(blade)

	var guard := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(0.56, 0.10, 0.12)
	guard.mesh = gm
	guard.material_override = gold_mat
	guard.position = Vector3(0.0, 1.15, 0.0)
	_embedded_sword.add_child(guard)

	var grip := MeshInstance3D.new()
	var grm := CylinderMesh.new()
	grm.top_radius = 0.045
	grm.bottom_radius = 0.055
	grm.height = 0.42
	grm.radial_segments = 6
	grip.mesh = grm
	grip.material_override = gold_mat
	grip.position = Vector3(0.0, 1.40, 0.0)
	_embedded_sword.add_child(grip)

	var pommel := MeshInstance3D.new()
	var pm := SphereMesh.new()
	pm.radius = 0.09
	pm.height = 0.18
	pm.radial_segments = 6
	pm.rings = 3
	pommel.mesh = pm
	pommel.material_override = blade_mat
	pommel.position = Vector3(0.0, 1.64, 0.0)
	_embedded_sword.add_child(pommel)

	_shrine_light = OmniLight3D.new()
	_shrine_light.position = Vector3(0.0, 2.8, 0.0)
	_shrine_light.light_color = accent_color
	_shrine_light.light_energy = 4.5
	_shrine_light.omni_range = 26.0
	_shrine_light.shadow_enabled = false
	_shrine_light.distance_fade_enabled = true
	_shrine_light.distance_fade_begin = 36.0
	_shrine_light.distance_fade_length = 14.0
	add_child(_shrine_light)

	# Feixe volumetrico vertical low-cost iluminando a Excalibur / reliquia
	_shrine_beam = VolumetricLightBeam3D.new()
	_shrine_beam.name = "ShrineVolumetricShaft"
	_shrine_beam.sync_with_parent_spotlight = false
	_shrine_beam.position = Vector3(0.0, 18.0, 0.0)
	_shrine_beam.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_shrine_beam.beam_color = accent_color
	_shrine_beam.beam_intensity = 0.34
	_shrine_beam.beam_length = 17.5
	_shrine_beam.beam_end_radius = 3.4
	_shrine_beam.edge_softness = 2.2
	_shrine_beam.max_visible_distance = 135.0
	add_child(_shrine_beam)

	_interactable = Interactable3D.new()
	_interactable.name = "PullExcaliburInteractable"
	_interactable.collision_layer = 16
	_interactable.collision_mask = 0
	_interactable.action_prompt = "[E] Retirar %s da Pedra" % relic_name
	_interactable.hold_duration = pull_hold_duration
	var icol := CollisionShape3D.new()
	var isp := SphereShape3D.new()
	isp.radius = 2.0
	icol.shape = isp
	icol.position = Vector3(0.0, 1.8, 0.0)
	_interactable.add_child(icol)
	add_child(_interactable)
	_interactable.interaction_completed.connect(_on_interacted)

	_beacon = SonarBeacon3D.new()
	_beacon.name = "RelicSonarBeacon"
	_beacon.category = SonarBeacon3D.Category.LOOT
	_beacon.label = "Relíquia Rara: " + relic_name
	_beacon.is_active = true
	add_child(_beacon)

	_sfx = SpatialSoundEmitter3D.new()
	_sfx.name = "ShrineSound"
	_sfx.preset_id = &"sonar_ping"
	_sfx.base_volume_db = 2.0
	_sfx.max_distance = 36.0
	add_child(_sfx)


func _is_authoritative() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()


func _has_network_peers() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return false
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return false
	return true
