class_name CraftPeriscope3D
extends Node3D
## Periscópio modular de 360 graus desacoplado.
## Conecta qualquer Interactable3D a uma câmera elevada externa giratória (360° yaw + pitch + zoom).

signal periscope_entered(user: Node)
signal periscope_exited(user: Node)
signal look_changed(bearing_deg: float, pitch_deg: float, fov_deg: float)

@export var interactable: Interactable3D
@export var periscope_camera: Camera3D
@export var head_yaw_pivot: Node3D
@export var head_pitch_pivot: Node3D
@export var eyepiece_pivot: Node3D
@export var min_pitch_deg: float = -55.0
@export var max_pitch_deg: float = 45.0
@export var default_fov_deg: float = 55.0
@export var min_fov_deg: float = 18.0
@export var max_fov_deg: float = 75.0
@export var zoom_step_deg: float = 5.0

var current_user: Node = null
var _yaw_rad: float = 0.0
var _pitch_rad: float = 0.0
var _fov_deg: float = 55.0
var _prev_camera: Camera3D = null


func _ready() -> void:
	_fov_deg = clampf(default_fov_deg, min_fov_deg, max_fov_deg)
	if periscope_camera != null:
		periscope_camera.fov = _fov_deg
		periscope_camera.current = false
	if interactable != null:
		interactable.require_empty_hand = false
		interactable.interaction_completed.connect(_on_interact_completed)
	_apply_rig_transforms()


func _on_interact_completed(interactor: Node) -> void:
	var candidate: Node = interactor.get("owner_body") if "owner_body" in interactor else interactor
	if candidate == null:
		candidate = interactor
	if current_user == candidate:
		exit_periscope()
	elif current_user == null:
		enter_periscope(candidate)


func enter_periscope(user: Node) -> bool:
	if user == null or (current_user != null and current_user != user):
		return false
	current_user = user
	if periscope_camera != null:
		var vp := get_viewport()
		if vp != null:
			_prev_camera = vp.get_camera_3d()
		periscope_camera.fov = _fov_deg
		periscope_camera.current = true
	if user.has_method("bind_periscope"):
		user.call("bind_periscope", self)
	if interactable != null:
		interactable.action_prompt = "Sair do Periscópio"
	_apply_rig_transforms()
	periscope_entered.emit(user)
	return true


func exit_periscope() -> void:
	if current_user == null:
		return
	var prev := current_user
	current_user = null
	if periscope_camera != null:
		periscope_camera.current = false
	if _prev_camera != null and is_instance_valid(_prev_camera):
		_prev_camera.current = true
	_prev_camera = null
	if prev.has_method("unbind_periscope"):
		prev.call("unbind_periscope", self)
	if interactable != null:
		interactable.action_prompt = "Usar Periscópio 360°"
	periscope_exited.emit(prev)


func apply_look_delta(dyaw_rad: float, dpitch_rad: float) -> void:
	_yaw_rad = wrapf(_yaw_rad + dyaw_rad, -PI, PI)
	_pitch_rad = clampf(_pitch_rad + dpitch_rad, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))
	_apply_rig_transforms()


func adjust_zoom(delta_steps: float) -> void:
	_fov_deg = clampf(_fov_deg - delta_steps * zoom_step_deg, min_fov_deg, max_fov_deg)
	if periscope_camera != null:
		periscope_camera.fov = _fov_deg
	look_changed.emit(get_bearing_deg(), rad_to_deg(_pitch_rad), _fov_deg)


func get_bearing_deg() -> float:
	return fposmod(-rad_to_deg(_yaw_rad), 360.0)


func get_fov_deg() -> float:
	return _fov_deg


func _apply_rig_transforms() -> void:
	if head_yaw_pivot != null:
		head_yaw_pivot.rotation.y = _yaw_rad
	if eyepiece_pivot != null:
		eyepiece_pivot.rotation.y = _yaw_rad
	if head_pitch_pivot != null:
		head_pitch_pivot.rotation.x = _pitch_rad
	look_changed.emit(get_bearing_deg(), rad_to_deg(_pitch_rad), _fov_deg)
