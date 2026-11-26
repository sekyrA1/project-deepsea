class_name CraftPilotSeat3D
extends Node
## Posto de Pilotagem modular desacoplado.
## Conecta qualquer Interactable3D a qualquer CraftThruster3D para que um personagem
## possa assumir/soltar o controle do veículo sem acoplar o script do jogador ao veículo.

signal pilot_entered(pilot: Node)
signal pilot_exited(pilot: Node)
signal steering_changed(signed_steer: float)
signal throttle_changed(signed_throttle: float)

@export var thruster: CraftThruster3D
@export var interactable: Interactable3D
@export var pilot_stand_marker: Marker3D
@export var wheel_grip_left: Node3D
@export var wheel_grip_right: Node3D
@export var throttle_grip: Node3D
@export var auto_zero_inputs_on_exit: bool = false

var current_pilot: Node = null
var _current_throttle: float = 0.0


func _ready() -> void:
	if interactable != null:
		interactable.require_empty_hand = true
		interactable.interaction_completed.connect(_on_interact_completed)


func _on_interact_completed(interactor: Node) -> void:
	var candidate := interactor.get("owner_body") if "owner_body" in interactor else interactor
	if candidate == null:
		candidate = interactor

	if current_pilot == candidate:
		exit_seat()
	elif current_pilot == null:
		enter_seat(candidate)


func enter_seat(pilot: Node) -> void:
	if current_pilot != null or pilot == null:
		return
	current_pilot = pilot
	if pilot is Node3D and pilot_stand_marker != null:
		var p3d := pilot as Node3D
		p3d.global_position = Vector3(
			pilot_stand_marker.global_position.x,
			p3d.global_position.y,
			pilot_stand_marker.global_position.z
		)
	if pilot.has_method("bind_pilot_seat"):
		pilot.call("bind_pilot_seat", self)
	if interactable != null:
		interactable.action_prompt = "Largar Manche"
	pilot_entered.emit(pilot)


func exit_seat() -> void:
	if current_pilot == null:
		return
	var prev := current_pilot
	current_pilot = null
	if prev.has_method("unbind_pilot_seat"):
		prev.call("unbind_pilot_seat", self)
	if auto_zero_inputs_on_exit and thruster != null:
		set_pilot_inputs(0.0, 0.0, 0.0)
	if interactable != null:
		interactable.action_prompt = "Pilotar Veículo"
	pilot_exited.emit(prev)


func set_pilot_inputs(throttle: float, steer: float, vertical: float) -> void:
	_current_throttle = clampf(throttle, -1.0, 1.0)
	var clamped_steer := clampf(steer, -1.0, 1.0)
	var clamped_vert := clampf(vertical, -1.0, 1.0)
	if thruster != null:
		thruster.throttle_input = _current_throttle
		thruster.steer_input = clamped_steer
		thruster.vertical_input = clamped_vert
	steering_changed.emit(clamped_steer)
	throttle_changed.emit(_current_throttle)


func get_wheel_grip_transforms() -> Dictionary:
	if wheel_grip_left == null or wheel_grip_right == null:
		return {}
	if not is_instance_valid(wheel_grip_left) or not is_instance_valid(wheel_grip_right):
		return {}
	var hub_center := (wheel_grip_left.global_position + wheel_grip_right.global_position) * 0.5
	var parent_node := wheel_grip_left.get_parent()
	if parent_node is Node3D:
		hub_center = (parent_node as Node3D).global_position
	var res := {
		"left": wheel_grip_left.global_transform,
		"right": wheel_grip_right.global_transform,
		"hub_center": hub_center,
		"throttle_active": absf(_current_throttle) > 0.08,
	}
	if throttle_grip != null and is_instance_valid(throttle_grip):
		res["throttle_grip"] = throttle_grip.global_transform
	return res
