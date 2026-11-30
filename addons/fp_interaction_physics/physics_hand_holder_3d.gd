class_name PhysicsHandHolder3D
extends Marker3D
## Componente autônomo de "Mão Física / Garra" com suporte a Hotbar modular de múltiplos slots.
## Não depende de jogador nem de câmera: pode ser usado em um Jogador 1ª Pessoa,
## um Drone, um Braço Mecânico, um Guindaste ou um NPC!

signal item_grabbed(item: Grabbable3D)
signal item_dropped(item: Grabbable3D)
signal item_thrown(item: Grabbable3D, impulse: Vector3)
signal slots_changed()

@export var holder_body: CollisionObject3D
@export var slot_count: int = 3
@export var follow_stiffness: float = 26.0
@export var rotation_lerp_speed: float = 18.0
@export var max_hold_distance: float = 2.8

var slots: Array[Grabbable3D] = []
var active_slot: int = 0
var held_item: Grabbable3D = null
var network_proxy_mode: bool = false
var socket_driven: bool = true
var hand_socket: Node3D = null


func set_hand_socket(socket: Node3D) -> void:
	hand_socket = socket
	if held_item != null and is_instance_valid(held_item) and hand_socket != null:
		held_item.attach_to_hand_socket(hand_socket, _get_item_socket_local_xf(held_item))


func _get_item_socket_local_xf(item: Grabbable3D) -> Transform3D:
	if item == null:
		return Transform3D.IDENTITY
	var item_rot: Basis = item.get_grip_rotation_basis() if item.has_method(&"get_grip_rotation_basis") else Basis.IDENTITY
	var item_pos: Vector3 = item.get_grip_position_offset() if item.has_method(&"get_grip_position_offset") else Vector3.ZERO
	return Transform3D(item_rot, item_pos)


func _attach_active_item_to_socket() -> void:
	if held_item == null or not is_instance_valid(held_item):
		return
	var target_socket: Node3D = hand_socket if (hand_socket != null and is_instance_valid(hand_socket)) else self
	held_item.attach_to_hand_socket(target_socket, _get_item_socket_local_xf(held_item))


func _ready() -> void:
	ensure_slots_initialized()


func ensure_slots_initialized() -> void:
	var target_count := maxi(slot_count, 1)
	if slots.size() != target_count:
		slots.resize(target_count)
	if active_slot < 0 or active_slot >= slots.size():
		active_slot = 0
	_sync_held_reference()


func _sync_held_reference() -> void:
	if slots.is_empty():
		held_item = null
		return
	held_item = slots[active_slot]


func _physics_process(delta: float) -> void:
	ensure_slots_initialized()
	var changed := false
	for i in range(slots.size()):
		var slot_item := slots[i]
		if slot_item == null:
			continue
		if not is_instance_valid(slot_item) or not is_instance_valid(slot_item.body):
			slots[i] = null
			changed = true
			continue
		if i != active_slot:
			if not slot_item.is_socket_attached():
				slot_item.body.global_position = global_position
	if changed:
		_sync_held_reference()
		slots_changed.emit()

	# Objetos na mao sao 100% guiados por socket + animacao, sem fisica ativa enquanto segurados.
	if network_proxy_mode or held_item == null:
		return
	if not held_item.is_socket_attached():
		_attach_active_item_to_socket()


func get_target_hold_transform(item: Grabbable3D) -> Transform3D:
	var slot_xf := Transform3D(global_basis.orthonormalized(), global_position)
	if item == null:
		return slot_xf
	var both_xf: Transform3D = item.get_both_transform() if item.has_method(&"get_both_transform") else Transform3D.IDENTITY
	var item_rot: Basis = item.get_grip_rotation_basis() if item.has_method(&"get_grip_rotation_basis") else Basis.IDENTITY
	var item_pos: Vector3 = item.get_grip_position_offset() if item.has_method(&"get_grip_position_offset") else Vector3.ZERO
	return slot_xf * both_xf * Transform3D(item_rot, item_pos)


func get_target_hold_position(item: Grabbable3D) -> Vector3:
	return get_target_hold_transform(item).origin


func is_holding_item() -> bool:
	return held_item != null


func has_free_slot() -> bool:
	ensure_slots_initialized()
	for s in slots:
		if s == null or not is_instance_valid(s):
			return true
	return false


func get_slot_item(idx: int) -> Grabbable3D:
	ensure_slots_initialized()
	if idx < 0 or idx >= slots.size():
		return null
	return slots[idx]


func has_held_tag(tag: StringName) -> bool:
	if tag == &"":
		return true
	return held_item != null and held_item.has_tag(tag)


func select_slot(slot_idx: int) -> bool:
	ensure_slots_initialized()
	if slot_idx < 0 or slot_idx >= slots.size() or slot_idx == active_slot:
		return false
	var prev_item := slots[active_slot]
	if prev_item != null and is_instance_valid(prev_item):
		prev_item.set_stowed(true, network_proxy_mode)
	active_slot = slot_idx
	_sync_held_reference()
	if held_item != null and is_instance_valid(held_item):
		held_item.set_stowed(false, network_proxy_mode)
		_attach_active_item_to_socket()
	slots_changed.emit()
	return true


