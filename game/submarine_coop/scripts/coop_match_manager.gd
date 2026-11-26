class_name CoopMatchManager
extends Node
## Gerenciador autoritativo da partida (Solo ou Co-op ENet) no Canyon Abissal de 1.000m.
## Controla estado (Lobby / Jogando / Vitória / Derrota), derrota por alagamento/explosão,
## vitória ao alcançar a doca de extração em -1000m e sincronização de estado Host -> Clientes.

enum MatchState {
	LOBBY,
	PLAYING,
	VICTORY,
	DEFEAT,
}

signal match_state_changed(new_state: int, reason: String)
signal distance_updated(distance: float, target: float)

@export var submarine: Node3D
@export var thruster: CraftThruster3D
@export var pilot_seat: CraftPilotSeat3D
@export var session_manager: CoopSessionManager
@export var extraction_dock: Area3D
@export var target_distance: float = 1000.0
@export var overpressure_limit_seconds: float = 22.0
@export var sync_interval: float = 0.05

var current_state: MatchState = MatchState.LOBBY
var end_reason: String = ""
var distance_traveled: float = 0.0

var _steam_container: ResourceContainerNode
var _electricity_container: ResourceContainerNode
var _flood_container: ResourceContainerNode
var _impact_propagator: CraftImpactPropagator3D
var _toggle_nodes: Array[ToggleStateNode] = []
var _watched_health_modules: Dictionary = {}
var _grid_assembler: GridCraftAssembler3D
var _start_z: float = 0.0
var _overpressure_timer: float = 0.0
var _sync_timer: float = 0.0
var _has_network_peers: bool = false
var _has_initial_craft_sync: bool = false
var _placed_station_overrides: Dictionary = {} # String key -> Dictionary {coord, socket, path, rot}


func _ready() -> void:
	add_to_group(&"match_managers")
	if submarine != null:
		_start_z = submarine.global_position.z

	if extraction_dock != null:
		extraction_dock.body_entered.connect(_on_extraction_dock_entered)
		extraction_dock.area_entered.connect(_on_extraction_dock_area_entered)

	if session_manager != null:
		session_manager.session_started.connect(_on_session_started)
		session_manager.peer_joined.connect(_on_peer_joined)

	call_deferred("_discover_craft_nodes")


func _discover_craft_nodes() -> void:
	for node in get_tree().get_nodes_in_group(&"resource_containers"):
		if node is ResourceContainerNode:
			match node.resource_id:
				&"steam":
					_steam_container = node
				&"electricity":
					_electricity_container = node
				&"flood_water":
					_flood_container = node

	if thruster == null:
		var thrusters := get_tree().get_nodes_in_group(&"craft_thrusters")
		if not thrusters.is_empty() and thrusters[0] is CraftThruster3D:
			thruster = thrusters[0] as CraftThruster3D

	if thruster != null and thruster.impact_propagator != null:
		_impact_propagator = thruster.impact_propagator

	if submarine != null:
		_toggle_nodes.clear()
		if pilot_seat != null and (not is_instance_valid(pilot_seat) or not pilot_seat.is_inside_tree()):
			pilot_seat = null
		for n in submarine.find_children("*", "Node", true, false):
			if (pilot_seat == null or not is_instance_valid(pilot_seat) or not pilot_seat.is_inside_tree()) and n is CraftPilotSeat3D:
				pilot_seat = n as CraftPilotSeat3D
			elif n is ToggleStateNode:
				_toggle_nodes.append(n as ToggleStateNode)
			elif n is GridCraftAssembler3D:
				var assembler := n as GridCraftAssembler3D
				_grid_assembler = assembler
				if not assembler.grid_rebuilt.is_connected(_on_grid_rebuilt):
					assembler.grid_rebuilt.connect(_on_grid_rebuilt)

	_bind_module_health_listeners()

	# Mantém thruster desativado enquanto não estiver em PLAYING (Lobby / fim de partida)
	if thruster != null and current_state != MatchState.PLAYING:
		thruster.set_physics_process(false)


func _on_grid_rebuilt(_cell_count: int, _total_bounds: Vector3) -> void:
	_discover_craft_nodes()


func _bind_module_health_listeners() -> void:
	for id_key in _watched_health_modules.keys():
		if not is_instance_valid(_watched_health_modules[id_key]):
			_watched_health_modules.erase(id_key)

	if _impact_propagator == null:
		return

	for mod in _impact_propagator.breakable_modules:
		if not is_instance_valid(mod):
			continue
		var mod_id := mod.get_instance_id()
		if _watched_health_modules.has(mod_id):
			continue
		_watched_health_modules[mod_id] = mod
		mod.health_changed.connect(_on_authoritative_module_health_changed.bind(mod))


