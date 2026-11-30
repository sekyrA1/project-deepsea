class_name HullVault3D
extends StaticBody3D
## Cofre Blindado de Casco Afundado Low-Poly:
## Pode ser arrombado segurando [E] por 2.5s OU atingido por torpedo/arma pesada (damage >= 25).
## Ao abrir, ejeta 3-4 itens raros incluindo um Artefato Raro Ativo garantido.

signal vault_breached(vault: HullVault3D, spawned_items: Array[Node3D])

const ARTIFACT_SCENES: Array[String] = [
	"res://game/submarine_coop/items/item_abyssal_crown.tscn",
	"res://game/submarine_coop/items/item_tesla_cube.tscn",
	"res://game/submarine_coop/items/item_cursed_anchor.tscn",
	"res://game/submarine_coop/items/item_kraken_bell.tscn",
	"res://game/submarine_coop/items/item_magma_cauldron.tscn",
	"res://game/submarine_coop/items/item_admiral_compass.tscn",
]
const BONUS_LOOT_SCENES: Array[String] = [
	"res://game/submarine_coop/items/item_ancient_relic.tscn",
	"res://game/submarine_coop/items/item_void_shard.tscn",
	"res://game/submarine_coop/items/item_bio_amber.tscn",
	"res://game/submarine_coop/items/item_scrap_pearl.tscn",
]

@export var breach_hold_duration: float = 2.5

var is_opened: bool = false

var _door_pivot: Node3D = null
var _status_light: OmniLight3D = null
var _interactable: Interactable3D = null
var _sonar: SonarBeacon3D = null
var _sfx: SpatialSoundEmitter3D = null


func _ready() -> void:
	add_to_group(&"hull_vaults")
	add_to_group(&"damageable_targets")
	collision_layer = 1
	collision_mask = 0
	_build_visuals()


func apply_weapon_hit(hit_info: Dictionary) -> void:
	if is_opened or not _is_authoritative():
		return
	var dmg: float = float(hit_info.get("damage", 0.0))
	if dmg >= 25.0:
		breach_vault(null)


func take_damage(amount: float) -> void:
	if is_opened or not _is_authoritative():
		return
	if amount >= 25.0:
		breach_vault(null)


func breach_vault(_interactor: Node = null) -> Array[Node3D]:
	var spawned: Array[Node3D] = []
	if is_opened:
		return spawned
	is_opened = true
	_apply_open_state()

	if _sfx != null:
		_sfx.play_sfx()

	if _is_authoritative():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(global_position) ^ int(Time.get_ticks_usec())
		var paths: Array[String] = []
		var art_path: String = ARTIFACT_SCENES[rng.randi_range(0, ARTIFACT_SCENES.size() - 1)]
		paths.append(art_path)
		for i: int in range(2):
			paths.append(BONUS_LOOT_SCENES[rng.randi_range(0, BONUS_LOOT_SCENES.size() - 1)])

		var parent_t: Node = get_tree().current_scene if get_tree() != null else null
		if parent_t == null:
			parent_t = get_parent()
		if parent_t != null:
			for i: int in range(paths.size()):
				var p: String = paths[i]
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
				var ang: float = float(i) * TAU / float(paths.size())
				item.global_position = global_position + Vector3(cos(ang) * 0.9, 1.7 + float(i) * 0.2, sin(ang) * 0.9)
				if item is RigidBody3D:
					var rb := item as RigidBody3D
					rb.gravity_scale = 0.08 if not (item is ActiveArtifact3D and (item as ActiveArtifact3D).artifact_type == ActiveArtifact3D.ArtifactType.CURSED_ANCHOR) else 2.4
					rb.apply_central_impulse(Vector3(cos(ang) * 1.4, 1.8, sin(ang) * 1.4))
				spawned.append(item)

	if _is_authoritative() and _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_mark_opened.rpc()

	vault_breached.emit(self, spawned)
	return spawned


