class_name CoopItemSync3D
extends Node
## Sincronizador modular Host-Autoritativo de itens físicos (Grabbable3D / ItemDispenser3D / PhysicsHandHolder3D).
## Mantém spawns, posições, posses de mão, arremessos e consumos idênticos entre Host e Clientes.

@export var session_manager: CoopSessionManager
@export var sync_interval: float = 0.05

var _items: Dictionary = {} # item_id: String -> RigidBody3D
var _body_to_id: Dictionary = {} # instance_id: int -> String
var _dynamic_meta: Dictionary = {} # item_id: String -> scene_path: String
var _removed_static_ids: Array[String] = []
var _next_dyn_id: int = 1
var _sync_timer: float = 0.0
var _is_multiplayer: bool = false
var _is_host: bool = true
var _pending_hand_item_id: Dictionary = {} # client cache: item_id -> bool
var _remote_holders: Dictionary = {} # client cache: item_id -> peer_id
var _local_slot_override_until: float = 0.0


func _ready() -> void:
	add_to_group(&"coop_item_syncs")
	if session_manager != null:
		session_manager.session_started.connect(_on_session_started)
		session_manager.peer_joined.connect(_on_peer_joined)
	get_tree().node_added.connect(_on_tree_node_added)
	call_deferred("_setup_scene_items")


func _on_tree_node_added(node: Node) -> void:
	if node is ItemDispenser3D:
		var disp := node as ItemDispenser3D
		if not disp.item_spawned.is_connected(_on_dispenser_item_spawned):
			disp.item_spawned.connect(_on_dispenser_item_spawned)
	elif node is RigidBody3D:
		call_deferred(&"_try_register_dynamic_node", node)


