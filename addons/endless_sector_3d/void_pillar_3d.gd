class_name VoidPillar3D
extends StaticBody3D
## Pilar de Ressonancia do Vazio Low-Poly:
## Se o jogador aproximar-se com a lanterna acessa (SpotLight3D visivel <=16m), o pilar fica agitado em vermelho e sela o cofre.
## Aproximar-se no escuro (lanterna desligada) permite sintonizar segurando [E] e liberar um Artefato Ativo + Fragmento do Vazio.

signal pillar_unlocked(pillar: VoidPillar3D, spawned_items: Array[Node3D])

const ARTIFACT_SCENES: Array[String] = [
	"res://game/submarine_coop/items/item_abyssal_crown.tscn",
	"res://game/submarine_coop/items/item_tesla_cube.tscn",
	"res://game/submarine_coop/items/item_kraken_bell.tscn",
	"res://game/submarine_coop/items/item_admiral_compass.tscn",
]
const SCENE_VOID_SHARD: String = "res://game/submarine_coop/items/item_void_shard.tscn"

@export var unlock_hold_duration: float = 1.2

var is_unlocked: bool = false
var is_agitated_by_light: bool = false

var _rune_mat: StandardMaterial3D = null
var _pillar_light: OmniLight3D = null
var _interactable: Interactable3D = null
var _sonar: SonarBeacon3D = null
var _sfx: SpatialSoundEmitter3D = null
var _check_accum: float = 0.0
var _time: float = 0.0


func _ready() -> void:
	add_to_group(&"void_pillars")
	collision_layer = 1
	collision_mask = 0
	_build_visuals()


func _process(delta: float) -> void:
	_time += delta
	_check_accum += delta
	if not is_unlocked and _check_accum >= 0.2:
		_check_accum = 0.0
		_evaluate_flashlight_agitation()

	if _pillar_light != null and not is_unlocked:
		var pulse: float = 0.6 * sin(_time * (8.5 if is_agitated_by_light else 2.2))
		_pillar_light.light_energy = (4.2 if is_agitated_by_light else 2.6) + pulse


func attempt_unlock(interactor: Node = null, force_dark: bool = false) -> Array[Node3D]:
	var spawned: Array[Node3D] = []
	if is_unlocked:
		return spawned
	if not force_dark:
		_evaluate_flashlight_agitation()
		if is_agitated_by_light:
			if _sfx != null:
				_sfx.play_sfx()
			return spawned

	is_unlocked = true
	is_agitated_by_light = false
	_apply_state()
	if _sfx != null:
		_sfx.play_sfx()

	if _is_authoritative():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(global_position) ^ int(Time.get_ticks_usec())
		var art_path: String = ARTIFACT_SCENES[rng.randi_range(0, ARTIFACT_SCENES.size() - 1)]
		var drop_paths: Array[String] = [art_path, SCENE_VOID_SHARD]
		var parent_t: Node = get_tree().current_scene if get_tree() != null else null
		if parent_t == null:
			parent_t = get_parent()
		if parent_t != null:
			for i: int in range(drop_paths.size()):
				var p: String = drop_paths[i]
				if not ResourceLoader.exists(p):
					continue
				var ps: PackedScene = load(p) as PackedScene
				if ps == null:
					continue
				var item := ps.instantiate() as Node3D
				if item == null:
					continue
				item.set_meta(&"_dynamic_sync", true)
				parent_t.add_child(item)
				item.global_position = global_position + Vector3((float(i) - 0.5) * 1.1, 1.6, 0.9)
				if item is RigidBody3D:
					(item as RigidBody3D).gravity_scale = 0.08
					(item as RigidBody3D).apply_central_impulse(Vector3((float(i) - 0.5) * 0.9, 1.5, 0.8))
				spawned.append(item)

	if _is_authoritative() and _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_mark_unlocked.rpc()

	pillar_unlocked.emit(self, spawned)
	return spawned


func _evaluate_flashlight_agitation() -> void:
	if not is_inside_tree():
		return
	var lit_detected: bool = false
	var players: Array[Node] = get_tree().get_nodes_in_group(&"players")
	for p in players:
		if not (p is Node3D) or not is_instance_valid(p):
			continue
		var p3 := p as Node3D
		if p3.global_position.distance_to(global_position) <= 16.0:
			var spots: Array[Node] = p3.find_children("*", "SpotLight3D", true, false)
			for s in spots:
				var sl := s as SpotLight3D
				if sl != null and sl.visible and sl.light_energy > 0.1:
					lit_detected = true
					break
		if lit_detected:
			break

	if lit_detected != is_agitated_by_light:
		is_agitated_by_light = lit_detected
		_apply_state()