func _on_authoritative_module_health_changed(current: float, _maximum: float, _ratio: float, mod: HealthComponent) -> void:
	if not is_instance_valid(mod):
		return
	if not _has_network_peers or not multiplayer.is_server() or multiplayer.get_peers().is_empty():
		return
	var coord: Vector3i = mod.get_meta(&"grid_coord", Vector3i(999999, 999999, 999999))
	var face_bit: int = int(mod.get_meta(&"face_bit", -1))
	var idx: int = _impact_propagator.breakable_modules.find(mod) if _impact_propagator != null else -1
	_rpc_sync_grid_module_health.rpc(coord, face_bit, idx, current)


func _on_session_started(is_multiplayer: bool, is_host: bool) -> void:
	_has_network_peers = is_multiplayer
	_has_initial_craft_sync = is_host or not is_multiplayer
	current_state = MatchState.PLAYING
	end_reason = ""
	_overpressure_timer = 0.0
	if submarine != null:
		_start_z = submarine.global_position.z

	if thruster != null:
		# Apenas o Host (ou modo Solo offline) integra física e consumo do submarino
		thruster.set_physics_process(is_host or not is_multiplayer)

	match_state_changed.emit(current_state, "")


func _physics_process(delta: float) -> void:
	if current_state != MatchState.PLAYING:
		return

	var is_authority := (not _has_network_peers) or multiplayer.is_server()
	if not is_authority:
		return

	if submarine != null:
		distance_traveled = clampf(_start_z - submarine.global_position.z, 0.0, target_distance)
		distance_updated.emit(distance_traveled, target_distance)

	# Derrota 1: Alagamento total
	if _flood_container != null and _flood_container.get_ratio() >= 1.0:
		trigger_defeat("O submarino afundou! Inundação atingiu 100%.")
		return

	# Derrota 2: Superpressão prolongada na caldeira
	if _steam_container != null and _steam_container.get_ratio() >= 0.99:
		_overpressure_timer += delta
		if _overpressure_timer >= overpressure_limit_seconds:
			if _impact_propagator != null:
				_impact_propagator.trigger_impact(Vector3.UP, 10.0)
			trigger_defeat("Explosão da caldeira! Superpressão prolongada.")
			return
	else:
		_overpressure_timer = maxf(0.0, _overpressure_timer - delta * 2.0)

	# Sincronização periódica para clientes conectados
	if _has_network_peers and multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		_sync_timer += delta
		if _sync_timer >= sync_interval:
			_sync_timer = 0.0
			_broadcast_craft_state()


func _collect_module_hps() -> PackedFloat32Array:
	var module_hps := PackedFloat32Array()
	if _impact_propagator != null:
		for m in _impact_propagator.breakable_modules:
			module_hps.append(m.current_health if is_instance_valid(m) else 0.0)
	return module_hps


func _collect_toggle_states() -> PackedByteArray:
	var toggle_states := PackedByteArray()
	for t in _toggle_nodes:
		toggle_states.append(1 if (is_instance_valid(t) and t.is_active) else 0)
	return toggle_states


func _on_peer_joined(peer_id: int) -> void:
	if not _has_network_peers or not multiplayer.is_server():
		return
	if submarine != null:
		var steam_v: float = _steam_container.current_value if _steam_container != null else 0.0
		var elec_v: float = _electricity_container.current_value if _electricity_container != null else 0.0
		var flood_v: float = _flood_container.current_value if _flood_container != null else 0.0
		var vel: Vector3 = thruster.velocity if thruster != null else Vector3.ZERO
		_rpc_welcome_client_state.rpc_id(
			peer_id,
			submarine.global_position,
			submarine.global_rotation,
			vel,
			steam_v,
			elec_v,
			flood_v,
			distance_traveled,
			_collect_module_hps(),
			_collect_toggle_states(),
			int(current_state),
			end_reason
		)
		var assembler: GridCraftAssembler3D = _get_grid_assembler()
		if assembler != null:
			_rpc_sync_full_grid_coords.rpc_id(peer_id, assembler.get_all_coords())
			var win_map: Dictionary = assembler.get_window_faces_map()
			if not win_map.is_empty():
				_rpc_sync_full_grid_windows.rpc_id(peer_id, win_map)
			var thr_map: Dictionary = assembler.get_thruster_faces_map()
			if not thr_map.is_empty():
				_rpc_sync_full_grid_thrusters.rpc_id(peer_id, thr_map)
			for ov_key: Variant in _placed_station_overrides.keys():
				var ov: Dictionary = _placed_station_overrides[ov_key] as Dictionary
				var ov_coord: Vector3i = ov.get("coord", Vector3i.ZERO) as Vector3i
				var ov_socket: String = str(ov.get("socket", ""))
				var ov_path: String = str(ov.get("path", ""))
				var ov_rot: int = int(ov.get("rot", 0))
				_rpc_apply_grid_station.rpc_id(peer_id, ov_coord, ov_socket, ov_path, ov_rot)

	_sync_furnaces_and_shops_to_peer(peer_id)
	_sync_station_kit_items_to_peer(peer_id)


