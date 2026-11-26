class_name CoopSessionManager
extends Node
## Gerenciador modular de sessão Co-op via ENet (Host / Join / Solo Offline).
## Totalmente agnóstico de jogo: spawna qualquer player_scene usando MultiplayerSpawner
## e configura a autoridade de rede automaticamente pelo peer_id.

signal session_started(is_multiplayer: bool, is_host: bool)
signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
signal connection_failed(reason: String)

@export var player_scene: PackedScene
@export var players_parent: Node3D
@export var spawn_points: Array[Marker3D] = []
## Se verdadeiro, posiciona novos jogadores na posição mundial fixa abaixo em vez dos SpawnPoints relativos ao craft.
@export var spawn_as_world_override: bool = false
@export var world_spawn_position: Vector3 = Vector3(0.0, 0.1, 0.5)
@export var default_port: int = 7777
@export var max_clients: int = 4

var _spawned_players: Dictionary = {}


func _ready() -> void:
	add_to_group(&"session_managers")
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func start_solo() -> void:
	close_session()
	if not multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_spawn_player_for_peer(1)
	session_started.emit(false, true)


func host_game(port: int = -1) -> Error:
	close_session()
	var use_port := default_port if port <= 0 else port
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(use_port, max_clients)
	if err != OK:
		connection_failed.emit("Não foi possível abrir servidor na porta %d (erro %d)." % [use_port, err])
		return err
	multiplayer.multiplayer_peer = peer
	_spawn_player_for_peer(1)
	session_started.emit(true, true)
	return OK


func join_game(address: String = "127.0.0.1", port: int = -1) -> Error:
	close_session()
	var use_port := default_port if port <= 0 else port
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, use_port)
	if err != OK:
		connection_failed.emit("Falha ao conectar em %s:%d (erro %d)." % [address, use_port, err])
		return err
	multiplayer.multiplayer_peer = peer
	return OK


func close_session() -> void:
	for pid in _spawned_players.keys():
		var p: Node = _spawned_players[pid]
		if is_instance_valid(p):
			p.queue_free()
	_spawned_players.clear()
	if multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func _on_peer_connected(peer_id: int) -> void:
	peer_joined.emit(peer_id)
	if multiplayer.is_server():
		# Envia primeiro os jogadores já existentes (com posição atual) para o novo cliente
		for existing_id in _spawned_players.keys():
			var existing_node: Node = _spawned_players[existing_id]
			if existing_id != peer_id and is_instance_valid(existing_node) and existing_node is Node3D:
				_rpc_spawn_player.rpc_id(peer_id, existing_id, (existing_node as Node3D).global_transform, -1)
		# Spawna o novo jogador uma única vez em todos os peers (incluindo o Host via call_local)
		var spawn_idx := _get_spawn_index(peer_id)
		_rpc_spawn_player.rpc(peer_id, _get_spawn_transform(peer_id), spawn_idx)


func _on_peer_disconnected(peer_id: int) -> void:
	peer_left.emit(peer_id)
	if _spawned_players.has(peer_id):
		var node: Node = _spawned_players[peer_id]
		if is_instance_valid(node):
			node.queue_free()
		_spawned_players.erase(peer_id)
	if multiplayer.is_server():
		_rpc_despawn_player.rpc(peer_id)


func _on_connected_to_server() -> void:
	session_started.emit(true, false)


func _on_connection_failed() -> void:
	connection_failed.emit("Tempo esgotado ou servidor não encontrado.")
	close_session()


func _on_server_disconnected() -> void:
	connection_failed.emit("O Host encerrou a sessão.")
	close_session()


func _spawn_player_for_peer(peer_id: int) -> void:
	_rpc_spawn_player(peer_id, _get_spawn_transform(peer_id), _get_spawn_index(peer_id))


@rpc("authority", "call_local", "reliable")
func _rpc_spawn_player(peer_id: int, spawn_xform: Transform3D, spawn_idx: int = -1) -> void:
	if _spawned_players.has(peer_id) or player_scene == null or players_parent == null:
		return
	var player_name := "Player_%d" % peer_id
	var existing := players_parent.get_node_or_null(player_name)
	if existing != null:
		_spawned_players[peer_id] = existing
		return
	var resolved_xform := spawn_xform
	if not spawn_as_world_override and spawn_idx >= 0 and spawn_idx < spawn_points.size() and is_instance_valid(spawn_points[spawn_idx]):
		resolved_xform = spawn_points[spawn_idx].global_transform
	var instance := player_scene.instantiate() as Node3D
	instance.name = player_name
	instance.set_multiplayer_authority(peer_id, true)
	players_parent.add_child(instance)
	instance.global_transform = resolved_xform
	if instance is CharacterBody3D:
		(instance as CharacterBody3D).velocity = Vector3.ZERO
	_spawned_players[peer_id] = instance


@rpc("authority", "call_local", "reliable")
func _rpc_despawn_player(peer_id: int) -> void:
	if _spawned_players.has(peer_id):
		var node: Node = _spawned_players[peer_id]
		if is_instance_valid(node):
			node.queue_free()
		_spawned_players.erase(peer_id)


func _get_spawn_index(peer_id: int) -> int:
	if spawn_points.is_empty():
		return -1
	if peer_id == 1:
		return 0
	var keys := _spawned_players.keys()
	var existing_pos := keys.find(peer_id)
	if existing_pos >= 0:
		return existing_pos % spawn_points.size()
	return _spawned_players.size() % spawn_points.size()


func _get_spawn_transform(peer_id: int) -> Transform3D:
	if spawn_as_world_override or spawn_points.is_empty():
		return Transform3D(Basis.IDENTITY, world_spawn_position)
	var idx := _get_spawn_index(peer_id)
	return spawn_points[idx].global_transform
