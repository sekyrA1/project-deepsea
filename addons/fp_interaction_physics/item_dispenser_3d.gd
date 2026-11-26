class_name ItemDispenser3D
extends Node
## Distribuidor modular de itens físicos (ex: Depósito de Carvão, Caixa de Ferramentas, Prateleira).
## Spawna objetos RigidBody3D no mundo ou diretamente na mão vazia do jogador.

signal item_spawned(instance: Node3D)

@export var item_scene: PackedScene
@export var interactable: Interactable3D
@export var spawn_marker: Marker3D
@export var initial_spawn_count: int = 0
@export var max_active_items: int = 8
@export var finite_stock: int = -1 # -1 = estoque infinito; >= 0 = finito
@export var auto_put_in_empty_hand: bool = true

var _spawned_items: Array[Node3D] = []
var _remaining_stock: int = -1


func _ready() -> void:
	add_to_group(&"item_dispensers")
	_remaining_stock = finite_stock
	if interactable != null:
		interactable.interaction_completed.connect(_on_interacted)
		_refresh_prompt()
	if initial_spawn_count > 0 and not _is_remote_client():
		call_deferred("_spawn_initial")


func _is_remote_client() -> bool:
	return (
		multiplayer.has_multiplayer_peer()
		and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
		and not multiplayer.is_server()
	)


func clear_spawned_items() -> void:
	for item in _spawned_items:
		if is_instance_valid(item):
			item.queue_free()
	_spawned_items.clear()


func _spawn_initial() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or _is_remote_client():
		return
	for i in initial_spawn_count:
		if _remaining_stock == 0:
			break
		var offset := Vector3(randf_range(-0.18, 0.18), 0.1 * i, randf_range(-0.18, 0.18))
		spawn_item(null, offset)


func _on_interacted(interactor: Node) -> void:
	if _is_remote_client() or _remaining_stock == 0:
		return
	var hand: PhysicsHandHolder3D = null
	if interactor != null and "hand_holder" in interactor:
		hand = interactor.get("hand_holder") as PhysicsHandHolder3D
	spawn_item(hand)


func spawn_item(preferred_hand: PhysicsHandHolder3D = null, local_offset: Vector3 = Vector3.ZERO) -> Node3D:
	if item_scene == null or _remaining_stock == 0:
		return null

	if _remaining_stock > 0:
		_remaining_stock -= 1
		_refresh_prompt()

	_prune_invalid_items()
	if max_active_items > 0 and _spawned_items.size() >= max_active_items:
		var oldest := _spawned_items.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()

	var instance := item_scene.instantiate() as Node3D
	if instance == null:
		return null
	instance.set_meta(&"_from_dispenser", true)

	var target_parent := get_tree().current_scene
	if target_parent == null:
		target_parent = get_parent()
	target_parent.add_child(instance)

	if spawn_marker != null:
		instance.global_position = spawn_marker.global_position + local_offset
	elif get_parent() is Node3D:
		instance.global_position = (get_parent() as Node3D).global_position + local_offset

	_spawned_items.append(instance)
	item_spawned.emit(instance)

	if auto_put_in_empty_hand and preferred_hand != null and preferred_hand.has_free_slot():
		for child in instance.get_children():
			if child is Grabbable3D:
				preferred_hand.grab_item(child as Grabbable3D)
				break

	return instance


func _prune_invalid_items() -> void:
	for i in range(_spawned_items.size() - 1, -1, -1):
		if not is_instance_valid(_spawned_items[i]):
			_spawned_items.remove_at(i)


func _refresh_prompt() -> void:
	if interactable == null or finite_stock < 0:
		return
	if _remaining_stock <= 0:
		interactable.is_enabled = false
	else:
		interactable.action_prompt = "Pegar Item (%d restantes)" % _remaining_stock


func get_remaining_stock() -> int:
	return _remaining_stock


func restore_remaining_stock(remaining: int) -> void:
	if finite_stock < 0:
		return
	_remaining_stock = clampi(remaining, 0, finite_stock)
	if interactable != null:
		interactable.is_enabled = _remaining_stock > 0
	_refresh_prompt()
