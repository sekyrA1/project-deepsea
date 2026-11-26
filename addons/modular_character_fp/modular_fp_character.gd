class_name ModularFPCharacter
extends CharacterBody3D
## Controlador de Personagem 1ª Pessoa Modular reutilizável em qualquer jogo.
## Troca automaticamente entre Andar (&"walk") e Nadar/Voar 3D (&"swim_3d" / &"zero_g")
## ao entrar/sair de uma PhysicsEnvironmentZone3D.

signal locomotion_mode_changed(new_mode: StringName)
signal jolted(impulse: Vector3, disarmed: bool)
signal pilot_seat_bound(seat: Node)
signal pilot_seat_unbound(seat: Node)
signal periscope_bound(periscope: Node)
signal periscope_unbound(periscope: Node)
signal downed_state_changed(is_downed_now: bool)

@export_group("Referências Modulares")
@export var head_pivot: Node3D
@export var camera_juice: CameraProceduralJuice3D
@export var hand_holder: PhysicsHandHolder3D
@export var third_person_helmet_mesh: Node3D
@export var vitals: Node

@export_group("Movimento Padrão (Walk)")
@export var walk_speed: float = 5.2
@export var walk_acceleration: float = 28.0
@export var jump_velocity: float = 4.5
@export var ladder_climb_speed: float = 4.0

@export_group("Movimento Fluido 3D (Nado / EVA Espacial)")
@export var swim_speed: float = 4.2
@export var swim_acceleration: float = 6.0
@export var swim_water_drag: float = 3.0

var current_locomotion_mode: StringName = &"walk"
var gravity_multiplier: float = 1.0
var look_pitch_rad: float = 0.0
var is_downed: bool = false
var _ladder_overlap_count: int = 0


func _ready() -> void:
	add_to_group(&"players")
	_resolve_vitals()


func _resolve_vitals() -> Node:
	if vitals != null and is_instance_valid(vitals):
		return vitals
	for child: Node in get_children():
		if child.is_in_group(&"player_vitals") or child.name == &"PlayerVitals3D":
			vitals = child
			return vitals
	return null


func set_downed(downed_now: bool) -> void:
	if is_downed == downed_now:
		return
	is_downed = downed_now
	downed_state_changed.emit(is_downed)


func take_damage(amount: float, reason: String = "", server_authoritative: bool = false) -> void:
	var v: Node = _resolve_vitals()
	if v != null and v.has_method(&"take_damage"):
		v.call(&"take_damage", amount, reason, server_authoritative)


func apply_damage(amount: float, reason: String = "", server_authoritative: bool = false) -> void:
	take_damage(amount, reason, server_authoritative)


func is_coop_session() -> bool:
	var v: Node = _resolve_vitals()
	if v != null and v.has_method(&"is_coop_session"):
		return bool(v.call(&"is_coop_session"))
	if is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		var peer: MultiplayerPeer = multiplayer.multiplayer_peer
		if peer != null and not (peer is OfflineMultiplayerPeer):
			return true
	if is_inside_tree():
		var root_win: Window = get_tree().root
		if root_win != null and root_win.has_meta(&"is_coop_session"):
			return bool(root_win.get_meta(&"is_coop_session", false))
	return false


func enter_ladder() -> void:
	_ladder_overlap_count += 1


func exit_ladder() -> void:
	_ladder_overlap_count = maxi(0, _ladder_overlap_count - 1)


func is_on_ladder() -> bool:
	return _ladder_overlap_count > 0 and current_locomotion_mode == &"walk"


func set_locomotion_environment(mode_tag: StringName, grav_scale: float) -> void:
	current_locomotion_mode = mode_tag
	gravity_multiplier = grav_scale
	locomotion_mode_changed.emit(current_locomotion_mode)


func bind_pilot_seat(seat: Node) -> void:
	pilot_seat_bound.emit(seat)


func unbind_pilot_seat(seat: Node) -> void:
	pilot_seat_unbound.emit(seat)


func bind_periscope(periscope: Node) -> void:
	periscope_bound.emit(periscope)


func unbind_periscope(periscope: Node) -> void:
	periscope_unbound.emit(periscope)


