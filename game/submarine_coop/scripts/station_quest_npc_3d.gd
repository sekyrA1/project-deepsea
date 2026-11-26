class_name StationQuestNPC3D
extends Node3D
## NPC Comandante da Estação (Cápsula Seca): entrega a Quest do Setor,
## orienta o jogador em diálogo 3D, recebe o Troféu do Boss e libera a viagem para a Próxima Estação.

@export var npc_visual_root: Node3D
@export var npc_right_arm: Node3D
@export var quest_marker_root: Node3D
@export var quest_marker_label: Label3D
@export var npc_interactable: Interactable3D
@export var trophy_receptor: DropReceptorArea3D
@export var header_label: Label3D
@export var dialogue_label: Label3D
@export var npc_sound: SpatialSoundEmitter3D

@export var npc_name: String = "Cap. Barbatana"

var _quest_manager: SectorQuestManager
var _economy_manager: SectorEconomyManager
var _director: EndlessSectorDirector3D
var _base_marker_y: float = 2.35
var _anim_t: float = 0.0


func _ready() -> void:
	add_to_group(&"station_quest_npcs")
	if quest_marker_root != null:
		_base_marker_y = quest_marker_root.position.y
	if trophy_receptor != null:
		trophy_receptor.accepted_tag = &"boss_trophy"
		trophy_receptor.item_received.connect(_on_trophy_deposited)
	if npc_interactable != null:
		npc_interactable.interaction_completed.connect(_on_npc_interacted)

	call_deferred(&"_bind_managers")


func _process(delta: float) -> void:
	_anim_t += delta
	if quest_marker_root != null:
		quest_marker_root.position.y = _base_marker_y + sin(_anim_t * 2.6) * 0.08
		quest_marker_root.rotate_y(delta * 1.4)

	if npc_visual_root != null:
		npc_visual_root.position.y = sin(_anim_t * 2.0) * 0.025
		_face_nearest_player(delta)

	if npc_right_arm != null:
		npc_right_arm.rotation.z = -0.35 + sin(_anim_t * 3.1) * 0.12


func _face_nearest_player(delta: float) -> void:
	if not is_inside_tree():
		return
	var best: Node3D = null
	var best_sq := 64.0
	for n in get_tree().get_nodes_in_group(&"players"):
		if n is Node3D and is_instance_valid(n):
			var d_sq := global_position.distance_squared_to((n as Node3D).global_position)
			if d_sq < best_sq:
				best_sq = d_sq
				best = n as Node3D
	if best == null:
		return
	var to_p := best.global_position - npc_visual_root.global_position
	to_p.y = 0.0
	if to_p.length_squared() < 0.01:
		return
	var target_yaw := atan2(to_p.x, to_p.z)
	npc_visual_root.global_rotation.y = lerp_angle(npc_visual_root.global_rotation.y, target_yaw, clampf(delta * 5.0, 0.0, 1.0))


func _bind_managers() -> void:
	for n in get_tree().get_nodes_in_group(&"quest_managers"):
		_quest_manager = n as SectorQuestManager
		break
	for n in get_tree().get_nodes_in_group(&"economy_managers"):
		_economy_manager = n as SectorEconomyManager
		break
	for n in get_tree().get_nodes_in_group(&"sector_directors"):
		_director = n as EndlessSectorDirector3D
		break

	if _quest_manager != null and not _quest_manager.quest_updated.is_connected(_on_quest_updated):
		_quest_manager.quest_updated.connect(_on_quest_updated)
	if _economy_manager != null:
		if not _economy_manager.credits_changed.is_connected(_on_economy_changed):
			_economy_manager.credits_changed.connect(_on_economy_changed)
		if not _economy_manager.upgrade_purchased.is_connected(_on_upgrade_purchased):
			_economy_manager.upgrade_purchased.connect(_on_upgrade_purchased)
		if not _economy_manager.sector_changed.is_connected(_on_sector_changed):
			_economy_manager.sector_changed.connect(_on_sector_changed)

	_refresh_npc_ui()


func _on_quest_updated(_state: int, _title: String, _objective: String, _coords: String) -> void:
	_refresh_npc_ui()


func _on_economy_changed(_total: int, _delta: int, _reason: String) -> void:
	_refresh_npc_ui()


func _on_upgrade_purchased(_id: StringName, _lvl: int) -> void:
	_refresh_npc_ui()


func _on_sector_changed(_new_sector: int) -> void:
	_refresh_npc_ui()


