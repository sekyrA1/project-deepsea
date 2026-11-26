class_name SeaCreature3D
extends RigidBody3D
## Criatura marinha modular com IA de patrulha, perseguição, distração por isca (carrot_lure),
## status de grampo (pin), reação extra à lavagem (water_clean_sensitivity) e drop de loot ao morrer.

enum AIState {
	PATROL,
	LURED,
	CHASE,
	PINNED,
	FLEE,
}

signal state_changed(new_state: int)
signal hit_received(weapon_id: StringName, damage_taken: float)
signal defeated(creature_id: StringName, world_pos: Vector3)

@export var definition: CreatureDefinition
@export var health_component: HealthComponent
@export var visual_root: Node3D
@export var body_sound: SpatialSoundEmitter3D
@export var hurt_particles: GPUParticles3D
@export var pin_indicator_node: Node3D
@export var player_attack_damage: float = -1.0 # < 0 usa CreatureDefinition; >= 0 sobrescreve dano ao jogador

var current_state: AIState = AIState.PATROL

var _home_position: Vector3 = Vector3.ZERO
var _patrol_angle: float = 0.0
var _pin_until_sec: float = 0.0
var _flee_until_sec: float = 0.0
var _next_attack_sec: float = 0.0
var _hit_flash_until_sec: float = 0.0
var _is_defeated: bool = false
var _last_aggro_target_id: int = 0


func _ready() -> void:
	add_to_group(&"sea_creatures")
	gravity_scale = 0.0
	linear_damp = 2.6
	angular_damp = 5.0
	_home_position = global_position
	_patrol_angle = randf() * TAU

	if health_component == null:
		health_component = get_node_or_null("HealthComponent") as HealthComponent
	if health_component != null:
		set_meta(&"health_component", health_component)
		health_component.depleted.connect(_on_health_depleted)

	if pin_indicator_node != null:
		pin_indicator_node.visible = false


func _physics_process(delta: float) -> void:
	if _is_defeated or definition == null:
		return

	var now := Time.get_ticks_msec() * 0.001
	_update_visual_feedback(now)

	if not _is_authoritative():
		return

	if now < _pin_until_sec:
		_set_state(AIState.PINNED)
		apply_central_force(-linear_velocity * mass * 8.0)
		angular_velocity *= 0.85
		return

	var lure := _find_nearest_lure()
	if lure != null:
		_set_state(AIState.LURED)
		_steer_toward(lure.global_position, definition.chase_speed * 0.95, delta, 1.8)
		return

	if now < _flee_until_sec:
		_set_state(AIState.FLEE)
		var flee_target := _find_nearest_swimmer()
		var away := (global_position - flee_target.global_position).normalized() if flee_target != null else Vector3.UP
		_steer_toward(global_position + away * 6.0, definition.chase_speed * 1.1, delta, 0.2)
		return

	var target := _find_nearest_swimmer()
	if target != null and definition.behavior_type != CreatureDefinition.BehaviorType.CURIOUS_GRAZER:
		if _last_aggro_target_id != target.get_instance_id():
			_last_aggro_target_id = target.get_instance_id()
			_play_preset_sfx(definition.aggro_sound_preset)
		_set_state(AIState.CHASE)
		var dist := global_position.distance_to(target.global_position)
		if dist <= definition.attack_range:
			_try_bite_player(target, now)
		else:
			_steer_toward(target.global_position, definition.chase_speed, delta, 0.5)
		return

	var craft_target := _find_nearest_craft()
	if craft_target != null and definition.behavior_type != CreatureDefinition.BehaviorType.CURIOUS_GRAZER:
		if _last_aggro_target_id != craft_target.get_instance_id():
			_last_aggro_target_id = craft_target.get_instance_id()
			_play_preset_sfx(definition.aggro_sound_preset)
		_set_state(AIState.CHASE)
		var craft_dist := global_position.distance_to(craft_target.global_position)
		if craft_dist <= (definition.attack_range + 4.2):
			_try_attack_craft(craft_target, now)
		else:
			_steer_toward(craft_target.global_position, definition.chase_speed * 0.92, delta, 2.5)
		return

	_last_aggro_target_id = 0
	_set_state(AIState.PATROL)
	_patrol_angle += delta * 0.55
	var patrol_target := _home_position + Vector3(
		cos(_patrol_angle) * definition.patrol_radius,
		sin(_patrol_angle * 1.7) * 0.9,
		sin(_patrol_angle) * definition.patrol_radius
	)
	_steer_toward(patrol_target, definition.swim_speed, delta, 0.4)


