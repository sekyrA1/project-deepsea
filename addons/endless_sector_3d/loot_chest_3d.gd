class_name LootChest3D
extends StaticBody3D
## Baú de recompensa que pode iniciar selado por um CreatureNest3D e liberar múltiplos loots ao ser aberto.

signal chest_unlocked()
signal chest_opened(interactor: Node, spawned_items: Array[Node3D])

@export var interactable: Interactable3D
@export var lid_pivot: Node3D
@export var lock_light: OmniLight3D
@export var lock_mesh: Node3D
@export var beacon: SonarBeacon3D
@export var open_sound: SpatialSoundEmitter3D
@export var loot_pool: Array[PackedScene] = []
@export var drop_count: int = 3
@export var start_locked: bool = true

var is_locked: bool = true
var is_opened: bool = false


func _ready() -> void:
	add_to_group(&"loot_chests")
	if interactable == null:
		interactable = get_node_or_null("Interactable3D") as Interactable3D
	if beacon == null:
		beacon = get_node_or_null("SonarBeacon3D") as SonarBeacon3D
	if open_sound == null:
		open_sound = get_node_or_null("OpenSound") as SpatialSoundEmitter3D

	is_locked = start_locked
	if interactable != null and not interactable.interaction_completed.is_connected(_on_interaction_completed):
		interactable.interaction_completed.connect(_on_interaction_completed)

	_apply_visual_state()


func set_locked_state(locked: bool) -> void:
	is_locked = locked
	_apply_visual_state()


func unlock_chest() -> void:
	if not is_locked:
		return
	is_locked = false
	_apply_visual_state()
	chest_unlocked.emit()
	if _is_authoritative() and _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_sync_chest_state.rpc(false, is_opened)


func open_chest(interactor: Node = null) -> Array[Node3D]:
	var spawned: Array[Node3D] = []
	if is_locked or is_opened:
		return spawned
	is_opened = true
	_apply_visual_state()

	if open_sound != null:
		open_sound.stream = ProceduralSoundLibrary.get_stream(&"fuse_snap", false)
		open_sound.play_sfx()

	if _is_authoritative() and not loot_pool.is_empty():
		var parent_target := get_tree().current_scene if get_tree() != null else null
		if parent_target == null:
			parent_target = get_parent()
		if parent_target != null:
			for i in range(maxi(1, drop_count)):
				var picked := loot_pool[i % loot_pool.size()]
				if picked == null:
					continue
				var item := picked.instantiate() as Node3D
				if item == null:
					continue
				item.set_meta(&"_dynamic_sync", true)
				parent_target.add_child(item)
				var angle := float(i) * TAU / float(maxi(1, drop_count))
				item.global_position = global_position + Vector3(cos(angle) * 0.5, 0.72 + float(i) * 0.14, sin(angle) * 0.5)
				if item is RigidBody3D:
					var rb := item as RigidBody3D
					rb.gravity_scale = 0.08
					rb.apply_central_impulse(Vector3(cos(angle) * 1.2, 1.5, sin(angle) * 1.2))
				spawned.append(item)

	if _is_authoritative() and _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_sync_chest_state.rpc(false, true)

	chest_opened.emit(interactor, spawned)
	return spawned


func _on_interaction_completed(interactor: Node) -> void:
	if is_locked or is_opened or not _is_authoritative():
		return
	open_chest(interactor)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_chest_state(locked_flag: bool, opened_flag: bool) -> void:
	if multiplayer.is_server():
		return
	var was_locked := is_locked
	is_locked = locked_flag
	is_opened = opened_flag
	_apply_visual_state()
	if was_locked and not is_locked:
		chest_unlocked.emit()


func _apply_visual_state() -> void:
	if lid_pivot != null:
		lid_pivot.rotation.x = deg_to_rad(-102.0) if is_opened else 0.0
	if lock_mesh != null:
		lock_mesh.visible = is_locked and not is_opened
	if lock_light != null:
		if is_opened:
			lock_light.light_energy = 0.4
			lock_light.light_color = Color(0.35, 0.75, 1.0)
		elif is_locked:
			lock_light.light_energy = 2.2
			lock_light.light_color = Color(1.0, 0.22, 0.16)
		else:
			lock_light.light_energy = 3.2
			lock_light.light_color = Color(0.25, 1.0, 0.45)
	if beacon != null:
		beacon.is_active = not is_opened
		beacon.label = "Baú Selado (Ninho)" if is_locked else "Baú de Recompensa!"
	if interactable != null:
		interactable.is_enabled = not is_opened
		interactable.lock_reason = "Baú Selado — Derrote o Ninho!" if is_locked else ""
		if not is_locked:
			interactable.action_prompt = "Abrir Baú do Ninho"


func _is_authoritative() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()


func _has_network_peers() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return false
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return false
	return true
