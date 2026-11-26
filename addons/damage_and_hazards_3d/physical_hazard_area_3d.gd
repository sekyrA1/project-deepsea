class_name PhysicalHazardArea3D
extends Area3D
## Zona física universal para Jatos de Vapor, Vento Forte, Descompressão de Airlock,
## Correnteza Subaquática ou Explosões.

@export var is_hazard_active: bool = false:
	set(value):
		is_hazard_active = value
		set_deferred(&"monitoring", value)

@export var local_force_direction: Vector3 = Vector3(0, 0, -1)
@export var push_acceleration: float = 16.0
@export var disarm_held_items: bool = true
@export var camera_trauma: float = 0.35
@export var jolt_cooldown_sec: float = 0.65
@export var player_damage: float = -1.0 # < 0 auto-calcula por intensidade; >= 0 usa valor explícito
@export var damage_reason: String = ""

var _cooldowns_by_id: Dictionary = {}


func activate_hazard() -> void:
	is_hazard_active = true


func deactivate_hazard() -> void:
	is_hazard_active = false


func set_is_hazard_active(active: bool) -> void:
	is_hazard_active = active


func _physics_process(delta: float) -> void:
	if not is_hazard_active or not monitoring:
		return

	var now: float = Time.get_ticks_msec() * 0.001
	var world_dir: Vector3 = (global_transform.basis * local_force_direction).normalized()

	for body: Node3D in get_overlapping_bodies():
		if body is RigidBody3D:
			(body as RigidBody3D).apply_central_force(world_dir * push_acceleration * 2.5)
		elif body is CharacterBody3D:
			var cb: CharacterBody3D = body as CharacterBody3D
			if "is_downed" in cb and bool(cb.get(&"is_downed")):
				continue
			cb.velocity += world_dir * push_acceleration * delta * 5.0
			var id: int = cb.get_instance_id()
			var next_allowed: float = float(_cooldowns_by_id.get(id, 0.0))
			if now >= next_allowed:
				_cooldowns_by_id[id] = now + jolt_cooldown_sec
				if cb.has_method(&"apply_external_jolt"):
					cb.call(&"apply_external_jolt", world_dir * push_acceleration * 0.35, camera_trauma, disarm_held_items)
				_try_damage_character(cb)


func _try_damage_character(body: Node3D) -> void:
	if body == null or not is_instance_valid(body):
		return
	if body.is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		var peer: MultiplayerPeer = multiplayer.multiplayer_peer
		if peer != null and not (peer is OfflineMultiplayerPeer) and not body.is_multiplayer_authority():
			return
	var dmg: float = _resolve_player_damage()
	if dmg <= 0.0:
		return
	var reason: String = _resolve_damage_reason()
	if body.has_method(&"take_damage"):
		body.call(&"take_damage", dmg, reason)
	elif body.has_method(&"apply_damage"):
		body.call(&"apply_damage", dmg, reason)


func _resolve_player_damage() -> float:
	if player_damage >= 0.0:
		return player_damage
	if push_acceleration < 2.0 and camera_trauma <= 0.05:
		return 0.0
	return clampf(push_acceleration * 0.75, 4.0, 22.0)


func _resolve_damage_reason() -> String:
	if not damage_reason.is_empty():
		return damage_reason
	if disarm_held_items or push_acceleration >= 12.0:
		return "Jato de vapor escaldante"
	return "Ruptura no casco"
