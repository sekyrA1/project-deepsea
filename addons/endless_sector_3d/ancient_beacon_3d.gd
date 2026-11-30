class_name AncientBeacon3D
extends StaticBody3D
## Farol / Baliza Abissal Antiga Low-Poly:
## Inicia apagado; jogador em EVA repara e acende segurando [E] por 1.5s.
## Quando aceso, gira um holofote poderoso, ativa um SonarBeacon3D permanente e repele criaturas proximas (<=28m).

signal beacon_activated(beacon: AncientBeacon3D, interactor: Node)

@export var hold_duration: float = 1.5
@export var repel_radius: float = 28.0

var is_activated: bool = false

var _head_pivot: Node3D = null
var _spot_light: SpotLight3D = null
var _omni_light: OmniLight3D = null
var _lantern_mat: StandardMaterial3D = null
var _interactable: Interactable3D = null
var _sonar: SonarBeacon3D = null
var _sfx: SpatialSoundEmitter3D = null


func _ready() -> void:
	add_to_group(&"ancient_beacons")
	collision_layer = 1
	collision_mask = 0
	_build_visuals()


func _process(delta: float) -> void:
	if is_activated and _head_pivot != null:
		_head_pivot.rotate_y(delta * 0.95)


func _physics_process(delta: float) -> void:
	if not is_activated or not is_inside_tree():
		return
	var creatures: Array[Node] = get_tree().get_nodes_in_group(&"sea_creatures")
	for cr in creatures:
		if cr is Node3D and is_instance_valid(cr):
			var c3 := cr as Node3D
			var diff: Vector3 = c3.global_position - global_position
			var dist: float = diff.length()
			if dist > 0.2 and dist <= repel_radius:
				var push_dir: Vector3 = diff / dist
				if c3 is RigidBody3D:
					(c3 as RigidBody3D).apply_central_impulse(push_dir * (18.0 * delta))
				if "target_position" in c3:
					c3.set(&"target_position", global_position + push_dir * (repel_radius + 14.0))


func activate_beacon(interactor: Node = null) -> bool:
	if is_activated:
		return false
	is_activated = true
	_apply_state()
	if _sfx != null:
		_sfx.play_sfx()
	if _is_authoritative() and _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_mark_activated.rpc()
	beacon_activated.emit(self, interactor)
	return true


func _on_interacted(interactor: Node) -> void:
	if is_activated or not _is_authoritative():
		return
	activate_beacon(interactor)


@rpc("authority", "call_remote", "reliable")
func _rpc_mark_activated() -> void:
	if multiplayer.is_server() or is_activated:
		return
	is_activated = true
	_apply_state()


func _apply_state() -> void:
	if _spot_light != null:
		_spot_light.visible = is_activated
		_spot_light.light_energy = 9.0 if is_activated else 0.0
	if _omni_light != null:
		_omni_light.light_color = Color(0.95, 0.86, 0.45, 1.0) if is_activated else Color(0.95, 0.24, 0.16, 1.0)
		_omni_light.light_energy = 5.2 if is_activated else 0.9
		_omni_light.omni_range = 55.0 if is_activated else 10.0
	if _lantern_mat != null:
		_lantern_mat.emission = Color(1.0, 0.86, 0.42, 1.0) if is_activated else Color(0.95, 0.22, 0.14, 1.0)
		_lantern_mat.emission_energy_multiplier = 3.0 if is_activated else 0.55
	if _interactable != null:
		_interactable.is_enabled = not is_activated
	if _sonar != null:
		_sonar.is_active = is_activated


func _build_visuals() -> void:
	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_color = Color(0.20, 0.23, 0.26, 1.0)
	stone_mat.roughness = 0.88

	_lantern_mat = StandardMaterial3D.new()
	_lantern_mat.albedo_color = Color(0.92, 0.80, 0.40, 1.0)
	_lantern_mat.emission_enabled = true
	_lantern_mat.emission = Color(0.95, 0.22, 0.14, 1.0)
	_lantern_mat.emission_energy_multiplier = 0.55

	var col := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 1.65
	cs.height = 8.4
	col.shape = cs
	col.position = Vector3(0.0, 4.2, 0.0)
	add_child(col)

	var tower := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 1.05
	tm.bottom_radius = 1.85
	tm.height = 7.4
	tm.radial_segments = 7
	tower.mesh = tm
	tower.material_override = stone_mat
	tower.position = Vector3(0.0, 3.7, 0.0)
	add_child(tower)

	var lantern := MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.top_radius = 0.85
	lm.bottom_radius = 0.85
	lm.height = 1.35
	lm.radial_segments = 6
	lantern.mesh = lm
	lantern.material_override = _lantern_mat
	lantern.position = Vector3(0.0, 8.0, 0.0)
	add_child(lantern)

	_head_pivot = Node3D.new()
	_head_pivot.name = "BeaconHeadPivot"
	_head_pivot.position = Vector3(0.0, 8.0, 0.0)
	add_child(_head_pivot)

	_spot_light = SpotLight3D.new()
	_spot_light.light_color = Color(1.0, 0.90, 0.52, 1.0)
	_spot_light.light_energy = 0.0
	_spot_light.spot_range = 64.0
	_spot_light.spot_angle = 32.0
	_spot_light.visible = false
	_head_pivot.add_child(_spot_light)

	var vol_beam := VolumetricLightBeam3D.new()
	vol_beam.name = "BeaconVolumetricBeam"
	vol_beam.sync_with_parent_spotlight = true
	vol_beam.beam_intensity = 0.44
	vol_beam.length_ratio_of_spotlight = 0.85
	vol_beam.angle_radius_multiplier = 0.82
	vol_beam.edge_softness = 2.1
	vol_beam.max_visible_distance = 180.0
	_spot_light.add_child(vol_beam)

	_omni_light = OmniLight3D.new()
	_omni_light.position = Vector3(0.0, 8.2, 0.0)
	_omni_light.light_color = Color(0.95, 0.24, 0.16, 1.0)
	_omni_light.light_energy = 0.9
	_omni_light.omni_range = 10.0
	_omni_light.shadow_enabled = false
	_omni_light.distance_fade_enabled = true
	_omni_light.distance_fade_begin = 60.0
	_omni_light.distance_fade_length = 20.0
	add_child(_omni_light)

	_interactable = Interactable3D.new()
	_interactable.name = "RepairBeaconInteractable"
	_interactable.collision_layer = 16
	_interactable.collision_mask = 0
	_interactable.action_prompt = "[E] Reparar e Acender Farol Antigo"
	_interactable.hold_duration = hold_duration
	var icol := CollisionShape3D.new()
	var isp := SphereShape3D.new()
	isp.radius = 2.4
	icol.shape = isp
	icol.position = Vector3(0.0, 1.8, 0.0)
	_interactable.add_child(icol)
	add_child(_interactable)
	_interactable.interaction_completed.connect(_on_interacted)

	_sonar = SonarBeacon3D.new()
	_sonar.name = "BeaconSonar"
	_sonar.category = SonarBeacon3D.Category.WAYPOINT
	_sonar.label = "Farol Abissal Ativo"
	_sonar.is_active = false
	add_child(_sonar)

	_sfx = SpatialSoundEmitter3D.new()
	_sfx.name = "BeaconSound"
	_sfx.preset_id = &"sonar_ping"
	_sfx.base_volume_db = 2.0
	_sfx.max_distance = 45.0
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
