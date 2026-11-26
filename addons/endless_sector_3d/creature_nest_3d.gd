class_name CreatureNest3D
extends StaticBody3D
## Ninho de criaturas que guarda um LootChest3D trancado.
## Ao destruir a biomassa do ninho (torpedos, arpão ou golpes de ferramenta) ou derrotar todos os guardiões,
## o ninho colapsa e destranca o baú de recompensa.

signal nest_damaged(current_hp: float, max_hp: float)
signal nest_defeated(nest: CreatureNest3D, chest: LootChest3D)

@export var health_component: HealthComponent
@export var reward_chest: LootChest3D
@export var intact_biomass: Node3D
@export var destroyed_biomass: Node3D
@export var biomass_collision: CollisionShape3D
@export var beacon: SonarBeacon3D
@export var nest_sound: SpatialSoundEmitter3D
@export var hit_interactable: Interactable3D
@export var guardian_scenes: Array[PackedScene] = []
@export var guardian_count: int = 2
@export var melee_hit_damage: float = 25.0

var is_defeated: bool = false
var _spawned_guardians: Array[Node3D] = []
var _total_guardians_spawned: int = 0
var _alive_guardians_count: int = 0
var _hit_flash_until: float = 0.0


func _ready() -> void:
	add_to_group(&"creature_nests")
	add_to_group(&"damageable_targets")

	if health_component == null:
		health_component = get_node_or_null("HealthComponent") as HealthComponent
	if reward_chest == null:
		reward_chest = find_child("LootChest", true, false) as LootChest3D
	if beacon == null:
		beacon = get_node_or_null("SonarBeacon3D") as SonarBeacon3D
	if nest_sound == null:
		nest_sound = get_node_or_null("NestSound") as SpatialSoundEmitter3D
	if hit_interactable == null:
		hit_interactable = get_node_or_null("HitInteractable") as Interactable3D

	if health_component != null:
		set_meta(&"health_component", health_component)
		if not health_component.health_changed.is_connected(_on_health_changed):
			health_component.health_changed.connect(_on_health_changed)
		if not health_component.depleted.is_connected(_on_health_depleted):
			health_component.depleted.connect(_on_health_depleted)

	if hit_interactable != null and not hit_interactable.interaction_completed.is_connected(_on_hit_interactable_completed):
		hit_interactable.interaction_completed.connect(_on_hit_interactable_completed)

	if reward_chest != null:
		reward_chest.set_locked_state(not is_defeated)

	_apply_visual_state()


func _process(_delta: float) -> void:
	if intact_biomass == null or is_defeated:
		return
	var now := Time.get_ticks_msec() * 0.001
	if now < _hit_flash_until:
		intact_biomass.scale = Vector3(1.08, 0.9, 1.08)
	else:
		var pulse := sin(now * 2.4) * 0.03
		intact_biomass.scale = Vector3(1.0 + pulse, 1.0 - pulse * 0.5, 1.0 + pulse)


func take_damage(amount: float) -> void:
	if is_defeated or amount <= 0.0:
		return
	if health_component != null:
		health_component.take_damage(amount)


func apply_weapon_hit(_hit_info: Dictionary) -> void:
	if is_defeated:
		return
	_hit_flash_until = Time.get_ticks_msec() * 0.001 + 0.18
	if nest_sound != null:
		nest_sound.stream = ProceduralSoundLibrary.get_stream(&"hull_impact", false)
		nest_sound.play_sfx()


func spawn_guardians(parent_node: Node3D, rng: RandomNumberGenerator, sector_scale: float = 1.0) -> Array[Node3D]:
	_spawned_guardians.clear()
	_total_guardians_spawned = 0
	_alive_guardians_count = 0
	if guardian_scenes.is_empty() or parent_node == null or not _is_authoritative():
		return _spawned_guardians

	var count := maxi(1, guardian_count)
	for i in range(count):
		var picked := guardian_scenes[rng.randi_range(0, guardian_scenes.size() - 1)]
		if picked == null:
			continue
		var creature := picked.instantiate() as Node3D
		if creature == null:
			continue
		creature.set_meta(&"_sector_dynamic", true)
		creature.set_meta(&"_dynamic_sync", true)
		parent_node.add_child(creature)
		var angle := float(i) * TAU / float(count) + rng.randf_range(-0.4, 0.4)
		var dist := rng.randf_range(2.8, 4.4)
		creature.global_position = global_position + Vector3(cos(angle) * dist, rng.randf_range(0.6, 2.0), sin(angle) * dist)
		var hc := WeaponHitUtils.find_health_component(creature, false)
		if hc != null and sector_scale > 1.0:
			hc.max_health *= sector_scale
			hc.current_health = hc.max_health
		if creature.has_signal(&"defeated"):
			creature.connect(&"defeated", _on_guardian_defeated)
		_spawned_guardians.append(creature)
		_total_guardians_spawned += 1
		_alive_guardians_count += 1

	return _spawned_guardians


func _on_guardian_defeated(_creature_id: StringName, _pos: Vector3) -> void:
	if is_defeated or not _is_authoritative():
		return
	_alive_guardians_count = maxi(0, _alive_guardians_count - 1)
	if _alive_guardians_count <= 0:
		if health_component != null:
			health_component.break_instantly()
		else:
			defeat_nest()
	elif health_component != null and _total_guardians_spawned > 0:
		health_component.take_damage(health_component.max_health / float(_total_guardians_spawned))


func _on_hit_interactable_completed(_interactor: Node) -> void:
	if is_defeated or not _is_authoritative():
		return
	apply_weapon_hit({"damage": melee_hit_damage})
	take_damage(melee_hit_damage)


func _on_health_changed(current: float, maximum: float, _ratio: float) -> void:
	_hit_flash_until = Time.get_ticks_msec() * 0.001 + 0.16
	nest_damaged.emit(current, maximum)


func _on_health_depleted() -> void:
	defeat_nest()


func defeat_nest() -> void:
	if is_defeated:
		return
	is_defeated = true
	_apply_visual_state()
	if nest_sound != null:
		nest_sound.stream = ProceduralSoundLibrary.get_stream(&"explosion_boom", false)
		nest_sound.play_sfx()
	if reward_chest != null:
		reward_chest.unlock_chest()
	if _is_authoritative() and _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_sync_nest_defeated.rpc()
	nest_defeated.emit(self, reward_chest)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_nest_defeated() -> void:
	if multiplayer.is_server() or is_defeated:
		return
	is_defeated = true
	_apply_visual_state()
	if reward_chest != null:
		reward_chest.set_locked_state(false)


func _apply_visual_state() -> void:
	if intact_biomass != null:
		intact_biomass.visible = not is_defeated
	if destroyed_biomass != null:
		destroyed_biomass.visible = is_defeated
	if biomass_collision != null:
		biomass_collision.set_deferred(&"disabled", is_defeated)
	if hit_interactable != null:
		hit_interactable.is_enabled = not is_defeated
	if beacon != null:
		beacon.is_active = not is_defeated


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
