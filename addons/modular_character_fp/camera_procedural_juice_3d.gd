class_name CameraProceduralJuice3D
extends Node
## Componente reutilizável para câmeras em 1ª pessoa:
## Adiciona Screen Shake (Trauma), Headbob ao andar e Inércia/Tilt nas curvas.

@export var target_camera: Camera3D
@export var max_roll_shake_deg: float = 10.0
@export var max_pitch_shake_deg: float = 6.0
@export var trauma_decay_rate: float = 1.6
@export var headbob_frequency: float = 2.2
@export var headbob_amplitude: float = 0.035

var trauma: float = 0.0
var _bob_time: float = 0.0
var _base_camera_pos: Vector3 = Vector3.ZERO


func _ready() -> void:
	if target_camera != null:
		_base_camera_pos = target_camera.position


func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)


func update_camera_juice(delta: float, horizontal_speed: float, is_grounded: bool) -> void:
	if target_camera == null:
		return

	if trauma > 0.0:
		trauma = maxf(0.0, trauma - trauma_decay_rate * delta)
		var shake := trauma * trauma
		target_camera.rotation_degrees.z = randf_range(-max_roll_shake_deg, max_roll_shake_deg) * shake
	else:
		target_camera.rotation_degrees.z = lerpf(target_camera.rotation_degrees.z, 0.0, delta * 10.0)

	if is_grounded and horizontal_speed > 0.4:
		_bob_time += delta * horizontal_speed * headbob_frequency
		var offset_y := sin(_bob_time) * headbob_amplitude
		target_camera.position = _base_camera_pos + Vector3(0.0, offset_y, 0.0)
	else:
		target_camera.position = target_camera.position.lerp(_base_camera_pos, delta * 8.0)