func _broadcast_craft_state() -> void:
	if submarine == null:
		return
	var steam_v := _steam_container.current_value if _steam_container != null else 0.0
	var elec_v := _electricity_container.current_value if _electricity_container != null else 0.0
	var flood_v := _flood_container.current_value if _flood_container != null else 0.0
	var vel := thruster.velocity if thruster != null else Vector3.ZERO
	_rpc_sync_craft_state.rpc(
		submarine.global_position,
		submarine.global_rotation,
		vel,
		steam_v,
		elec_v,
		flood_v,
		distance_traveled,
		_collect_module_hps(),
		_collect_toggle_states()
	)


@rpc("authority", "call_remote", "reliable")
func _rpc_welcome_client_state(
	pos: Vector3,
	rot: Vector3,
	vel: Vector3,
	steam_v: float,
	elec_v: float,
	flood_v: float,
	dist: float,
	module_hps: PackedFloat32Array,
	toggle_states: PackedByteArray,
	state_int: int,
	reason: String
) -> void:
	if multiplayer.is_server():
		return
	_apply_craft_snapshot(pos, rot, vel, steam_v, elec_v, flood_v, dist, module_hps, toggle_states, false)
	_has_initial_craft_sync = true
	if state_int != int(MatchState.PLAYING):
		current_state = state_int as MatchState
		end_reason = reason
		if thruster != null:
			thruster.velocity = Vector3.ZERO
		match_state_changed.emit(current_state, end_reason)


@rpc("authority", "unreliable_ordered")
func _rpc_sync_craft_state(
	pos: Vector3,
	rot: Vector3,
	vel: Vector3,
	steam_v: float,
	elec_v: float,
	flood_v: float,
	dist: float,
	module_hps: PackedFloat32Array,
	toggle_states: PackedByteArray
) -> void:
	if multiplayer.is_server():
		return
	_apply_craft_snapshot(pos, rot, vel, steam_v, elec_v, flood_v, dist, module_hps, toggle_states, _has_initial_craft_sync)
	_has_initial_craft_sync = true


func _apply_craft_snapshot(
	pos: Vector3,
	rot: Vector3,
	vel: Vector3,
	steam_v: float,
	elec_v: float,
	flood_v: float,
	dist: float,
	module_hps: PackedFloat32Array,
	toggle_states: PackedByteArray,
	carry_delta: bool
) -> void:
	if submarine != null:
		var prev_pos := submarine.global_position
		var prev_yaw := submarine.global_rotation.y
		submarine.global_position = pos
		submarine.global_rotation = rot
		# Carrega o jogador local junto apenas após o snapshot inicial, evitando teleporte falso no spawn
		if carry_delta and thruster != null and thruster.environment_zone != null:
			var delta_pos := pos - prev_pos
			var delta_yaw := wrapf(rot.y - prev_yaw, -PI, PI)
			thruster.environment_zone.carry_occupants(delta_pos, prev_pos, delta_yaw)

	if thruster != null:
		thruster.velocity = vel

	if _steam_container != null:
		_steam_container.add_amount(steam_v - _steam_container.current_value)
	if _electricity_container != null:
		_electricity_container.add_amount(elec_v - _electricity_container.current_value)
	if _flood_container != null:
		_flood_container.add_amount(flood_v - _flood_container.current_value)

	if _impact_propagator != null:
		var count := mini(module_hps.size(), _impact_propagator.breakable_modules.size())
		for i in range(count):
			var mod := _impact_propagator.breakable_modules[i]
			if not is_instance_valid(mod):
				continue
			_apply_module_hp(mod, module_hps[i])

	var t_count := mini(toggle_states.size(), _toggle_nodes.size())
	for i in range(t_count):
		var t_node := _toggle_nodes[i]
		if is_instance_valid(t_node):
			t_node.set_state(toggle_states[i] == 1)

	distance_traveled = dist
	distance_updated.emit(distance_traveled, target_distance)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_grid_module_health(coord: Vector3i, face_bit: int, module_index: int, new_hp: float) -> void:
	if multiplayer.is_server():
		return
	var mod := _find_module_for_grid_sync(coord, face_bit, module_index)
	if mod != null:
		_apply_module_hp(mod, new_hp)


