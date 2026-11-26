class_name ProceduralPartAnimator3D
extends Node
## Anima qualquer sub-malha de um arquivo .glb (Ponteiro de Manômetro, Volante, Alavanca,
## Porta de Escotilha, Nível de Água ou Hélice) sem precisar criar AnimationPlayer por asset!
## Basta apontar para o Node3D da sub-malha e definir os limites de rotação ou posição.

enum Mode {
	INTERPOLATE_ROTATION_DEGREES,
	INTERPOLATE_POSITION,
	CONTINUOUS_SPIN_DEGREES_PER_SEC,
}

@export var target_mesh_node: Node3D
@export var mode: Mode = Mode.INTERPOLATE_ROTATION_DEGREES
@export var min_vector: Vector3 = Vector3.ZERO
@export var max_vector: Vector3 = Vector3(0, 0, -180)
@export var smoothing_speed: float = 10.0

@export_group("Auto-Binding Modular (Opcional)")
@export var bind_resource_id: StringName = &""
@export var bind_thruster_speed: bool = false

var current_ratio: float = 0.0
var _pulse_timer: float = 0.0


func set_ratio(ratio: float) -> void:
	current_ratio = clampf(ratio, 0.0, 1.0)


func set_signed_ratio(signed_value: float) -> void:
	set_ratio((signed_value + 1.0) * 0.5)


func set_active_bool(is_active: bool) -> void:
	set_ratio(1.0 if is_active else 0.0)


func pulse_active(_arg: Variant = null) -> void:
	set_ratio(1.0)
	_pulse_timer = 0.28


func on_resource_value_changed(_current: float, _max: float, ratio: float) -> void:
	set_ratio(ratio)


func _process(delta: float) -> void:
	if target_mesh_node is PhysicsBody3D:
		return
	_step_animation(delta)


func _physics_process(delta: float) -> void:
	if not (target_mesh_node is PhysicsBody3D):
		return
	_step_animation(delta)


func _step_animation(delta: float) -> void:
	if _pulse_timer > 0.0:
		_pulse_timer -= delta
		if _pulse_timer <= 0.0:
			set_ratio(0.0)
	if target_mesh_node == null:
		return

	match mode:
		Mode.INTERPOLATE_ROTATION_DEGREES:
			var target_rot := min_vector.lerp(max_vector, current_ratio)
			target_mesh_node.rotation_degrees = target_mesh_node.rotation_degrees.lerp(
				target_rot, clampf(delta * smoothing_speed, 0.0, 1.0)
			)
		Mode.INTERPOLATE_POSITION:
			var target_pos := min_vector.lerp(max_vector, current_ratio)
			target_mesh_node.position = target_mesh_node.position.lerp(
				target_pos, clampf(delta * smoothing_speed, 0.0, 1.0)
			)
		Mode.CONTINUOUS_SPIN_DEGREES_PER_SEC:
			target_mesh_node.rotation_degrees += max_vector * current_ratio * delta