func grab_item(item: Grabbable3D) -> bool:
	ensure_slots_initialized()
	if item == null or item.current_holder != null:
		return false
	var target_idx := -1
	if slots[active_slot] == null or not is_instance_valid(slots[active_slot]):
		target_idx = active_slot
	else:
		for i in range(slots.size()):
			if slots[i] == null or not is_instance_valid(slots[i]):
				target_idx = i
				break
	if target_idx < 0:
		return false

	slots[target_idx] = item
	item.on_grabbed(holder_body if holder_body != null else self, self)
	item.set_stowed(target_idx != active_slot, network_proxy_mode)
	_sync_held_reference()
	if target_idx == active_slot:
		_attach_active_item_to_socket()
	item_grabbed.emit(item)
	slots_changed.emit()
	return true


func activate_held_item() -> void:
	if held_item != null:
		held_item.activate()


func drop_current_item(inherited_velocity: Vector3 = Vector3.ZERO) -> Grabbable3D:
	ensure_slots_initialized()
	if held_item == null:
		return null
	var item := held_item
	var release_xf: Transform3D = item.body.global_transform if (is_instance_valid(item.body) and item.body.is_inside_tree()) else global_transform
	release_xf.origin = _clamp_position_inside_walls(release_xf.origin, 0.18)
	slots[active_slot] = null
	_sync_held_reference()
	if item.is_socket_attached():
		item.detach_from_hand_socket(null, release_xf, true)
	elif is_instance_valid(item.body):
		item.body.global_transform = release_xf
	item.on_released(inherited_velocity)
	item_dropped.emit(item)
	slots_changed.emit()
	return item


func _get_safe_anchor_position() -> Vector3:
	var p := get_parent() as Node3D
	if p != null and p.is_inside_tree():
		return p.global_position
	if holder_body != null and holder_body.is_inside_tree():
		return holder_body.global_position + Vector3.UP * 1.15
	return global_position


func _clamp_position_inside_walls(desired_pos: Vector3, margin: float = 0.14) -> Vector3:
	if not is_inside_tree():
		return desired_pos
	var anchor := _get_safe_anchor_position()
	var span := desired_pos - anchor
	if span.length_squared() < 0.0001:
		return desired_pos
	var space := get_world_3d().direct_space_state
	if space == null:
		return desired_pos
	var query := PhysicsRayQueryParameters3D.create(anchor, desired_pos)
	query.collision_mask = 3 # World(1) + CraftHull(2)
	var excludes: Array[RID] = []
	if holder_body != null:
		excludes.append(holder_body.get_rid())
	if held_item != null and is_instance_valid(held_item.body):
		excludes.append(held_item.body.get_rid())
	query.exclude = excludes
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return desired_pos
	var hit_pos: Vector3 = hit.get("position", desired_pos)
	var hit_normal: Vector3 = hit.get("normal", -span.normalized())
	var safe_pos := hit_pos + hit_normal * margin
	if (safe_pos - anchor).dot(span) < 0.0:
		return anchor
	return safe_pos


func throw_current_item(direction: Vector3, inherited_velocity: Vector3 = Vector3.ZERO) -> void:
	if held_item == null:
		return
	var force := held_item.get_throw_impulse()
	var item := drop_current_item(inherited_velocity)
	if item != null and is_instance_valid(item.body):
		var impulse := direction.normalized() * force
		item.body.apply_central_impulse(impulse)
		item_thrown.emit(item, impulse)


func consume_current_item() -> void:
	ensure_slots_initialized()
	if network_proxy_mode:
		if slots[active_slot] != null:
			slots[active_slot] = null
			_sync_held_reference()
			slots_changed.emit()
		return
	var item := drop_current_item()
	if item != null and is_instance_valid(item.body):
		item.body.queue_free()


func consume_item(item: Grabbable3D) -> void:
	ensure_slots_initialized()
	if item == null:
		return
	if item == held_item:
		consume_current_item()
		return
	clear_item_reference(item)
	if not network_proxy_mode and is_instance_valid(item.body):
		item.body.queue_free()


func clear_item_reference(item: Grabbable3D) -> void:
	ensure_slots_initialized()
	var changed := false
	for i in range(slots.size()):
		if slots[i] == item:
			slots[i] = null
			changed = true
	if changed:
		_sync_held_reference()
		slots_changed.emit()


func apply_network_slots(new_slots: Array[Grabbable3D], next_active: int) -> void:
	ensure_slots_initialized()
	var safe_active := clampi(next_active, 0, slots.size() - 1)
	var changed := (active_slot != safe_active)
	for i in range(slots.size()):
		var prev_slot := slots[i]
		var incoming: Grabbable3D = new_slots[i] if i < new_slots.size() else null
		if prev_slot != incoming:
			changed = true
			if prev_slot != null and is_instance_valid(prev_slot) and not new_slots.has(prev_slot):
				if prev_slot.current_hand_holder == self:
					if prev_slot.is_socket_attached():
						prev_slot.detach_from_hand_socket()
					prev_slot.current_holder = null
					prev_slot.current_hand_holder = null
					prev_slot.set_stowed(false, true)
		slots[i] = incoming
		if incoming != null and is_instance_valid(incoming):
			incoming.current_holder = holder_body if holder_body != null else self
			incoming.current_hand_holder = self
			incoming.set_stowed(i != safe_active, true)
	active_slot = safe_active
	_sync_held_reference()
	if held_item != null and is_instance_valid(held_item):
		_attach_active_item_to_socket()
	if changed:
		slots_changed.emit()