func _on_interacted(interactor: Node) -> void:
	if is_unlocked or not _is_authoritative():
		return
	attempt_unlock(interactor, false)


@rpc("authority", "call_remote", "reliable")
func _rpc_mark_unlocked() -> void:
	if multiplayer.is_server() or is_unlocked:
		return
	is_unlocked = true
	_apply_state()


func _apply_state() -> void:
	if _rune_mat != null:
		if is_unlocked:
			_rune_mat.emission = Color(0.25, 0.95, 0.72, 1.0)
			_rune_mat.emission_energy_multiplier = 0.8
		elif is_agitated_by_light:
			_rune_mat.emission = Color(1.0, 0.18, 0.22, 1.0)
			_rune_mat.emission_energy_multiplier = 3.2
		else:
			_rune_mat.emission = Color(0.62, 0.28, 1.0, 1.0)
			_rune_mat.emission_energy_multiplier = 2.0

	if _pillar_light != null:
		_pillar_light.light_color = Color(1.0, 0.18, 0.22, 1.0) if is_agitated_by_light else Color(0.64, 0.30, 1.0, 1.0)
	if _interactable != null:
		_interactable.is_enabled = not is_unlocked
		_interactable.lock_reason = "Apague a Lanterna para Sintonizar o Pilar" if (not is_unlocked and is_agitated_by_light) else ""
	if _sonar != null:
		_sonar.is_active = not is_unlocked


func _build_visuals() -> void:
	var obs_mat := StandardMaterial3D.new()
	obs_mat.albedo_color = Color(0.08, 0.08, 0.12, 1.0)
	obs_mat.metallic = 0.5
	obs_mat.roughness = 0.25

	_rune_mat = StandardMaterial3D.new()
	_rune_mat.albedo_color = Color(0.65, 0.32, 1.0, 1.0)
	_rune_mat.emission_enabled = true
	_rune_mat.emission = Color(0.62, 0.28, 1.0, 1.0)
	_rune_mat.emission_energy_multiplier = 2.0

	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.8, 7.6, 1.8)
	col.shape = bs
	col.position = Vector3(0.0, 3.8, 0.0)
	add_child(col)

	var obelisk := MeshInstance3D.new()
	var om := BoxMesh.new()
	om.size = Vector3(1.6, 7.5, 1.6)
	obelisk.mesh = om
	obelisk.material_override = obs_mat
	obelisk.position = Vector3(0.0, 3.75, 0.0)
	add_child(obelisk)

	for ry: float in [1.6, 3.8, 5.8]:
		var ring := MeshInstance3D.new()
		var rm := BoxMesh.new()
		rm.size = Vector3(1.82, 0.22, 1.82)
		ring.mesh = rm
		ring.material_override = _rune_mat
		ring.position = Vector3(0.0, ry, 0.0)
		add_child(ring)

	_pillar_light = OmniLight3D.new()
	_pillar_light.position = Vector3(0.0, 4.0, 0.0)
	_pillar_light.light_color = Color(0.64, 0.30, 1.0, 1.0)
	_pillar_light.light_energy = 2.6
	_pillar_light.omni_range = 24.0
	_pillar_light.shadow_enabled = false
	_pillar_light.distance_fade_enabled = true
	_pillar_light.distance_fade_begin = 32.0
	_pillar_light.distance_fade_length = 12.0
	add_child(_pillar_light)

	_interactable = Interactable3D.new()
	_interactable.name = "TuneVoidPillarInteractable"
	_interactable.collision_layer = 16
	_interactable.collision_mask = 0
	_interactable.action_prompt = "[E] Sintonizar Pilar no Escuro"
	_interactable.hold_duration = unlock_hold_duration
	var icol := CollisionShape3D.new()
	var isp := SphereShape3D.new()
	isp.radius = 2.3
	icol.shape = isp
	icol.position = Vector3(0.0, 1.8, 0.0)
	_interactable.add_child(icol)
	add_child(_interactable)
	_interactable.interaction_completed.connect(_on_interacted)

	_sonar = SonarBeacon3D.new()
	_sonar.name = "VoidPillarSonar"
	_sonar.category = SonarBeacon3D.Category.LOOT
	_sonar.label = "Pilar de Ressonância do Vazio"
	_sonar.is_active = true
	add_child(_sonar)

	_sfx = SpatialSoundEmitter3D.new()
	_sfx.name = "VoidPillarSound"
	_sfx.preset_id = &"sonar_ping"
	_sfx.base_volume_db = 1.0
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