func apply_weapon_hit(hit_info: Dictionary) -> void:
	if _is_defeated or definition == null:
		return

	var now := Time.get_ticks_msec() * 0.001
	var weapon_id: StringName = hit_info.get("weapon_id", &"")
	var base_damage: float = float(hit_info.get("damage", 0.0))
	var cleans: bool = bool(hit_info.get("cleans_surfaces", false))
	var extra_damage: float = 0.0

	if cleans and definition.water_clean_sensitivity > 0.0:
		extra_damage = definition.water_clean_sensitivity
		if health_component != null:
			health_component.take_damage(extra_damage)
		if definition.behavior_type == CreatureDefinition.BehaviorType.SLIME_GREMLIN:
			_flee_until_sec = maxf(_flee_until_sec, now + 1.8)
	elif definition.behavior_type == CreatureDefinition.BehaviorType.CURIOUS_GRAZER:
		_flee_until_sec = maxf(_flee_until_sec, now + 2.2)

	_hit_flash_until_sec = now + 0.16
	if hurt_particles != null:
		hurt_particles.restart()
		hurt_particles.emitting = true
	_play_preset_sfx(definition.hurt_sound_preset)
	hit_received.emit(weapon_id, base_damage + extra_damage)


func apply_status_pin(duration_sec: float, _hit_pos: Vector3 = Vector3.ZERO) -> void:
	if _is_defeated or duration_sec <= 0.0:
		return
	var now := Time.get_ticks_msec() * 0.001
	_pin_until_sec = maxf(_pin_until_sec, now + duration_sec)
	linear_velocity *= 0.1
	angular_velocity *= 0.1
	_set_state(AIState.PINNED)


func is_pinned() -> bool:
	return (Time.get_ticks_msec() * 0.001) < _pin_until_sec


func _try_bite_player(player: Node3D, now: float) -> void:
	if now < _next_attack_sec:
		return
	_next_attack_sec = now + maxf(0.4, definition.attack_cooldown_sec)
	_play_preset_sfx(definition.aggro_sound_preset)

	var push_dir: Vector3 = (player.global_position - global_position).normalized()
	if push_dir.length_squared() < 0.01:
		push_dir = Vector3.UP

	if player.has_method(&"apply_external_jolt"):
		player.call(
			&"apply_external_jolt",
			push_dir * definition.attack_player_jolt,
			definition.attack_camera_trauma,
			definition.disarm_player_on_hit
		)

	var bite_damage: float = _resolve_player_bite_damage()
	if bite_damage > 0.0:
		var atk_reason: String = "Ataque de %s" % definition.display_name
		if player.has_method(&"take_damage"):
			player.call(&"take_damage", bite_damage, atk_reason, true)
		elif player.has_method(&"apply_damage"):
			player.call(&"apply_damage", bite_damage, atk_reason)

	apply_central_impulse(-push_dir * (2.5 * mass))


func _resolve_player_bite_damage() -> float:
	if player_attack_damage >= 0.0:
		return player_attack_damage
	if definition == null or definition.behavior_type == CreatureDefinition.BehaviorType.CURIOUS_GRAZER:
		return 0.0
	if "attack_player_damage" in definition:
		return maxf(0.0, float(definition.get(&"attack_player_damage")))
	return clampf(definition.attack_player_jolt * 2.2 + definition.craft_attack_severity * 1.2, 12.0, 40.0)


func _steer_toward(target_pos: Vector3, speed: float, delta: float, stop_distance: float) -> void:
	var to_target := target_pos - global_position
	var dist := to_target.length()
	if dist <= stop_distance:
		return
	var dir := to_target / dist
	var desired_vel := dir * speed
	# Usa força em vez de sobrescrever linear_velocity para nunca anular impulsos (knockback/desentupidor)
	apply_central_force((desired_vel - linear_velocity) * mass * 4.2)

	if dir.length_squared() > 0.01:
		var flat_target := global_position + dir
		var up_ref := Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
		var target_basis := Transform3D(Basis.IDENTITY, global_position).looking_at(flat_target, up_ref).basis
		global_basis = global_basis.slerp(target_basis, clampf(delta * 5.0, 0.0, 1.0))


