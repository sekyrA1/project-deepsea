class_name Interactable3D
extends Area3D
## Ponto de interação genérico baseado em TAGS (desacoplado de IDs de itens específicos).
## Funciona para alavancas, botões, portas, reparos ou estações de qualquer jogo.

signal interaction_started(interactor: Node)
signal interaction_progressed(ratio: float)
signal interaction_completed(interactor: Node)
signal interaction_canceled(interactor: Node)

@export var is_enabled: bool = true:
	set(value):
		is_enabled = value
		_sync_collision_state()

@export var action_prompt: String = "Interagir"
@export var lock_reason: String = ""
@export var hold_duration: float = 0.0
@export var required_item_tag: StringName = &""
@export var accepted_item_tags: Array[StringName] = []
@export var require_empty_hand: bool = false
@export var consume_item_on_complete: bool = false

var _active_interactor: Node = null
var _progress_time: float = 0.0


func _ready() -> void:
	_sync_collision_state()


func _sync_collision_state() -> void:
	set_deferred(&"monitorable", is_enabled)
	for child in get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).set_deferred(&"disabled", not is_enabled)


func _has_required_tool(hand: PhysicsHandHolder3D) -> bool:
	if required_item_tag == &"" and accepted_item_tags.is_empty():
		return true
	if hand == null:
		return false
	if required_item_tag != &"" and hand.has_held_tag(required_item_tag):
		return true
	for tag in accepted_item_tags:
		if tag != &"" and hand.has_held_tag(tag):
			return true
	return false


func can_interact_with_hand(hand: PhysicsHandHolder3D) -> bool:
	if not is_enabled or not lock_reason.is_empty():
		return false
	if require_empty_hand and hand != null and hand.is_holding_item():
		return false
	if not _has_required_tool(hand):
		return false
	return true


func format_prompt(hand: PhysicsHandHolder3D) -> String:
	if not is_enabled:
		return ""
	if not lock_reason.is_empty():
		return "[SELADO] %s" % lock_reason
	if require_empty_hand and hand != null and hand.is_holding_item():
		return "%s (Mãos livres)" % action_prompt
	if not _has_required_tool(hand):
		var tag_hint := String(required_item_tag)
		if tag_hint.is_empty() and not accepted_item_tags.is_empty():
			tag_hint = String(accepted_item_tags[0])
		return "%s [Requer tag: %s]" % [action_prompt, tag_hint]
	if action_prompt.begins_with("["):
		return action_prompt
	return ("[Segure E] %s" if hold_duration > 0.0 else "[E] %s") % action_prompt


func get_progress_ratio() -> float:
	if _active_interactor != null and hold_duration > 0.0:
		return clampf(_progress_time / hold_duration, 0.0, 1.0)
	return 0.0


func start_interaction(interactor: Node, hand: PhysicsHandHolder3D) -> bool:
	if not can_interact_with_hand(hand):
		return false
	_active_interactor = interactor
	_progress_time = 0.0
	interaction_started.emit(interactor)
	if hold_duration <= 0.0:
		_finish(hand)
	return true


func tick_interaction(delta: float, interactor: Node, hand: PhysicsHandHolder3D) -> void:
	if _active_interactor != interactor:
		return
	if not can_interact_with_hand(hand):
		cancel_interaction(interactor)
		return
	if hold_duration > 0.0:
		_progress_time += delta
		interaction_progressed.emit(clampf(_progress_time / hold_duration, 0.0, 1.0))
		if _progress_time >= hold_duration:
			_finish(hand)


func cancel_interaction(interactor: Node) -> void:
	if _active_interactor == interactor:
		_active_interactor = null
		_progress_time = 0.0
		interaction_progressed.emit(0.0)
		interaction_canceled.emit(interactor)


func _finish(hand: PhysicsHandHolder3D) -> void:
	var user := _active_interactor
	_active_interactor = null
	_progress_time = 0.0
	if consume_item_on_complete and hand != null:
		hand.consume_current_item()
	interaction_progressed.emit(1.0)
	interaction_completed.emit(user)
