class_name CraftThruster3D
extends Node
## Controlador de propulsão hidrodinâmica modular para QUALQUER veículo (Submarino, Dirigível, Barco).
## Modela empuxo vs. arrasto (drag) linear e angular na água/ar, conectado aos ResourceContainerNodes.

signal speed_ratio_changed(ratio: float)
signal propulsion_jammed_changed(is_jammed: bool)

@export var craft_body: PhysicsBody3D
@export var environment_zone: PhysicsEnvironmentZone3D
@export var power_source_container: ResourceContainerNode
@export var ballast_weight_container: ResourceContainerNode
@export var impact_propagator: CraftImpactPropagator3D
@export var propulsion_jam_module: HealthComponent
@export var grid_assembler: GridCraftAssembler3D

@export_group("Propulsão Modular por Posição")
@export var single_thruster_linear_accel: float = 8.5
@export var single_thruster_reverse_ratio: float = 0.65
@export var single_thruster_torque_factor: float = 0.55
@export var base_fin_turn_accel: float = 0.55
@export var base_ballast_vertical_accel: float = 4.5

@export_group("Propulsão Linear e Drag do Meio")
@export var forward_thrust_accel: float = 16.0
@export var reverse_thrust_accel: float = 9.5
@export var water_linear_drag: float = 1.8
@export var water_lateral_drag: float = 9.0
@export var vertical_thrust_accel: float = 12.0
@export var water_vertical_drag: float = 3.2
@export var max_ballast_sink_accel: float = 8.0

@export_group("Direção e Drag Angular (Leme)")
@export var angular_turn_accel: float = 2.2
@export var water_angular_drag: float = 3.8
@export var steering_response_speed: float = 4.0
@export var min_speed_for_full_turn: float = 3.5

@export_group("Colisão e Superfície")
@export var min_impact_speed_for_jolt: float = 3.4
@export var collision_bounce_factor: float = 0.45
@export var enforce_ocean_surface: bool = true
@export var ocean_surface_y: float = 120.0

var throttle_input: float = 0.0
var steer_input: float = 0.0
var vertical_input: float = 0.0
var velocity: Vector3 = Vector3.ZERO
var angular_velocity_y: float = 0.0
var external_current_accel: Vector3 = Vector3.ZERO

var _current_steer: float = 0.0
var _impact_cooldown: float = 0.0
var _was_propulsion_jammed: bool = false


func set_external_current(accel: Vector3) -> void:
	external_current_accel = accel


func is_propulsion_jammed() -> bool:
	return propulsion_jam_module != null and propulsion_jam_module.is_depleted()


