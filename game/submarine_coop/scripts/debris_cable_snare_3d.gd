class_name DebrisCableSnare3D
extends Area3D
## Cabo de destroço e algas do Ato 2 que enrosca na Hélice Externa ao tocar o submarino,
## zerando a propulsão até que alguém nade até a popa externa com a Chave Inglesa.

@export var slowdown_factor: float = 0.45
@export var cables_visual_root: Node3D
@export var snag_sound: AudioStreamPlayer3D
@export var beacon_light: Light3D

var _snagged: bool = false


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	area_entered.connect(_on_area_entered)


func _on_body_entered(body: Node3D) -> void:
	if _snagged or _is_remote_client():
		return
	if body.is_in_group(&"craft_bodies"):
		snag_craft(body)


func _on_area_entered(area: Area3D) -> void:
	if _snagged or _is_remote_client():
		return
	if area is PhysicsEnvironmentZone3D:
		var craft := area.get_parent() as Node3D
		if craft != null and (craft.is_in_group(&"craft_bodies") or craft.name == &"SubmarineCraft"):
			snag_craft(craft)


func _is_remote_client() -> bool:
	return (
		multiplayer.has_multiplayer_peer()
		and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
		and not multiplayer.is_server()
	)


func snag_craft(target_craft: Node3D = null) -> void:
	if _snagged:
		return
	_snagged = true
	set_deferred(&"monitoring", false)

	for node in get_tree().get_nodes_in_group(&"craft_thrusters"):
		if node is CraftThruster3D:
			var t := node as CraftThruster3D
			if target_craft == null or target_craft == t.craft_body:
				if t.propulsion_jam_module != null:
					t.propulsion_jam_module.break_instantly()
				t.velocity *= slowdown_factor
				if t.environment_zone != null:
					t.environment_zone.broadcast_jolt_to_occupants(Vector3(0.0, 0.25, 1.5), 0.55, false)
				if t.impact_propagator != null:
					t.impact_propagator.craft_impacted.emit(Vector3.BACK, 4.5)

	_play_snag_vfx()
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		_rpc_snag_vfx.rpc()

	var tmr := get_tree().create_timer(1.2)
	tmr.timeout.connect(queue_free)


@rpc("authority", "call_remote", "reliable")
func _rpc_snag_vfx() -> void:
	_snagged = true
	_play_snag_vfx()
	var tmr := get_tree().create_timer(1.2)
	tmr.timeout.connect(queue_free)


func _play_snag_vfx() -> void:
	if cables_visual_root != null:
		cables_visual_root.visible = false
	if beacon_light != null:
		beacon_light.visible = false
	if snag_sound != null:
		snag_sound.play()