func _find_module_for_grid_sync(coord: Vector3i, face_bit: int, module_index: int) -> HealthComponent:
	if _impact_propagator == null:
		return null
	var modules := _impact_propagator.breakable_modules
	if module_index >= 0 and module_index < modules.size():
		var candidate := modules[module_index]
		if is_instance_valid(candidate):
			if face_bit < 0:
				return candidate
			if candidate.get_meta(&"grid_coord", Vector3i(999999, 999999, 999999)) == coord and int(candidate.get_meta(&"face_bit", -1)) == face_bit:
				return candidate
	if face_bit >= 0:
		for m in modules:
			if is_instance_valid(m) and m.get_meta(&"grid_coord", Vector3i(999999, 999999, 999999)) == coord and int(m.get_meta(&"face_bit", -1)) == face_bit:
				return m
	if module_index >= 0 and module_index < modules.size() and is_instance_valid(modules[module_index]):
		return modules[module_index]
	return null


func _apply_module_hp(mod: HealthComponent, hp: float) -> void:
	if not is_instance_valid(mod):
		return
	var clamped_hp := clampf(hp, 0.0, mod.max_health)
	if clamped_hp <= 0.001:
		if mod.current_health > 0.0:
			mod.break_instantly()
	elif clamped_hp >= mod.max_health - 0.001:
		if mod.current_health < mod.max_health - 0.001:
			mod.restore_instantly()
	else:
		var diff := clamped_hp - mod.current_health
		if diff < -0.001:
			mod.take_damage(-diff)
		elif diff > 0.001:
			mod.heal(diff)


func _on_extraction_dock_entered(body: Node3D) -> void:
	if current_state != MatchState.PLAYING:
		return
	var is_authority := (not _has_network_peers) or multiplayer.is_server()
	if not is_authority:
		return
	if submarine != null and body == submarine:
		trigger_victory("Doca de Extração alcançada (-1.000m)! Tripulação a salvo.")


func _on_extraction_dock_area_entered(area: Area3D) -> void:
	if current_state != MatchState.PLAYING:
		return
	var is_authority := (not _has_network_peers) or multiplayer.is_server()
	if not is_authority:
		return
	if submarine != null and area is PhysicsEnvironmentZone3D and area.get_parent() == submarine:
		trigger_victory("Doca de Extração alcançada (-1.000m)! Tripulação a salvo.")


func trigger_victory(reason: String = "Extração concluída com sucesso!") -> void:
	if current_state != MatchState.PLAYING:
		return
	current_state = MatchState.VICTORY
	end_reason = reason
	if thruster != null:
		thruster.set_physics_process(false)
	match_state_changed.emit(current_state, reason)
	if _has_network_peers and multiplayer.is_server():
		_rpc_set_match_end.rpc(int(current_state), reason)


func trigger_defeat(reason: String) -> void:
	if current_state != MatchState.PLAYING:
		return
	current_state = MatchState.DEFEAT
	end_reason = reason
	if thruster != null:
		thruster.set_physics_process(false)
	match_state_changed.emit(current_state, reason)
	if _has_network_peers and multiplayer.is_server():
		_rpc_set_match_end.rpc(int(current_state), reason)


@rpc("authority", "call_remote", "reliable")
func _rpc_set_match_end(state_int: int, reason: String) -> void:
	current_state = state_int as MatchState
	end_reason = reason
	if thruster != null:
		thruster.set_physics_process(false)
	match_state_changed.emit(current_state, reason)


func send_pilot_inputs_to_host(throttle: float, steer: float, vertical: float) -> void:
	if not _has_network_peers or multiplayer.is_server():
		return
	_rpc_submit_pilot_inputs.rpc_id(1, throttle, steer, vertical)


@rpc("any_peer", "unreliable_ordered")
func _rpc_submit_pilot_inputs(throttle: float, steer: float, vertical: float) -> void:
	if not multiplayer.is_server() or pilot_seat == null:
		return
	pilot_seat.set_pilot_inputs(throttle, steer, vertical)


func request_remote_interact(interactable_path: NodePath) -> void:
	if not _has_network_peers or multiplayer.is_server():
		return
	var target: Node = get_node_or_null(interactable_path)
	if target != null and bool(target.get_meta(&"_custom_coop_rpc", false)):
		return
	_rpc_request_interact.rpc_id(1, interactable_path)


@rpc("any_peer", "reliable")
func _rpc_request_interact(interactable_path: NodePath) -> void:
	if not multiplayer.is_server():
		return
	var target := get_node_or_null(interactable_path)
	if target is Interactable3D:
		var inter := target as Interactable3D
		var sender_id := multiplayer.get_remote_sender_id()
		var sender_player: Node = null
		var sender_hand: PhysicsHandHolder3D = null
		if session_manager != null and session_manager.players_parent != null:
			sender_player = session_manager.players_parent.get_node_or_null("Player_%d" % sender_id)
			if sender_player is ModularFPCharacter:
				sender_hand = (sender_player as ModularFPCharacter).hand_holder
		if not inter.can_interact_with_hand(sender_hand):
			return
		if inter.consume_item_on_complete and sender_hand != null:
			sender_hand.consume_current_item()
		inter.interaction_completed.emit(sender_player)