func _physics_process(delta: float) -> void:
	if craft_body == null:
		return

	if _impact_cooldown > 0.0:
		_impact_cooldown = maxf(0.0, _impact_cooldown - delta)

	var jammed := is_propulsion_jammed()
	if jammed != _was_propulsion_jammed:
		_was_propulsion_jammed = jammed
		propulsion_jammed_changed.emit(jammed)

	var efficiency := 1.0
	if jammed:
		efficiency = 0.0
	elif power_source_container != null:
		efficiency = clampf(power_source_container.get_ratio() * 1.5, 0.0, 1.25)

	var weight_ratio := 0.0
	if ballast_weight_container != null:
		weight_ratio = ballast_weight_container.get_ratio()

	var forward := -craft_body.global_transform.basis.z
	var right := craft_body.global_transform.basis.x
	var current_forward_speed := velocity.dot(forward)
	var current_lateral_speed := velocity.dot(right)

	_current_steer = move_toward(_current_steer, steer_input, steering_response_speed * delta)
	var speed_turn_factor := clampf(current_forward_speed / maxf(min_speed_for_full_turn, 0.1), -1.0, 1.0)

	var next_forward_speed := current_forward_speed
	var next_lateral_speed := current_lateral_speed
	var next_y := velocity.y
	var delta_yaw := 0.0

	if grid_assembler != null:
		var mounted := grid_assembler.get_active_mounted_thrusters()
		var com_local := grid_assembler.get_geometric_center_of_mass_local()
		var cell_size := grid_assembler.get_cell_size()
		var total_local_accel := Vector3.ZERO
		var total_yaw_torque := 0.0

		for mt in mounted:
			var mt_coord: Vector3i = mt.get("grid_coord")
			var cell_node := grid_assembler.get_cell_node(mt_coord)
			var cell_pos := cell_node.position if cell_node != null else grid_assembler.grid_coord_to_local_pos(mt_coord)
			var force_pt: Vector3 = mt.call("get_local_force_point", cell_pos, cell_size)
			var r: Vector3 = force_pt - com_local
			var d: Vector3 = mt.call("get_local_thrust_direction")

			var unit_tau_y: float = r.z * d.x - r.x * d.z
			var linear_cmd: float = (-d.z) * throttle_input + d.y * vertical_input
			var steer_cmd := 0.0
			if absf(unit_tau_y) > 0.25:
				steer_cmd = clampf(unit_tau_y / 1.8, -1.0, 1.0) * _current_steer
			elif absf(d.x) > 0.5:
				steer_cmd = (-d.x) * _current_steer * 0.5

			var activation := clampf(linear_cmd + steer_cmd, -1.0, 1.0)
			mt.set("current_activation", activation * efficiency)

			var accel_mag := single_thruster_linear_accel * (1.0 if activation >= 0.0 else single_thruster_reverse_ratio)
			var f_local: Vector3 = d * (activation * accel_mag * efficiency)
			total_local_accel += f_local
			total_yaw_torque += (r.z * f_local.x - r.x * f_local.z) * single_thruster_torque_factor

		# 1. Dinâmica Angular com torque físico real + leme hidrodinâmico de apoio
		var fin_torque := _current_steer * base_fin_turn_accel * speed_turn_factor * efficiency
		angular_velocity_y += (total_yaw_torque + fin_torque) * delta
		angular_velocity_y *= exp(-water_angular_drag * delta)
		if absf(angular_velocity_y) < 0.001 and is_zero_approx(_current_steer) and absf(total_yaw_torque) < 0.001:
			angular_velocity_y = 0.0

		delta_yaw = angular_velocity_y * delta
		if not is_zero_approx(delta_yaw):
			craft_body.rotate_y(delta_yaw)
			forward = -craft_body.global_transform.basis.z
			right = craft_body.global_transform.basis.x

		# 2. Dinâmica Linear com Drag da Água (Avante/Ré, Lateral e Vertical + Lastro)
		var forward_accel := -total_local_accel.z
		var lateral_accel := total_local_accel.x
		var ballast_vertical := (vertical_input * base_ballast_vertical_accel * efficiency) - (weight_ratio * max_ballast_sink_accel)
		var vertical_accel := total_local_accel.y + ballast_vertical

		next_forward_speed = (current_forward_speed + forward_accel * delta) * exp(-water_linear_drag * delta)
		next_lateral_speed = (current_lateral_speed + lateral_accel * delta) * exp(-water_lateral_drag * delta)
		next_y = (velocity.y + vertical_accel * delta) * exp(-water_vertical_drag * delta)
	else:
		# Modo legado sem GridCraftAssembler3D
		var angular_torque := _current_steer * angular_turn_accel * speed_turn_factor
		angular_velocity_y += angular_torque * delta
		angular_velocity_y *= exp(-water_angular_drag * delta)
		if absf(angular_velocity_y) < 0.001 and is_zero_approx(_current_steer):
			angular_velocity_y = 0.0

		delta_yaw = angular_velocity_y * delta
		if not is_zero_approx(delta_yaw):
			craft_body.rotate_y(delta_yaw)
			forward = -craft_body.global_transform.basis.z
			right = craft_body.global_transform.basis.x

		var thrust_accel := forward_thrust_accel if throttle_input >= 0.0 else reverse_thrust_accel
		next_forward_speed = (current_forward_speed + (throttle_input * thrust_accel * efficiency * delta)) * exp(-water_linear_drag * delta)
		next_lateral_speed = current_lateral_speed * exp(-water_lateral_drag * delta)
		var vertical_accel_leg := (vertical_input * vertical_thrust_accel * efficiency) - (weight_ratio * max_ballast_sink_accel)
		next_y = (velocity.y + vertical_accel_leg * delta) * exp(-water_vertical_drag * delta)

	velocity = (forward * next_forward_speed) + (right * next_lateral_speed) + Vector3(0.0, next_y, 0.0)
	if not external_current_accel.is_zero_approx():
		velocity += external_current_accel * delta

	# Limite real da superficie do oceano: o submarino emerge a torre, mas nao voa acima da agua
	if enforce_ocean_surface and craft_body.global_position.y >= ocean_surface_y - 1.2:
		if velocity.y > 0.0:
			velocity.y = 0.0
		if craft_body.global_position.y > ocean_surface_y - 0.8:
			var over: float = craft_body.global_position.y - (ocean_surface_y - 0.8)
			velocity.y -= clampf(over * 6.0, 0.5, 12.0) * delta

	var motion := velocity * delta
	var prev_pos := craft_body.global_position

	if not motion.is_zero_approx():
		var collision := KinematicCollision3D.new()
		if craft_body.test_move(craft_body.global_transform, motion, collision):
			var normal := collision.get_normal()
			var impact_speed := maxf(0.0, -velocity.dot(normal))
			craft_body.global_position += collision.get_travel()
			var slide_motion := collision.get_remainder().slide(normal)
			if not craft_body.test_move(craft_body.global_transform, slide_motion):
				craft_body.global_position += slide_motion

			velocity = velocity.bounce(normal) * collision_bounce_factor
			angular_velocity_y *= 0.3

			if impact_speed >= min_impact_speed_for_jolt and _impact_cooldown <= 0.0:
				_impact_cooldown = 1.0
				if impact_propagator != null:
					var hit_local_shape := collision.get_local_shape()
					var hit_world_pos := collision.get_position()
					if impact_propagator.has_method("trigger_localized_impact"):
						impact_propagator.trigger_localized_impact(hit_local_shape, hit_world_pos, normal, impact_speed)
					else:
						impact_propagator.trigger_impact(normal, impact_speed)
		else:
			craft_body.global_position += motion

	var actual_delta_pos := craft_body.global_position - prev_pos
	if environment_zone != null:
		environment_zone.carry_occupants(actual_delta_pos, craft_body.global_position, delta_yaw)

	var approx_max_speed := maxf(forward_thrust_accel / maxf(water_linear_drag, 0.1), 0.1)
	var current_speed_ratio := 0.0 if jammed else clampf(velocity.length() / approx_max_speed, 0.0, 1.25)
	speed_ratio_changed.emit(current_speed_ratio)