func _on_trophy_deposited(grabbable: Grabbable3D) -> void:
	if not _is_authoritative():
		return
	if _quest_manager != null and _quest_manager.complete_quest_with_trophy(grabbable):
		_play_sfx(&"coin_deposit")
	else:
		_play_sfx(&"weapon_empty")


func _on_npc_interacted(interactor: Node) -> void:
	if not _is_authoritative() or _quest_manager == null:
		return
	match _quest_manager.current_state:
		SectorQuestManager.QuestState.AVAILABLE:
			if _quest_manager.accept_quest():
				_play_sfx(&"fuse_snap")
		SectorQuestManager.QuestState.ACTIVE_HUNT, \
		SectorQuestManager.QuestState.TROPHY_DROPPED, \
		SectorQuestManager.QuestState.READY_TO_TURN_IN:
			if _quest_manager.try_turn_in_from_holder(interactor):
				_play_sfx(&"coin_deposit")
			else:
				_play_sfx(&"creature_chirp")
		SectorQuestManager.QuestState.COMPLETED:
			if _director != null:
				_play_sfx(&"coin_deposit")
				_director.advance_to_next_island()


func _refresh_npc_ui() -> void:
	var sector_num := _economy_manager.sector_index if _economy_manager != null else 1
	var credits := _economy_manager.scrap_credits if _economy_manager != null else 0
	var w_lvl := _economy_manager.weapon_upgrade_level if _economy_manager != null else 0
	var h_lvl := _economy_manager.hull_upgrade_level if _economy_manager != null else 0

	if header_label != null:
		header_label.text = "%s  |  ESTAÇÃO %02d  |  %d CR\nARMAS Nv.%d  |  CASCO Nv.%d" % [
			npc_name, sector_num, credits, w_lvl, h_lvl
		]

	if _quest_manager == null:
		return

	var speech := ""
	var prompt := "Falar com " + npc_name
	var marker_txt := "!"
	var marker_col := Color(1.0, 0.85, 0.2)

	match _quest_manager.current_state:
		SectorQuestManager.QuestState.AVAILABLE:
			marker_txt = "!"
			marker_col = Color(1.0, 0.85, 0.18)
			prompt = "Aceitar Quest (%s)" % _quest_manager.current_boss_name
			speech = "\"Ei marujo! %s bloqueou a rota.\nAperte [E] em mim para ACEITAR A QUEST e abrir a saída!\"" % _quest_manager.current_boss_name
		SectorQuestManager.QuestState.ACTIVE_HUNT:
			marker_txt = "*"
			marker_col = Color(0.32, 0.88, 1.0)
			prompt = "Caçada Ativa: Derrote o Boss e colete o Núcleo"
			speech = "\"A barreira está aberta! Encha o casco de loot,\nderrote o Boss e traga o Núcleo dele de volta!\""
		SectorQuestManager.QuestState.TROPHY_DROPPED:
			marker_txt = "?"
			marker_col = Color(0.98, 0.45, 0.88)
			prompt = "Colete o Núcleo do Boss caído na arena"
			speech = "\"Ouvi a explosão lá fora! Pegue o Núcleo do Boss\nna arena e traga aqui para a Estação!\""
		SectorQuestManager.QuestState.READY_TO_TURN_IN:
			marker_txt = "?"
			marker_col = Color(0.98, 0.35, 0.85)
			prompt = "Entregar Núcleo do Boss"
			speech = "\"Ótimo trabalho! Fale comigo [E] com o Núcleo na mão\n(ou jogue na Bandeja) para liberar as coordenadas!\""
		SectorQuestManager.QuestState.COMPLETED:
			marker_txt = "OK"
			marker_col = Color(0.28, 0.96, 0.45)
			prompt = "Viajar para Estação %02d" % (_quest_manager.current_sector + 1)
			speech = "\"Rota traçada: %s\nUse a loja se precisar e aperte [E] em mim para PARTIR!\"" % _quest_manager.next_station_coords

	if dialogue_label != null:
		dialogue_label.text = speech
	if npc_interactable != null:
		npc_interactable.action_prompt = prompt
	if quest_marker_label != null:
		quest_marker_label.text = marker_txt
		quest_marker_label.modulate = marker_col


func _play_sfx(preset: StringName) -> void:
	if npc_sound != null and npc_sound.is_inside_tree():
		npc_sound.stream = ProceduralSoundLibrary.get_stream(preset, false)
		npc_sound.play_sfx()


func _is_authoritative() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()
