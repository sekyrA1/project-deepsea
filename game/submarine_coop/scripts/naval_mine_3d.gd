class_name NavalMine3D
extends Area3D
## Mina naval abissal que detona ao encostar no casco do submarino ou em mergulhadores,
## propagando impacto pesado aos módulos quebráveis e balançando o veículo/jogador.

@export var impact_severity: float = 6.0
@export var explosion_damage_radius: float = 3.4
@export var max_damaged_blocks: int = 3
@export var player_jolt_force: float = 10.0
@export var player_damage_radius: float = 7.5
@export var player_max_damage: float = 55.0
@export var player_min_damage: float = 16.0
@export var disarm_pilot_on_hit: bool = true
@export var explosion_light: OmniLight3D
@export var sphere_mesh: MeshInstance3D
@export var explosion_particles: GPUParticles3D
@export var explosion_smoke_particles: GPUParticles3D
@export var explosion_sound: AudioStreamPlayer3D

var _detonated: bool = false


func _ready() -> void:
	add_to_group(&"radar_hazards")
	body_entered.connect(_on_body_entered)
	area_entered.connect(_on_area_entered)


func _on_body_entered(body: Node3D) -> void:
	if _detonated:
		return
	if _is_remote_client():
		return

	if body.is_in_group(&"craft_bodies") or body is ModularFPCharacter:
		detonate(body)


func _on_area_entered(area: Area3D) -> void:
	if _detonated or _is_remote_client():
		return
	if area is PhysicsEnvironmentZone3D:
		var craft := area.get_parent() as Node3D
		if craft != null and (craft.is_in_group(&"craft_bodies") or craft.name == &"SubmarineCraft"):
			detonate(craft)


func _is_remote_client() -> bool:
	return (
		multiplayer.has_multiplayer_peer()
		and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
		and not multiplayer.is_server()
	)


func detonate(target_body: Node3D = null) -> void:
	if _detonated:
		return
	_detonated = true

	var impulse_dir := Vector3.UP
	if target_body != null:
		impulse_dir = (target_body.global_position - global_position).normalized()
		if impulse_dir.length_squared() < 0.01:
			impulse_dir = Vector3.UP

	# Propaga impacto aos módulos do submarino via CraftImpactPropagator3D
	for thruster in get_tree().get_nodes_in_group(&"craft_thrusters"):
		if thruster is CraftThruster3D:
			var t := thruster as CraftThruster3D
			if target_body == null or target_body == t.craft_body:
				t.velocity -= impulse_dir * 3.5
				if t.impact_propagator != null:
					if t.impact_propagator.has_method("trigger_explosion_at"):
						t.impact_propagator.trigger_explosion_at(
							global_position,
							impulse_dir,
							impact_severity,
							explosion_damage_radius,
							max_damaged_blocks
						)
					else:
						t.impact_propagator.trigger_impact(impulse_dir, impact_severity)

	if target_body is ModularFPCharacter:
		(target_body as ModularFPCharacter).apply_external_jolt(
			impulse_dir * player_jolt_force,
			0.85,
			disarm_pilot_on_hit
		)

	_apply_blast_shockwave_to_players(target_body)

	_play_detonation_vfx()
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		_rpc_detonate_vfx.rpc()

	var tmr := get_tree().create_timer(1.35)
	tmr.timeout.connect(queue_free)


func _apply_blast_shockwave_to_players(direct_target: Node3D) -> void:
	if not is_inside_tree():
		return
	var radius: float = maxf(player_damage_radius, 0.5)
	for raw_player: Node in get_tree().get_nodes_in_group(&"players"):
		if not (raw_player is Node3D) or not is_instance_valid(raw_player):
			continue
		var player: Node3D = raw_player as Node3D
		var is_direct: bool = (player == direct_target)
		var dist: float = global_position.distance_to(player.global_position)
		if not is_direct and dist > radius:
			continue

		var in_walk_mode: bool = "current_locomotion_mode" in player and player.get(&"current_locomotion_mode") == &"walk"
		if not is_direct and in_walk_mode and _is_player_inside_env_zone(player):
			continue

		var away: Vector3 = (player.global_position - global_position).normalized()
		if away.length_squared() < 0.01:
			away = Vector3.UP

		var falloff: float = 1.0 if is_direct else clampf(1.0 - (dist / radius), 0.0, 1.0)
		var dmg: float = lerpf(player_min_damage, player_max_damage, falloff)
		if not is_direct and player.has_method(&"apply_external_jolt"):
			player.call(
				&"apply_external_jolt",
				away * (player_jolt_force * lerpf(0.35, 1.0, falloff)),
				clampf(0.85 * falloff, 0.2, 0.85),
				disarm_pilot_on_hit and falloff > 0.5
			)
		if player.has_method(&"take_damage"):
			player.call(&"take_damage", dmg, "Explosão de mina naval", true)
		elif player.has_method(&"apply_damage"):
			player.call(&"apply_damage", dmg, "Explosão de mina naval")


func _is_player_inside_env_zone(player: Node3D) -> bool:
	if not is_inside_tree():
		return false
	for raw_zone: Node in get_tree().get_nodes_in_group(&"craft_environment_zones"):
		if raw_zone is PhysicsEnvironmentZone3D:
			var zone: PhysicsEnvironmentZone3D = raw_zone as PhysicsEnvironmentZone3D
			if zone.occupants.has(player):
				return true
	return false


@rpc("authority", "call_remote", "reliable")
func _rpc_detonate_vfx() -> void:
	if _detonated:
		return
	_detonated = true
	_play_detonation_vfx()
	var tmr := get_tree().create_timer(1.35)
	tmr.timeout.connect(queue_free)


func _play_detonation_vfx() -> void:
	set_deferred(&"monitoring", false)
	if sphere_mesh != null:
		sphere_mesh.visible = false
	if explosion_light != null:
		explosion_light.light_color = Color(1.0, 0.45, 0.1)
		explosion_light.light_energy = 14.0
		explosion_light.omni_range = 20.0
		var tw := create_tween()
		tw.tween_property(explosion_light, "light_energy", 0.0, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if explosion_particles != null:
		explosion_particles.restart()
		explosion_particles.emitting = true
	if explosion_smoke_particles != null:
		explosion_smoke_particles.restart()
		explosion_smoke_particles.emitting = true
	if explosion_sound != null:
		explosion_sound.play()