func _get_grid_assembler() -> GridCraftAssembler3D:
	if _grid_assembler != null and is_instance_valid(_grid_assembler):
		return _grid_assembler
	if submarine != null:
		for n in submarine.find_children("*", "Node", true, false):
			if n is GridCraftAssembler3D:
				_grid_assembler = n as GridCraftAssembler3D
				return _grid_assembler
	return null


func request_expand_hull(
	coord: Vector3i,
	cell_scene_path: String = "",
	rotation_steps_y: int = 0,
	caller_hand: PhysicsHandHolder3D = null
) -> bool:
	if _has_network_peers and not multiplayer.is_server():
		_rpc_request_expand_hull.rpc_id(1, coord, cell_scene_path, rotation_steps_y)
		return true
	return _execute_authoritative_expansion(coord, cell_scene_path, rotation_steps_y, caller_hand)


@rpc("any_peer", "reliable")
func _rpc_request_expand_hull(coord: Vector3i, cell_scene_path: String, rotation_steps_y: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id := multiplayer.get_remote_sender_id()
	var sender_hand: PhysicsHandHolder3D = null
	if session_manager != null and session_manager.players_parent != null:
		var sender_player := session_manager.players_parent.get_node_or_null("Player_%d" % sender_id)
		if sender_player is ModularFPCharacter:
			sender_hand = (sender_player as ModularFPCharacter).hand_holder
	_execute_authoritative_expansion(coord, cell_scene_path, rotation_steps_y, sender_hand)


func _execute_authoritative_expansion(
	coord: Vector3i,
	cell_scene_path: String,
	rotation_steps_y: int,
	caller_hand: PhysicsHandHolder3D
) -> bool:
	var assembler := _get_grid_assembler()
	if assembler == null:
		return false
	var check := assembler.can_place_cell(coord)
	if not bool(check.get("valid", false)):
		return false
	if caller_hand == null or not caller_hand.has_held_tag(&"hull_expansion_kit"):
		return false
	caller_hand.consume_current_item()
	var scene_res: PackedScene = load(cell_scene_path) as PackedScene if not cell_scene_path.is_empty() else null
	if not assembler.try_add_cell(coord, scene_res, rotation_steps_y):
		return false
	if _has_network_peers and multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		_rpc_apply_grid_expansion.rpc(coord, cell_scene_path, rotation_steps_y)
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_grid_expansion(coord: Vector3i, cell_scene_path: String, rotation_steps_y: int) -> void:
	if multiplayer.is_server():
		return
	var assembler := _get_grid_assembler()
	if assembler == null:
		return
	var scene_res: PackedScene = load(cell_scene_path) as PackedScene if not cell_scene_path.is_empty() else null
	assembler.try_add_cell(coord, scene_res, rotation_steps_y)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_full_grid_coords(coords: Array) -> void:
	if multiplayer.is_server():
		return
	var assembler := _get_grid_assembler()
	if assembler == null:
		return
	var existing := assembler.get_all_coords()
	var added := false
	for raw_c in coords:
		if raw_c is Vector3i:
			var c := raw_c as Vector3i
			if not existing.has(c):
				assembler.try_add_cell(c)
				added = true
	if added:
		_discover_craft_nodes()


func request_set_window(
	coord: Vector3i,
	face_bit: int,
	enabled: bool,
	refund_kit: bool = false,
	caller_hand: PhysicsHandHolder3D = null
) -> bool:
	if _has_network_peers and not multiplayer.is_server():
		_rpc_request_set_window.rpc_id(1, coord, face_bit, enabled, refund_kit)
		return true
	return _execute_authoritative_window_change(coord, face_bit, enabled, refund_kit, caller_hand)


@rpc("any_peer", "reliable")
func _rpc_request_set_window(coord: Vector3i, face_bit: int, enabled: bool, refund_kit: bool) -> void:
	if not multiplayer.is_server():
		return
	var sender_id := multiplayer.get_remote_sender_id()
	var sender_hand: PhysicsHandHolder3D = null
	if session_manager != null and session_manager.players_parent != null:
		var sender_player := session_manager.players_parent.get_node_or_null("Player_%d" % sender_id)
		if sender_player is ModularFPCharacter:
			sender_hand = (sender_player as ModularFPCharacter).hand_holder
	_execute_authoritative_window_change(coord, face_bit, enabled, refund_kit, sender_hand)


func _execute_authoritative_window_change(
	coord: Vector3i,
	face_bit: int,
	enabled: bool,
	refund_kit: bool,
	caller_hand: PhysicsHandHolder3D
) -> bool:
	var assembler := _get_grid_assembler()
	if assembler == null:
		return false
	var check := assembler.can_set_window(coord, face_bit, enabled)
	if not bool(check.get("valid", false)):
		return false
	if caller_hand == null:
		return false
	if enabled:
		if not caller_hand.has_held_tag(&"window_module_kit"):
			return false
	else:
		var holding_kit := caller_hand.has_held_tag(&"window_module_kit")
		var holding_wrench := caller_hand.has_held_tag(&"tool_wrench")
		if not holding_kit and not holding_wrench:
			return false
		refund_kit = refund_kit and holding_wrench and not holding_kit

	if not assembler.try_set_window(coord, face_bit, enabled):
		return false

	if enabled:
		caller_hand.consume_current_item()
	elif refund_kit:
		_spawn_refunded_window_kit(caller_hand, assembler, coord)

	if _has_network_peers and multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		_rpc_apply_grid_window.rpc(coord, face_bit, enabled)
	return true


func _spawn_refunded_window_kit(
	caller_hand: PhysicsHandHolder3D,
	assembler: GridCraftAssembler3D,
	coord: Vector3i
) -> void:
	const WINDOW_KIT_PATH := "res://game/submarine_coop/items/item_window_kit.tscn"
	if not ResourceLoader.exists(WINDOW_KIT_PATH):
		return
	var kit_scene := load(WINDOW_KIT_PATH) as PackedScene
	if kit_scene == null:
		return
	var instance := kit_scene.instantiate() as Node3D
	if instance == null:
		return
	instance.set_meta(&"_dynamic_sync", true)
	var target_parent := get_tree().current_scene
	if target_parent == null:
		target_parent = get_parent()
	target_parent.add_child(instance)
	if caller_hand != null and is_instance_valid(caller_hand):
		instance.global_position = caller_hand.global_position + Vector3(0.0, 0.15, 0.0)
	elif assembler != null and assembler.craft_body != null:
		instance.global_position = assembler.craft_body.to_global(assembler.grid_coord_to_local_pos(coord))
	if instance is RigidBody3D and thruster != null:
		(instance as RigidBody3D).linear_velocity = thruster.velocity


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_grid_window(coord: Vector3i, face_bit: int, enabled: bool) -> void:
	if multiplayer.is_server():
		return
	var assembler := _get_grid_assembler()
	if assembler == null:
		return
	assembler.try_set_window(coord, face_bit, enabled)


const StationCatalogScript := preload("res://game/submarine_coop/data/station_kit_catalog.gd")

@rpc("authority", "call_remote", "reliable")
func _rpc_sync_full_grid_windows(window_map: Dictionary) -> void:
	if multiplayer.is_server():
		return
	var assembler := _get_grid_assembler()
	if assembler == null:
		return
	assembler.apply_window_faces_map(window_map)


func request_set_station(
	coord: Vector3i,
	socket_name: StringName,
	station_scene_path: String,
	rotation_steps_y: int = 0,
	caller_hand: PhysicsHandHolder3D = null
) -> bool:
	if _has_network_peers and not multiplayer.is_server():
		_rpc_request_set_station.rpc_id(1, coord, String(socket_name), station_scene_path, rotation_steps_y)
		return true
	return _execute_authoritative_station_change(coord, socket_name, station_scene_path, rotation_steps_y, caller_hand)


@rpc("any_peer", "reliable")
func _rpc_request_set_station(
	coord: Vector3i,
	socket_name_str: String,
	station_scene_path: String,
	rotation_steps_y: int
) -> void:
	if not multiplayer.is_server():
		return
	var sender_id := multiplayer.get_remote_sender_id()
	var sender_hand: PhysicsHandHolder3D = null
	if session_manager != null and session_manager.players_parent != null:
		var sender_player := session_manager.players_parent.get_node_or_null("Player_%d" % sender_id)
		if sender_player is ModularFPCharacter:
			sender_hand = (sender_player as ModularFPCharacter).hand_holder
	_execute_authoritative_station_change(coord, StringName(socket_name_str), station_scene_path, rotation_steps_y, sender_hand)


func _execute_authoritative_station_change(
	coord: Vector3i,
	socket_name: StringName,
	station_scene_path: String,
	rotation_steps_y: int,
	caller_hand: PhysicsHandHolder3D
) -> bool:
	var assembler := _get_grid_assembler()
	if assembler == null:
		return false
	var check := assembler.can_set_socket_station(coord, socket_name, station_scene_path)
	if not bool(check.get("valid", false)):
		return false
	if caller_hand == null:
		return false
	if not station_scene_path.is_empty():
		if not caller_hand.has_held_tag(&"station_kit"):
			return false
	else:
		if not caller_hand.has_held_tag(&"tool_wrench"):
			return false

	var old_path: String = str(check.get("station_scene_path", ""))
	if not assembler.try_set_socket_station(coord, socket_name, station_scene_path, rotation_steps_y):
		return false

	var ov_key: String = "%s|%s" % [str(coord), String(socket_name)]
	_placed_station_overrides[ov_key] = {
		"coord": coord,
		"socket": String(socket_name),
		"path": station_scene_path,
		"rot": rotation_steps_y,
	}

	if not station_scene_path.is_empty():
		caller_hand.consume_current_item()
	elif not old_path.is_empty():
		var target_parent: Node = get_tree().current_scene if get_tree().current_scene != null else get_parent()
		var drop_pos: Vector3 = caller_hand.global_position + Vector3(0.0, 0.15, 0.0)
		var spawned: Node3D = StationCatalogScript.spawn_station_kit_item(target_parent, drop_pos, old_path)
		if spawned != null:
			spawned.set_meta(&"_dynamic_sync", true)
			if spawned is RigidBody3D and thruster != null:
				(spawned as RigidBody3D).linear_velocity = thruster.velocity
			replicate_station_kit_item(spawned, old_path)

	_discover_craft_nodes()
	if _has_network_peers and multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		_rpc_apply_grid_station.rpc(coord, String(socket_name), station_scene_path, rotation_steps_y)
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_grid_station(
	coord: Vector3i,
	socket_name_str: String,
	station_scene_path: String,
	rotation_steps_y: int
) -> void:
	if multiplayer.is_server():
		return
	var assembler := _get_grid_assembler()
	if assembler == null:
		return
	assembler.try_set_socket_station(coord, StringName(socket_name_str), station_scene_path, rotation_steps_y)
	_discover_craft_nodes()


func request_set_thruster(
	coord: Vector3i,
	face_bit: int,
	enabled: bool,
	orientation_mode: int = 0,
	refund_kit: bool = false,
	caller_hand: PhysicsHandHolder3D = null
) -> bool:
	if _has_network_peers and not multiplayer.is_server():
		_rpc_request_set_thruster.rpc_id(1, coord, face_bit, enabled, orientation_mode, refund_kit)
		return true
	return _execute_authoritative_thruster_change(coord, face_bit, enabled, orientation_mode, refund_kit, caller_hand)


@rpc("any_peer", "reliable")
func _rpc_request_set_thruster(
	coord: Vector3i,
	face_bit: int,
	enabled: bool,
	orientation_mode: int,
	refund_kit: bool
) -> void:
	if not multiplayer.is_server():
		return
	var sender_id := multiplayer.get_remote_sender_id()
	var sender_hand: PhysicsHandHolder3D = null
	if session_manager != null and session_manager.players_parent != null:
		var sender_player := session_manager.players_parent.get_node_or_null("Player_%d" % sender_id)
		if sender_player is ModularFPCharacter:
			sender_hand = (sender_player as ModularFPCharacter).hand_holder
	_execute_authoritative_thruster_change(coord, face_bit, enabled, orientation_mode, refund_kit, sender_hand)


func _execute_authoritative_thruster_change(
	coord: Vector3i,
	face_bit: int,
	enabled: bool,
	orientation_mode: int,
	refund_kit: bool,
	caller_hand: PhysicsHandHolder3D
) -> bool:
	var assembler := _get_grid_assembler()
	if assembler == null:
		return false
	var check := assembler.can_set_thruster(coord, face_bit, enabled)
	if not bool(check.get("valid", false)):
		return false
	if caller_hand == null:
		return false
	if enabled:
		if not caller_hand.has_held_tag(&"thruster_module_kit"):
			return false
	else:
		var holding_kit := caller_hand.has_held_tag(&"thruster_module_kit")
		var holding_wrench := caller_hand.has_held_tag(&"tool_wrench")
		if not holding_kit and not holding_wrench:
			return false
		refund_kit = refund_kit and holding_wrench and not holding_kit

	if not assembler.try_set_thruster(coord, face_bit, enabled, orientation_mode):
		return false

	if enabled:
		caller_hand.consume_current_item()
	elif refund_kit:
		_spawn_refunded_thruster_kit(caller_hand, assembler, coord)

	if _has_network_peers and multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		_rpc_apply_grid_thruster.rpc(coord, face_bit, enabled, orientation_mode)
	return true


func _spawn_refunded_thruster_kit(
	caller_hand: PhysicsHandHolder3D,
	assembler: GridCraftAssembler3D,
	coord: Vector3i
) -> void:
	const THRUSTER_KIT_PATH := "res://game/submarine_coop/items/item_thruster_kit.tscn"
	if not ResourceLoader.exists(THRUSTER_KIT_PATH):
		return
	var kit_scene := load(THRUSTER_KIT_PATH) as PackedScene
	if kit_scene == null:
		return
	var instance := kit_scene.instantiate() as Node3D
	if instance == null:
		return
	instance.set_meta(&"_dynamic_sync", true)
	var target_parent := get_tree().current_scene
	if target_parent == null:
		target_parent = get_parent()
	target_parent.add_child(instance)
	if caller_hand != null and is_instance_valid(caller_hand):
		instance.global_position = caller_hand.global_position + Vector3(0.0, 0.15, 0.0)
	elif assembler != null and assembler.craft_body != null:
		instance.global_position = assembler.craft_body.to_global(assembler.grid_coord_to_local_pos(coord))
	if instance is RigidBody3D and thruster != null:
		(instance as RigidBody3D).linear_velocity = thruster.velocity


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_grid_thruster(coord: Vector3i, face_bit: int, enabled: bool, orientation_mode: int) -> void:
	if multiplayer.is_server():
		return
	var assembler := _get_grid_assembler()
	if assembler == null:
		return
	assembler.try_set_thruster(coord, face_bit, enabled, orientation_mode)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_full_grid_thrusters(thruster_map: Dictionary) -> void:
	if multiplayer.is_server():
		return
	var assembler := _get_grid_assembler()
	if assembler == null:
		return
	assembler.apply_thruster_faces_map(thruster_map)


func _sync_furnaces_and_shops_to_peer(peer_id: int) -> void:
	if not is_inside_tree() or peer_id <= 0:
		return
	for furnace: Node in get_tree().get_nodes_in_group(&"furnace_controllers"):
		if is_instance_valid(furnace) and furnace.has_method(&"sync_to_peer"):
			furnace.call(&"sync_to_peer", peer_id)
	for vendor: Node in get_tree().get_nodes_in_group(&"bunker_vendors"):
		if is_instance_valid(vendor) and vendor.has_method(&"sync_to_peer"):
			vendor.call(&"sync_to_peer", peer_id)


func _sync_station_kit_items_to_peer(peer_id: int) -> void:
	if not is_inside_tree() or peer_id <= 0:
		return
	var item_sync: Node = _get_item_sync()
	if item_sync == null or not item_sync.has_method(&"get_item_id_for_body"):
		return
	for body: Node in get_tree().get_nodes_in_group(&"grabbable_bodies"):
		if body is StationKitItem3D and is_instance_valid(body):
			var item_id: String = str(item_sync.call(&"get_item_id_for_body", body))
			if not item_id.is_empty():
				var st_path: String = (body as StationKitItem3D).station_scene_path
				_rpc_configure_station_kit.rpc_id(peer_id, item_id, st_path)


func replicate_station_kit_item(kit_body: Node, station_scene_path: String) -> void:
	if kit_body == null or station_scene_path.is_empty():
		return
	if not _has_network_peers or not multiplayer.is_server():
		return
	call_deferred(&"_deferred_replicate_station_kit", kit_body, station_scene_path)


func _deferred_replicate_station_kit(kit_body: Node, station_scene_path: String) -> void:
	if not is_instance_valid(kit_body) or not is_inside_tree():
		return
	if not _has_network_peers or not multiplayer.is_server() or multiplayer.get_peers().is_empty():
		return
	var item_sync: Node = _get_item_sync()
	if item_sync == null or not item_sync.has_method(&"get_item_id_for_body"):
		return
	var item_id: String = str(item_sync.call(&"get_item_id_for_body", kit_body))
	if not item_id.is_empty():
		_rpc_configure_station_kit.rpc(item_id, station_scene_path)


func _get_item_sync() -> Node:
	if not is_inside_tree():
		return null
	var syncs: Array[Node] = get_tree().get_nodes_in_group(&"coop_item_syncs")
	if not syncs.is_empty():
		return syncs[0]
	return null


@rpc("authority", "call_remote", "reliable")
func _rpc_configure_station_kit(item_id: String, station_scene_path: String) -> void:
	if multiplayer.is_server() or item_id.is_empty() or station_scene_path.is_empty():
		return
	var item_sync: Node = _get_item_sync()
	if item_sync != null and item_sync.has_method(&"get_item_id_for_body"):
		for body: Node in get_tree().get_nodes_in_group(&"grabbable_bodies"):
			if is_instance_valid(body) and str(item_sync.call(&"get_item_id_for_body", body)) == item_id:
				if body.has_method(&"configure_for_station"):
					body.call(&"configure_for_station", station_scene_path)
				return
	var scene_root: Node = get_tree().current_scene if get_tree().current_scene != null else get_parent()
	if scene_root != null:
		var proxy_node: Node = scene_root.get_node_or_null("Synced_%s" % item_id)
		if proxy_node != null and proxy_node.has_method(&"configure_for_station"):
			proxy_node.call(&"configure_for_station", station_scene_path)


func restart_match() -> void:
	if session_manager != null:
		session_manager.close_session()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().reload_current_scene()
