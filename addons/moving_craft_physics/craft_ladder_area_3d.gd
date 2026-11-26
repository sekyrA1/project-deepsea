class_name CraftLadderArea3D
extends Area3D
## Volume modular de escada 3D dentro de um veículo em movimento.
## Quando ativo e um personagem (ModularFPCharacter) entra na área, habilita subida/descida vertical.

@export var is_ladder_active: bool = true:
	set(value):
		if is_ladder_active == value:
			return
		is_ladder_active = value
		_sync_ladder_state()

var _bodies_inside: Array[Node3D] = []


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_sync_ladder_state()


func set_ladder_active(active: bool) -> void:
	is_ladder_active = active


func _sync_ladder_state() -> void:
	set_deferred(&"monitoring", is_ladder_active)
	for child in get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).set_deferred(&"disabled", not is_ladder_active)
	if not is_ladder_active:
		for body in _bodies_inside:
			if is_instance_valid(body) and body.has_method("exit_ladder"):
				body.call("exit_ladder")
		_bodies_inside.clear()


func _on_body_entered(body: Node3D) -> void:
	if not is_ladder_active or _bodies_inside.has(body):
		return
	_bodies_inside.append(body)
	if body.has_method("enter_ladder"):
		body.call("enter_ladder")


func _on_body_exited(body: Node3D) -> void:
	if _bodies_inside.has(body):
		_bodies_inside.erase(body)
		if body.has_method("exit_ladder"):
			body.call("exit_ladder")