func _on_interacted(interactor: Node) -> void:
	if is_opened or not _is_authoritative():
		return
	breach_vault(interactor)


@rpc("authority", "call_remote", "reliable")
func _rpc_mark_opened() -> void:
	if multiplayer.is_server() or is_opened:
		return
	is_opened = true
	_apply_open_state()


func _apply_open_state() -> void:
	if _door_pivot != null:
		_door_pivot.rotation.y = -1.65
	if _status_light != null:
		_status_light.light_color = Color(0.28, 0.95, 0.45, 1.0)
		_status_light.light_energy = 1.4
	if _interactable != null:
		_interactable.is_enabled = false
	if _sonar != null:
		_sonar.is_active = false


func _build_visuals() -> void:
	var hull_mat := StandardMaterial3D.new()
	hull_mat.albedo_color = Color(0.26, 0.22, 0.19, 1.0)
	hull_mat.metallic = 0.72
	hull_mat.roughness = 0.65

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.68, 0.48, 0.18, 1.0)
	trim_mat.metallic = 0.80
	trim_mat.roughness = 0.35

	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(2.8, 2.8, 2.2)
	col.shape = bs
	col.position = Vector3(0.0, 1.4, 0.0)
	add_child(col)

	var frame := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(2.8, 2.7, 2.0)
	frame.mesh = fm
	frame.material_override = hull_mat
	frame.position = Vector3(0.0, 1.35, 0.0)
	add_child(frame)

	_door_pivot = Node3D.new()
	_door_pivot.name = "VaultDoorPivot"
	_door_pivot.position = Vector3(-0.95, 1.35, 1.02)
	add_child(_door_pivot)

	var door := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(1.9, 2.1, 0.22)
	door.mesh = dm
	door.material_override = trim_mat
	door.position = Vector3(0.95, 0.0, 0.0)
	_door_pivot.add_child(door)

	var wheel := MeshInstance3D.new()
	var wm := CylinderMesh.new()
	wm.top_radius = 0.42
	wm.bottom_radius = 0.42
	wm.height = 0.14
	wm.radial_segments = 7
	wheel.mesh = wm
	wheel.material_override = hull_mat
	wheel.position = Vector3(0.95, 0.0, 0.18)
	wheel.rotation.x = PI * 0.5
	_door_pivot.add_child(wheel)

	_status_light = OmniLight3D.new()
	_status_light.position = Vector3(0.0, 2.95, 1.1)
	_status_light.light_color = Color(1.0, 0.32, 0.14, 1.0)
	_status_light.light_energy = 3.2
	_status_light.omni_range = 18.0
	_status_light.shadow_enabled = false
	_status_light.distance_fade_enabled = true
	_status_light.distance_fade_begin = 28.0
	_status_light.distance_fade_length = 12.0
	add_child(_status_light)

	_interactable = Interactable3D.new()
	_interactable.name = "BreachVaultInteractable"
	_interactable.collision_layer = 16
	_interactable.collision_mask = 0
	_interactable.action_prompt = "[E] Arrombar Cofre do Casco"
	_interactable.hold_duration = breach_hold_duration
	var icol := CollisionShape3D.new()
	var isp := SphereShape3D.new()
	isp.radius = 2.4
	icol.shape = isp
	icol.position = Vector3(0.0, 1.4, 0.8)
	_interactable.add_child(icol)
	add_child(_interactable)
	_interactable.interaction_completed.connect(_on_interacted)

	_sonar = SonarBeacon3D.new()
	_sonar.name = "VaultSonar"
	_sonar.category = SonarBeacon3D.Category.LOOT
	_sonar.label = "Cofre de Casco Afundado"
	_sonar.is_active = true
	add_child(_sonar)

	_sfx = SpatialSoundEmitter3D.new()
	_sfx.name = "VaultSound"
	_sfx.preset_id = &"fuse_snap"
	_sfx.base_volume_db = 3.0
	_sfx.max_distance = 40.0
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
