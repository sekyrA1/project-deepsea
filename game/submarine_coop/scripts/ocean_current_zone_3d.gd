class_name OceanCurrentZone3D
extends Area3D
## Corrente marítima lateral que empurra o submarino durante o Ato 3,
## exigindo correção constante de leme para evitar colisão com pilares.

@export var current_velocity: Vector3 = Vector3(2.8, 0.0, 0.0)

var _craft_inside: Node3D = null


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	area_entered.connect(_on_area_entered)
	area_exited.connect(_on_area_exited)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group(&"craft_bodies") or body.name == &"SubmarineCraft":
		_craft_inside = body


func _on_body_exited(body: Node3D) -> void:
	if body == _craft_inside:
		_craft_inside = null


func _on_area_entered(area: Area3D) -> void:
	if area is PhysicsEnvironmentZone3D:
		var craft := area.get_parent() as Node3D
		if craft != null and (craft.is_in_group(&"craft_bodies") or craft.name == &"SubmarineCraft"):
			_craft_inside = craft


func _on_area_exited(area: Area3D) -> void:
	if area is PhysicsEnvironmentZone3D and area.get_parent() == _craft_inside:
		_craft_inside = null


func _physics_process(delta: float) -> void:
	if _craft_inside == null or not is_instance_valid(_craft_inside):
		return
	# Em multiplayer, apenas o Host aplica empurrão físico no submarino
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return

	var push := current_velocity * delta
	var prev_pos := _craft_inside.global_position
	_craft_inside.global_position += push
	for thruster in get_tree().get_nodes_in_group(&"craft_thrusters"):
		if thruster is CraftThruster3D and (thruster as CraftThruster3D).craft_body == _craft_inside:
			var t := thruster as CraftThruster3D
			if t.environment_zone != null:
				t.environment_zone.carry_occupants(push, prev_pos, 0.0)