func apply_external_jolt(world_impulse: Vector3, trauma: float = 0.4, disarm_hand: bool = false) -> void:
	if is_downed:
		return
	velocity += world_impulse
	if camera_juice != null:
		camera_juice.add_trauma(trauma)
	if disarm_hand and hand_holder != null and hand_holder.is_holding_item():
		hand_holder.drop_current_item(velocity)
	jolted.emit(world_impulse, disarm_hand)


func apply_craft_yaw(delta_yaw_rad: float) -> void:
	rotate_y(delta_yaw_rad)


func apply_look_delta(yaw_delta_rad: float, pitch_delta_rad: float) -> void:
	rotate_y(yaw_delta_rad)
	look_pitch_rad = clampf(look_pitch_rad + pitch_delta_rad, deg_to_rad(-85.0), deg_to_rad(85.0))
	if head_pivot != null:
		head_pivot.rotation.x = look_pitch_rad
	# Faz o capacete 3D inclinar junto para os amigos verem para onde você está olhando!
	if third_person_helmet_mesh != null:
		third_person_helmet_mesh.rotation.x = look_pitch_rad


func step_movement(delta: float, input_dir_2d: Vector2, vertical_thrust: float, jump_just_pressed: bool) -> void:
	if is_downed:
		_step_downed(delta)
		move_and_slide()
		_update_downed_camera(delta)
		return

	if current_locomotion_mode == &"walk":
		_step_walk(delta, input_dir_2d, vertical_thrust, jump_just_pressed)
	else:
		_step_fluid_3d(delta, input_dir_2d, vertical_thrust)

	move_and_slide()

	if camera_juice != null:
		var h_speed: float = Vector2(velocity.x, velocity.z).length()
		camera_juice.update_camera_juice(delta, h_speed, is_on_floor() and current_locomotion_mode == &"walk")


func _step_downed(delta: float) -> void:
	if current_locomotion_mode == &"walk":
		if not is_on_floor():
			velocity += get_gravity() * gravity_multiplier * delta
		velocity.x = move_toward(velocity.x, 0.0, walk_acceleration * 1.5 * delta)
		velocity.z = move_toward(velocity.z, 0.0, walk_acceleration * 1.5 * delta)
	else:
		velocity = velocity.move_toward(Vector3.ZERO, swim_water_drag * 4.0 * delta)
		velocity += get_gravity() * maxf(gravity_multiplier, 0.03) * delta


func _update_downed_camera(delta: float) -> void:
	var cam: Camera3D = camera_juice.target_camera if camera_juice != null else null
	if cam == null and head_pivot != null:
		cam = head_pivot.get_node_or_null("Camera3D") as Camera3D
	if cam == null:
		return
	var alpha: float = clampf(delta * 8.0, 0.0, 1.0)
	cam.position = cam.position.lerp(Vector3(0.0, -0.52, 0.0), alpha)
	cam.rotation_degrees.z = lerpf(cam.rotation_degrees.z, 10.0, alpha)


func _step_walk(delta: float, input_dir: Vector2, vertical_thrust: float, jump_pressed: bool) -> void:
	var on_ladder := _ladder_overlap_count > 0
	if on_ladder:
		velocity.y = vertical_thrust * ladder_climb_speed
	elif not is_on_floor():
		velocity += get_gravity() * gravity_multiplier * delta
	elif jump_pressed:
		velocity.y = jump_velocity

	var wish_dir := (global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	var move_speed := walk_speed * (0.75 if on_ladder else 1.0)
	var target_h := wish_dir * move_speed
	velocity.x = move_toward(velocity.x, target_h.x, walk_acceleration * delta)
	velocity.z = move_toward(velocity.z, target_h.z, walk_acceleration * delta)


func _step_fluid_3d(delta: float, input_dir: Vector2, vertical_thrust: float) -> void:
	# No modo Nado / Zero-G, o jogador se move na direção para onde a câmera (head_pivot) aponta
	var basis_ref := head_pivot.global_transform.basis if head_pivot != null else global_transform.basis
	var wish_dir := (basis_ref * Vector3(input_dir.x, vertical_thrust, input_dir.y)).normalized()
	var target_vel := wish_dir * swim_speed
	velocity = velocity.move_toward(target_vel, swim_acceleration * delta)
	if wish_dir.is_zero_approx():
		velocity = velocity.move_toward(Vector3.ZERO, swim_water_drag * delta)
	velocity += get_gravity() * gravity_multiplier * delta
