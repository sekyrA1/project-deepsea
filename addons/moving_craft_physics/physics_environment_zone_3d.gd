class_name PhysicsEnvironmentZone3D
extends Area3D
## Volume de ambiente físico 100% genérico (serve para Interior de Submarino, Dirigível,
## Nave Espacial, Elevador, Gravidade Zero ou Água).
## Quando um personagem ou RigidBody3D entra/sai, muda seu modo de locomoção e gravidade.

signal occupant_entered(body: Node3D)
signal occupant_exited(body: Node3D)

@export var interior_locomotion_tag: StringName = &"walk"
@export var exterior_locomotion_tag: StringName = &"swim_3d"
@export var interior_gravity_scale: float = 1.0
@export var exterior_gravity_scale: float = 0.15

var occupants: Array[Node3D] = []


func _ready() -> void:
	add_to_group(&"craft_environment_zones")
	body_entered.connect(_on_entered)
	body_exited.connect(_on_exited)


func carry_occupants(delta_pos: Vector3, pivot_pos: Vector3, delta_yaw_rad: float) -> void:
	if delta_pos.is_zero_approx() and is_zero_approx(delta_yaw_rad):
		return
	var is_net_active := multiplayer != null and multiplayer.has_multiplayer_peer()
	var yaw_basis := Basis(Vector3.UP, delta_yaw_rad)
	for body in occupants:
		if not is_instance_valid(body):
			continue
		# Em multiplayer, apenas a autoridade local move o próprio corpo; remotos vêm via sync
		if is_net_active and not body.is_multiplayer_authority():
			continue
		if not is_zero_approx(delta_yaw_rad):
			var offset := body.global_position - pivot_pos
			body.global_position = pivot_pos + (yaw_basis * offset) + delta_pos
			if body.has_method("apply_craft_yaw"):
				body.call("apply_craft_yaw", delta_yaw_rad)
			else:
				body.rotate_y(delta_yaw_rad)
		else:
			body.global_position += delta_pos


func broadcast_jolt_to_occupants(world_impulse: Vector3, trauma: float = 0.5, disarm: bool = false) -> void:
	for body in occupants:
		if not is_instance_valid(body):
			continue
		if body is RigidBody3D:
			body.apply_central_impulse(world_impulse)
		elif body.has_method("apply_external_jolt"):
			body.call("apply_external_jolt", world_impulse, trauma, disarm)
		elif body is CharacterBody3D:
			body.velocity += world_impulse


func _on_entered(body: Node3D) -> void:
	if not occupants.has(body):
		occupants.append(body)
	if body.has_method("set_locomotion_environment"):
		body.call("set_locomotion_environment", interior_locomotion_tag, interior_gravity_scale)
	elif body is RigidBody3D:
		body.gravity_scale = interior_gravity_scale
	occupant_entered.emit(body)


func _on_exited(body: Node3D) -> void:
	occupants.erase(body)
	if is_instance_valid(body) and is_inside_tree():
		for other in get_tree().get_nodes_in_group(&"craft_environment_zones"):
			if other != self and is_instance_valid(other) and other is PhysicsEnvironmentZone3D:
				var oz := other as PhysicsEnvironmentZone3D
				if oz.occupants.has(body):
					if body.has_method("set_locomotion_environment"):
						body.call("set_locomotion_environment", oz.interior_locomotion_tag, oz.interior_gravity_scale)
					elif body is RigidBody3D:
						body.gravity_scale = oz.interior_gravity_scale
					occupant_exited.emit(body)
					return
	if is_instance_valid(body):
		if body.has_method("set_locomotion_environment"):
			body.call("set_locomotion_environment", exterior_locomotion_tag, exterior_gravity_scale)
		elif body is RigidBody3D:
			body.gravity_scale = exterior_gravity_scale
	occupant_exited.emit(body)
