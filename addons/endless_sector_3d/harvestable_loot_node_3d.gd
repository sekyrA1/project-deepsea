class_name HarvestableLootNode3D
extends StaticBody3D
## Nó de recurso extraível que exige ferramenta equipada (via tags de Interactable3D) para liberar itens físicos.

signal node_harvested(interactor: Node, spawned_items: Array[Node3D])

@export var interactable: Interactable3D
@export var intact_visuals: Node3D
@export var depleted_visuals: Node3D
@export var beacon: SonarBeacon3D
@export var harvest_sound: SpatialSoundEmitter3D
@export var loot_scene: PackedScene
@export var min_drops: int = 1
@export var max_drops: int = 2
@export var required_tool_tags: Array[StringName] = [&"tool_wrench", &"tool_mechanical", &"weapon_harpoon"]
@export var harvest_hold_duration: float = 1.1
@export var harvest_prompt: String = "Extrair Recurso (Ferramenta)"

var is_harvested: bool = false


func _ready() -> void:
	add_to_group(&"harvestable_loot_nodes")
	if interactable == null:
		interactable = get_node_or_null("Interactable3D") as Interactable3D
	if beacon == null:
		beacon = get_node_or_null("SonarBeacon3D") as SonarBeacon3D
	if harvest_sound == null:
		harvest_sound = get_node_or_null("HarvestSound") as SpatialSoundEmitter3D

	if interactable != null:
		if not required_tool_tags.is_empty() and interactable.accepted_item_tags.is_empty():
			interactable.accepted_item_tags = required_tool_tags.duplicate()
		if interactable.hold_duration <= 0.0 and harvest_hold_duration > 0.0:
			interactable.hold_duration = harvest_hold_duration
		if not harvest_prompt.is_empty():
			interactable.action_prompt = harvest_prompt
		if not interactable.interaction_completed.is_connected(_on_interaction_completed):
			interactable.interaction_completed.connect(_on_interaction_completed)

	_apply_visual_state()


func _on_interaction_completed(interactor: Node) -> void:
	if is_harvested:
		return
	if not _is_authoritative():
		return
	harvest_now(interactor)


func harvest_now(interactor: Node = null) -> Array[Node3D]:
	var spawned: Array[Node3D] = []
	if is_harvested:
		return spawned
	is_harvested = true
	_apply_visual_state()

	if harvest_sound != null:
		harvest_sound.stream = ProceduralSoundLibrary.get_stream(&"metal_clank", false)
		harvest_sound.play_sfx()

	if _is_authoritative() and loot_scene != null:
		var count := randi_range(maxi(1, min_drops), maxi(min_drops, max_drops))
		var parent_target := get_tree().current_scene if get_tree() != null else null
		if parent_target == null:
			parent_target = get_parent()
		if parent_target != null:
			for i in range(count):
				var inst := loot_scene.instantiate() as Node3D
				if inst == null:
					continue
				inst.set_meta(&"_dynamic_sync", true)
				parent_target.add_child(inst)
				var angle := float(i) * TAU / float(maxi(1, count))
				var offset := Vector3(cos(angle) * 0.45, 0.55 + float(i) * 0.15, sin(angle) * 0.45)
				inst.global_position = global_position + offset
				if inst is RigidBody3D:
					var rb := inst as RigidBody3D
					rb.gravity_scale = 0.08
					rb.apply_central_impulse(Vector3(cos(angle) * 1.4, 1.2, sin(angle) * 1.4))
				spawned.append(inst)

	if _is_authoritative() and _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_mark_harvested.rpc()

	node_harvested.emit(interactor, spawned)
	return spawned


@rpc("authority", "call_remote", "reliable")
func _rpc_mark_harvested() -> void:
	if multiplayer.is_server() or is_harvested:
		return
	is_harvested = true
	_apply_visual_state()
	if harvest_sound != null:
		harvest_sound.stream = ProceduralSoundLibrary.get_stream(&"metal_clank", false)
		harvest_sound.play_sfx()


func _apply_visual_state() -> void:
	if interactable != null:
		interactable.is_enabled = not is_harvested
	if intact_visuals != null:
		intact_visuals.visible = not is_harvested
	if depleted_visuals != null:
		depleted_visuals.visible = is_harvested
	if beacon != null:
		beacon.is_active = not is_harvested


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
