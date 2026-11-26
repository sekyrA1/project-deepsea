class_name RayInteractor3D
extends RayCast3D
## Sensor de mira em 1ª pessoa desacoplado.
## Apenas detecta Interactable3D ou Grabbable3D na frente da câmera e delega para PhysicsHandHolder3D.

signal focus_prompt_changed(prompt_text: String, progress: float)

@export var owner_body: Node3D
@export var hand_holder: PhysicsHandHolder3D

var focused_interactable: Interactable3D = null
var focused_grabbable: Grabbable3D = null
var _is_interacting: bool = false


func _ready() -> void:
	collide_with_areas = true
	collide_with_bodies = true
	exclude_parent = true


func _physics_process(delta: float) -> void:
	_scan_target()
	if _is_interacting and focused_interactable != null:
		focused_interactable.tick_interaction(delta, self, hand_holder)


func begin_primary_interact() -> void:
	if focused_interactable != null:
		_is_interacting = focused_interactable.start_interaction(self, hand_holder)


func end_primary_interact() -> void:
	_is_interacting = false
	if focused_interactable != null:
		focused_interactable.cancel_interaction(self)


func toggle_grab(inherited_velocity: Vector3 = Vector3.ZERO) -> void:
	if hand_holder == null:
		return
	if focused_grabbable != null and hand_holder.has_free_slot():
		hand_holder.grab_item(focused_grabbable)
	elif hand_holder.is_holding_item():
		hand_holder.drop_current_item(inherited_velocity)


func throw_held(inherited_velocity: Vector3 = Vector3.ZERO) -> void:
	if hand_holder != null and hand_holder.is_holding_item():
		hand_holder.throw_current_item(-global_transform.basis.z, inherited_velocity)


func use_held() -> void:
	if hand_holder != null:
		hand_holder.activate_held_item()


func _scan_target() -> void:
	var hit := get_collider()
	var next_interactable: Interactable3D = null
	var next_grabbable: Grabbable3D = null

	if hit is Interactable3D:
		next_interactable = hit
	elif hit is Node:
		for child in hit.get_children():
			if child is Grabbable3D:
				next_grabbable = child
				break
			elif child is Interactable3D:
				next_interactable = child
				break

	if focused_interactable != next_interactable:
		if focused_interactable != null:
			focused_interactable.cancel_interaction(self)
		focused_interactable = next_interactable

	focused_grabbable = next_grabbable

	if focused_interactable != null:
		focus_prompt_changed.emit(focused_interactable.format_prompt(hand_holder), focused_interactable.get_progress_ratio())
	elif focused_grabbable != null:
		if hand_holder == null or hand_holder.has_free_slot():
			focus_prompt_changed.emit("[F] Pegar %s" % focused_grabbable.get_display_name(), 0.0)
		else:
			focus_prompt_changed.emit("[Hotbar Cheia] %s" % focused_grabbable.get_display_name(), 0.0)
	else:
		focus_prompt_changed.emit("", 0.0)