func _try_register_dynamic_node(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or not (node is RigidBody3D):
		return
	var body := node as RigidBody3D
	if _body_to_id.has(body.get_instance_id()):
		return
	if body.has_meta(&"_net_proxy_spawn") or body.has_meta(&"_from_dispenser"):
		return
	if _get_grabbable(body) == null:
		return
	var scene_path := body.scene_file_path
	if scene_path.is_empty():
		return
	# Itens que já pertencem a chunks dinâmicos marcados pelo servidor
	if not body.has_meta(&"_dynamic_sync"):
		return
	if _is_multiplayer and not _is_host:
		return
	var item_id := _register_dynamic_item(body)
	if _is_multiplayer and _is_host and not multiplayer.get_peers().is_empty():
		_rpc_spawn_item.rpc(item_id, scene_path, body.global_position, body.global_rotation)


func scan_scene_grabbables() -> void:
	_scan_existing_grabbables()


func clear_removed_static_ids() -> void:
	_removed_static_ids.clear()


func _setup_scene_items() -> void:
	await get_tree().process_frame
	await get_tree().process_frame

	# Conecta todos os dispensers da cena (incluindo os instanciados por ModularCraftAssembler3D)
	for d in get_tree().get_nodes_in_group(&"item_dispensers"):
		if d is ItemDispenser3D:
			var disp := d as ItemDispenser3D
			if not disp.item_spawned.is_connected(_on_dispenser_item_spawned):
				disp.item_spawned.connect(_on_dispenser_item_spawned)

	# Registra itens já presentes na árvore após montagem diferida
	_scan_existing_grabbables()


func _scan_existing_grabbables() -> void:
	var scene_root := get_tree().current_scene
	if scene_root == null:
		scene_root = get_parent()

	for node in get_tree().get_nodes_in_group(&"grabbable_bodies"):
		if not (node is RigidBody3D):
			continue
		var body := node as RigidBody3D
		if _body_to_id.has(body.get_instance_id()):
			continue
		if body.has_meta(&"_from_dispenser") or body.has_meta(&"_dynamic_sync"):
			_register_dynamic_item(body)
		else:
			var sid := "static:" + str(scene_root.get_path_to(body))
			_register_item_with_id(sid, body, "")


func _on_dispenser_item_spawned(instance: Node3D) -> void:
	if not (instance is RigidBody3D):
		return
	if _is_multiplayer and not _is_host:
		return
	var item_id := _register_dynamic_item(instance as RigidBody3D)
	if _is_multiplayer and _is_host and not multiplayer.get_peers().is_empty():
		var scene_path := instance.scene_file_path
		_rpc_spawn_item.rpc(item_id, scene_path, instance.global_position, instance.global_rotation)


func _register_dynamic_item(body: RigidBody3D) -> String:
	var oid := body.get_instance_id()
	if _body_to_id.has(oid):
		return _body_to_id[oid]
	var item_id := "dyn_%d" % _next_dyn_id
	_next_dyn_id += 1
	_register_item_with_id(item_id, body, body.scene_file_path)
	return item_id


func _register_item_with_id(item_id: String, body: RigidBody3D, scene_path: String) -> void:
	_items[item_id] = body
	_body_to_id[body.get_instance_id()] = item_id
	if not scene_path.is_empty():
		_dynamic_meta[item_id] = scene_path
	var g := _get_grabbable(body)
	if g != null and not g.loot_damaged.is_connected(_on_item_loot_damaged):
		g.loot_damaged.connect(_on_item_loot_damaged.bind(item_id))
	if not body.tree_exiting.is_connected(_on_item_tree_exiting):
		body.tree_exiting.connect(_on_item_tree_exiting.bind(item_id, body.get_instance_id()))


func _on_item_loot_damaged(_cur_hp: float, _max_hp: float, _spd: float, item_id: String) -> void:
	if not _is_multiplayer or not _is_host or multiplayer.get_peers().is_empty():
		return
	var b: Variant = _items.get(item_id)
	if not is_instance_valid(b):
		return
	var g := _get_grabbable(b as Node)
	if g != null:
		_rpc_sync_item_health.rpc(item_id, g.get_loot_health_ratio())


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_item_health(item_id: String, health_ratio: float) -> void:
	if multiplayer.is_server() or not _items.has(item_id):
		return
	var b: Variant = _items[item_id]
	if is_instance_valid(b):
		var g := _get_grabbable(b as Node)
		if g != null:
			g.set_loot_health_ratio(health_ratio)


func _on_item_tree_exiting(item_id: String, inst_id: int) -> void:
	var exiting_body: Variant = _items.get(item_id)
	if exiting_body is Node and is_instance_valid(exiting_body) and (exiting_body as Node).has_meta(&"_socket_reparenting"):
		return
	_items.erase(item_id)
	_body_to_id.erase(inst_id)
	_dynamic_meta.erase(item_id)
	if item_id.begins_with("static:") and not _removed_static_ids.has(item_id):
		_removed_static_ids.append(item_id)
	if _is_multiplayer and _is_host and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer() and not multiplayer.get_peers().is_empty():
		_rpc_despawn_item.rpc(item_id)


func _on_session_started(is_mp: bool, host_flag: bool) -> void:
	_is_multiplayer = is_mp
	_is_host = host_flag
	_sync_timer = 0.0

	if not _is_multiplayer:
		return

	if not _is_host:
		# Cliente: limpa itens de dispenser criados localmente no Lobby offline e congela os estáticos
		for d in get_tree().get_nodes_in_group(&"item_dispensers"):
			if d is ItemDispenser3D:
				(d as ItemDispenser3D).clear_spawned_items()
		var to_erase: Array[String] = []
		for item_id in _items.keys():
			var b: Variant = _items[item_id]
			if not is_instance_valid(b) or str(item_id).begins_with("dyn_"):
				to_erase.append(item_id)
				if is_instance_valid(b):
					(b as Node).queue_free()
			else:
				var g := _get_grabbable(b as Node)
				if g != null:
					g.set_network_proxy(true)
		for k in to_erase:
			var b: Variant = _items.get(k)
			if is_instance_valid(b):
				_body_to_id.erase((b as Node).get_instance_id())
			_items.erase(k)
			_dynamic_meta.erase(k)


func _on_peer_joined(peer_id: int) -> void:
	if not _is_host or not multiplayer.is_server():
		return
	_scan_existing_grabbables()
	# Informa itens estáticos já consumidos + todos os itens dinâmicos vivos
	if not _removed_static_ids.is_empty():
		_rpc_remove_static_items.rpc_id(peer_id, _removed_static_ids)
	for item_id in _items.keys():
		var b: Variant = _items[item_id]
		if not is_instance_valid(b):
			continue
		if _dynamic_meta.has(item_id):
			var nb := b as RigidBody3D
			_rpc_spawn_item.rpc_id(peer_id, item_id, _dynamic_meta[item_id], nb.global_position, nb.global_rotation)
	_broadcast_items_state_to_peer(peer_id)


func _physics_process(delta: float) -> void:
	if not _is_multiplayer:
		return

	if _is_host:
		if multiplayer.get_peers().is_empty():
			return
		_sync_timer += delta
		if _sync_timer >= sync_interval:
			_sync_timer = 0.0
			_broadcast_items_state()
	else:
		# Cliente: mantém os itens segurados sincronizados com a mão (HandSlot) do respectivo dono a 60fps
		var my_id := multiplayer.get_unique_id()
		for item_id in _remote_holders.keys():
			var holder_pid: int = int(_remote_holders[item_id])
			if holder_pid <= 0 or not _items.has(item_id):
				continue
			var rb := _items[item_id] as RigidBody3D
			if not is_instance_valid(rb):
				continue
			var holder_hand := _get_player_hand(holder_pid)
			if holder_hand == null:
				continue
			var g_held := _get_grabbable(rb)
			if g_held != null and g_held.is_socket_attached():
				continue
			if holder_pid == my_id:
				var grip_b := g_held.get_grip_rotation_basis() if (g_held != null and g_held.has_method(&"get_grip_rotation_basis")) else Basis.IDENTITY
				rb.global_position = holder_hand.global_position
				rb.global_basis = (holder_hand.global_basis * grip_b).orthonormalized()
			elif g_held != null and g_held.is_stowed:
				rb.global_position = holder_hand.global_position
			else:
				var alpha := clampf(delta * 24.0, 0.0, 1.0)
				rb.global_position = rb.global_position.lerp(holder_hand.global_position, alpha)
				rb.global_basis = rb.global_basis.orthonormalized().slerp(holder_hand.global_basis.orthonormalized(), alpha)


func _collect_sync_payload() -> Array:
	var ids := PackedStringArray()
	var positions := PackedVector3Array()
	var rotations := PackedVector3Array()
	var holders := PackedInt32Array()
	var slot_indices := PackedInt32Array()
	var active_slots_by_peer: Dictionary = {}

	if session_manager != null and session_manager.players_parent != null:
		for child in session_manager.players_parent.get_children():
			if not child.name.begins_with("Player_"):
				continue
			var pid := int(child.name.substr(7))
			var hand := _get_player_hand(pid)
			if hand != null:
				hand.ensure_slots_initialized()
				active_slots_by_peer[pid] = hand.active_slot

	for item_id in _items.keys():
		var b: Variant = _items[item_id]
		if not is_instance_valid(b):
			continue
		var rb := b as RigidBody3D
		ids.append(str(item_id))
		positions.append(rb.global_position)
		rotations.append(rb.global_rotation)
		var holder_pid := 0
		var slot_idx := -1
		var g := _get_grabbable(rb)
		if g != null and g.current_holder != null:
			holder_pid = g.current_holder.get_multiplayer_authority()
			if g.current_hand_holder is PhysicsHandHolder3D:
				slot_idx = (g.current_hand_holder as PhysicsHandHolder3D).slots.find(g)
		holders.append(holder_pid)
		slot_indices.append(slot_idx)
	return [ids, positions, rotations, holders, slot_indices, active_slots_by_peer]


func _broadcast_items_state() -> void:
	var p := _collect_sync_payload()
	if (p[0] as PackedStringArray).is_empty() and (p[5] as Dictionary).is_empty():
		return
	_rpc_sync_items.rpc(p[0], p[1], p[2], p[3], p[4], p[5])


func _broadcast_items_state_to_peer(peer_id: int) -> void:
	var p := _collect_sync_payload()
	if (p[0] as PackedStringArray).is_empty() and (p[5] as Dictionary).is_empty():
		return
	_rpc_sync_items.rpc_id(peer_id, p[0], p[1], p[2], p[3], p[4], p[5])


@rpc("authority", "call_remote", "reliable")
func _rpc_remove_static_items(static_ids: Array) -> void:
	for sid in static_ids:
		var s := str(sid)
		if _items.has(s):
			var b: Variant = _items[s]
			if is_instance_valid(b):
				_body_to_id.erase((b as Node).get_instance_id())
				(b as Node).queue_free()
			_items.erase(s)


@rpc("authority", "call_remote", "reliable")
func _rpc_spawn_item(item_id: String, scene_path: String, pos: Vector3, rot: Vector3) -> void:
	if multiplayer.is_server() or _items.has(item_id) or scene_path.is_empty():
		return
	var ps := load(scene_path) as PackedScene
	if ps == null:
		return
	var instance := ps.instantiate() as RigidBody3D
	if instance == null:
		return
	instance.set_meta(&"_net_proxy_spawn", true)
	instance.name = "Synced_%s" % item_id
	var scene_root := get_tree().current_scene
	if scene_root == null:
		scene_root = get_parent()
	scene_root.add_child(instance)
	instance.global_position = pos
	instance.global_rotation = rot
	var g := _get_grabbable(instance)
	if g != null:
		g.set_network_proxy(true)
	_register_item_with_id(item_id, instance, scene_path)


@rpc("authority", "call_remote", "reliable")
func _rpc_despawn_item(item_id: String) -> void:
	if multiplayer.is_server():
		return
	if _items.has(item_id):
		var b: Variant = _items[item_id]
		if is_instance_valid(b):
			var g := _get_grabbable(b as Node)
			if g != null:
				var my_hand := _get_player_hand(multiplayer.get_unique_id())
				if my_hand != null:
					my_hand.clear_item_reference(g)
			_body_to_id.erase((b as Node).get_instance_id())
			(b as Node).queue_free()
		_items.erase(item_id)
		_dynamic_meta.erase(item_id)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_items(
	ids: PackedStringArray,
	positions: PackedVector3Array,
	rotations: PackedVector3Array,
	holders: PackedInt32Array,
	slot_indices: PackedInt32Array,
	active_slots_by_peer: Dictionary
) -> void:
	if multiplayer.is_server():
		return
	var my_id := multiplayer.get_unique_id()
	var slots_by_peer: Dictionary = {} # peer_id -> Array[Grabbable3D]
	_remote_holders.clear()

	for i in range(ids.size()):
		var item_id := ids[i]
		if not _items.has(item_id):
			continue
		var rb := _items[item_id] as RigidBody3D
		if not is_instance_valid(rb):
			continue
		var g := _get_grabbable(rb)
		if g != null:
			g.set_network_proxy(true)
		var holder_pid := holders[i]
		if holder_pid > 0:
			_remote_holders[item_id] = holder_pid
			if g != null:
				if not slots_by_peer.has(holder_pid):
					var arr: Array[Grabbable3D] = [null, null, null]
					slots_by_peer[holder_pid] = arr
				var target_arr: Array[Grabbable3D] = slots_by_peer[holder_pid]
				var s_idx := clampi(slot_indices[i] if i < slot_indices.size() else 0, 0, target_arr.size() - 1)
				if s_idx < 0:
					s_idx = 0
				target_arr[s_idx] = g
			if holder_pid == my_id or _get_player_hand(holder_pid) != null:
				# Posição atualizada a 60fps no _physics_process em relação ao HandSlot do dono
				continue
		elif g != null and g.is_stowed:
			g.set_stowed(false, true)
		rb.global_position = positions[i]
		rb.global_rotation = rotations[i]

	var now := Time.get_ticks_msec() * 0.001
	if session_manager != null and session_manager.players_parent != null:
		for child in session_manager.players_parent.get_children():
			if not child.name.begins_with("Player_"):
				continue
			var pid := int(child.name.substr(7))
			var hand := _get_player_hand(pid)
			if hand != null:
				var peer_slots: Array[Grabbable3D] = slots_by_peer.get(pid, [] as Array[Grabbable3D])
				var next_active := hand.active_slot
				if not (pid == my_id and now < _local_slot_override_until) and active_slots_by_peer.has(pid):
					next_active = int(active_slots_by_peer[pid])
				hand.apply_network_slots(peer_slots, next_active)


# === Pedidos de Ação Cliente -> Host ===

func get_item_id_for_body(body: Node) -> String:
	if body == null:
		return ""
	return str(_body_to_id.get(body.get_instance_id(), ""))


func client_request_grab(grabbable: Grabbable3D) -> void:
	if not _is_multiplayer or _is_host or grabbable == null or grabbable.body == null:
		return
	var item_id := get_item_id_for_body(grabbable.body)
	if not item_id.is_empty():
		_rpc_request_grab.rpc_id(1, item_id)


func client_request_drop(inherited_vel: Vector3) -> void:
	if not _is_multiplayer or _is_host:
		return
	_rpc_request_drop.rpc_id(1, inherited_vel)


func client_request_throw(aim_dir: Vector3, inherited_vel: Vector3) -> void:
	if not _is_multiplayer or _is_host:
		return
	_rpc_request_throw.rpc_id(1, aim_dir, inherited_vel)


func client_request_use_held() -> void:
	if not _is_multiplayer or _is_host:
		return
	_rpc_request_use_held.rpc_id(1)


func client_request_select_slot(slot_idx: int) -> void:
	if not _is_multiplayer or _is_host:
		return
	_local_slot_override_until = (Time.get_ticks_msec() * 0.001) + 0.18
	_rpc_request_select_slot.rpc_id(1, slot_idx)


@rpc("any_peer", "reliable")
func _rpc_request_select_slot(slot_idx: int) -> void:
	if not multiplayer.is_server():
		return
	var hand := _get_player_hand(multiplayer.get_remote_sender_id())
	if hand != null and hand.select_slot(slot_idx):
		_broadcast_items_state()


@rpc("any_peer", "reliable")
func _rpc_request_grab(item_id: String) -> void:
	if not multiplayer.is_server() or not _items.has(item_id):
		return
	var sender_id := multiplayer.get_remote_sender_id()
	var hand := _get_player_hand(sender_id)
	var rb := _items[item_id] as RigidBody3D
	if hand == null or not is_instance_valid(rb):
		return
	var g := _get_grabbable(rb)
	if g != null:
		if hand.grab_item(g):
			_broadcast_items_state()


@rpc("any_peer", "reliable")
func _rpc_request_drop(inherited_vel: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var hand := _get_player_hand(multiplayer.get_remote_sender_id())
	if hand != null and hand.is_holding_item():
		hand.drop_current_item(inherited_vel)
		_broadcast_items_state()


@rpc("any_peer", "reliable")
func _rpc_request_throw(aim_dir: Vector3, inherited_vel: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var hand := _get_player_hand(multiplayer.get_remote_sender_id())
	if hand != null and hand.is_holding_item():
		hand.throw_current_item(aim_dir, inherited_vel)
		_broadcast_items_state()


@rpc("any_peer", "reliable")
func _rpc_request_use_held() -> void:
	if not multiplayer.is_server():
		return
	var hand := _get_player_hand(multiplayer.get_remote_sender_id())
	if hand != null and hand.is_holding_item():
		hand.activate_held_item()


func _get_player_hand(peer_id: int) -> PhysicsHandHolder3D:
	if session_manager == null or session_manager.players_parent == null:
		return null
	var p := session_manager.players_parent.get_node_or_null("Player_%d" % peer_id)
	if p == null:
		return null
	for child in p.find_children("*", "Marker3D", true, false):
		if child is PhysicsHandHolder3D:
			return child as PhysicsHandHolder3D
	return null


func _get_grabbable(node: Node) -> Grabbable3D:
	if node == null:
		return null
	for c in node.get_children():
		if c is Grabbable3D:
			return c as Grabbable3D
	return null