func _find_nearest_lure() -> Node3D:
	if definition.prefers_lure_group == &"":
		return null
	var best: Node3D = null
	var best_sq := definition.lure_detection_radius * definition.lure_detection_radius
	for n in get_tree().get_nodes_in_group(definition.prefers_lure_group):
		if n is Node3D and is_instance_valid(n):
			var d_sq := global_position.distance_squared_to((n as Node3D).global_position)
			if d_sq <= best_sq:
				best_sq = d_sq
				best = n as Node3D
	return best


func _find_nearest_craft() -> Node3D:
	var best: Node3D = null
	var max_r := definition.detection_radius * 1.35
	var best_sq := max_r * max_r
	for n in get_tree().get_nodes_in_group(&"craft_bodies"):
		if not (n is Node3D) or not is_instance_valid(n):
			continue
		var d_sq := global_position.distance_squared_to((n as Node3D).global_position)
		if d_sq <= best_sq:
			best_sq = d_sq
			best = n as Node3D
	return best


func _try_attack_craft(craft: Node3D, now: float) -> void:
	if now < _next_attack_sec:
		return
	_next_attack_sec = now + maxf(0.8, definition.attack_cooldown_sec * 1.25)
	_play_preset_sfx(definition.aggro_sound_preset)

	var normal := (global_position - craft.global_position).normalized()
	if normal.length_squared() < 0.01:
		normal = Vector3.FORWARD
	var severity := maxf(1.5, definition.craft_attack_severity)
	for child in craft.find_children("*", "Node", true, false):
		if child.has_method(&"trigger_localized_impact"):
			child.call(&"trigger_localized_impact", null, global_position, normal, severity)
			break
	apply_central_impulse(normal * (3.5 * mass))


func _find_nearest_swimmer() -> Node3D:
	var best: Node3D = null
	var best_sq: float = definition.detection_radius * definition.detection_radius
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		if not (n is Node3D) or not is_instance_valid(n):
			continue
		if "is_downed" in n and bool(n.get(&"is_downed")):
			continue
		if "current_locomotion_mode" in n and n.get(&"current_locomotion_mode") == &"walk":
			continue
		var d_sq: float = global_position.distance_squared_to((n as Node3D).global_position)
		if d_sq <= best_sq:
			best_sq = d_sq
			best = n as Node3D
	return best


func _on_health_depleted() -> void:
	if _is_defeated:
		return
	_is_defeated = true
	if definition != null:
		_play_preset_sfx(definition.death_sound_preset)
		if _is_authoritative():
			_spawn_loot_drops()
		defeated.emit(definition.creature_id, global_position)
	collision_layer = 0
	collision_mask = 0
	visible = false
	call_deferred(&"queue_free")


func _spawn_loot_drops() -> void:
	if definition == null or definition.drop_loot_scenes.is_empty():
		return
	var parent_target := get_tree().current_scene
	if parent_target == null:
		parent_target = get_parent()
	if parent_target == null:
		return

	var count := randi_range(maxi(0, definition.drop_count_min), maxi(definition.drop_count_min, definition.drop_count_max))
	for i in count:
		var scene := definition.drop_loot_scenes[randi() % definition.drop_loot_scenes.size()]
		if scene == null:
			continue
		var loot := scene.instantiate() as Node3D
		if loot == null:
			continue
		loot.set_meta(&"_dynamic_sync", true)
		parent_target.add_child(loot)
		loot.global_position = global_position + Vector3(randf_range(-0.35, 0.35), randf_range(-0.1, 0.3), randf_range(-0.35, 0.35))
		if loot is RigidBody3D:
			(loot as RigidBody3D).apply_central_impulse(Vector3(randf_range(-2.5, 2.5), randf_range(1.0, 3.0), randf_range(-2.5, 2.5)))


func _update_visual_feedback(now: float) -> void:
	if pin_indicator_node != null:
		pin_indicator_node.visible = now < _pin_until_sec
	if visual_root != null:
		if now < _hit_flash_until_sec:
			visual_root.scale = Vector3(1.18, 0.84, 1.18)
		else:
			var wobble := sin(now * (3.0 if current_state == AIState.PATROL else 7.5)) * 0.05
			visual_root.scale = Vector3(1.0 + wobble, 1.0 - wobble * 0.5, 1.0)


func _set_state(next_state: AIState) -> void:
	if current_state != next_state:
		current_state = next_state
		state_changed.emit(int(next_state))


func _play_preset_sfx(preset: StringName) -> void:
	if body_sound != null and preset != &"":
		body_sound.stream = ProceduralSoundLibrary.get_stream(preset, false)
		body_sound.play_sfx()


func _is_authoritative() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()
