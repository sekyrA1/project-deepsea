class_name StationQuestBoard3D
extends Node3D
## Terminal 3D diegético da Estação: exibe estado da Quest, créditos e níveis de upgrade no mundo 3D
## (sem poluir a HUD de tela), aceita Troféu do Boss e dispara a viagem para a Próxima Estação.

@export var trophy_receptor: DropReceptorArea3D
@export var action_interactable: Interactable3D
@export var header_label: Label3D
@export var status_label: Label3D
@export var action_label: Label3D
@export var status_beacon_mesh: MeshInstance3D
@export var board_sound: SpatialSoundEmitter3D

var _quest_manager: SectorQuestManager
var _economy_manager: SectorEconomyManager
var _director: EndlessSectorDirector3D
var _mat_indicator: StandardMaterial3D


func _ready() -> void:
	if status_beacon_mesh != null:
		_mat_indicator = StandardMaterial3D.new()
		_mat_indicator.emission_enabled = true
		_mat_indicator.emission_energy_multiplier = 1.4
		status_beacon_mesh.material_override = _mat_indicator

	if trophy_receptor != null:
		trophy_receptor.accepted_tag = &"boss_trophy"
		trophy_receptor.item_received.connect(_on_trophy_deposited)
	if action_interactable != null:
		action_interactable.interaction_completed.connect(_on_action_interacted)

	call_deferred(&"_bind_managers")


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

	_refresh_board_visuals()


func _on_quest_updated(_state: int, _title: String, _objective: String, _coords: String) -> void:
	_refresh_board_visuals()


func _on_economy_changed(_total: int, _delta: int, _reason: String) -> void:
	_refresh_board_visuals()


func _on_upgrade_purchased(_id: StringName, _lvl: int) -> void:
	_refresh_board_visuals()


func _on_sector_changed(_new_sector: int) -> void:
	_refresh_board_visuals()


func _on_trophy_deposited(grabbable: Grabbable3D) -> void:
	if not _is_authoritative():
		return
	if _quest_manager != null and _quest_manager.complete_quest_with_trophy(grabbable):
		_play_sfx(&"coin_deposit")
	else:
		_play_sfx(&"weapon_empty")


func _on_action_interacted(interactor: Node) -> void:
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
				_play_sfx(&"weapon_empty")
		SectorQuestManager.QuestState.COMPLETED:
			if _director != null:
				_play_sfx(&"coin_deposit")
				_director.advance_to_next_island()


func _refresh_board_visuals() -> void:
	var sector_num := _economy_manager.sector_index if _economy_manager != null else 1
	var credits := _economy_manager.scrap_credits if _economy_manager != null else 0
	var w_lvl := _economy_manager.weapon_upgrade_level if _economy_manager != null else 0
	var h_lvl := _economy_manager.hull_upgrade_level if _economy_manager != null else 0

	if header_label != null:
		header_label.text = "ESTAÇÃO %02d  |  CRÉDITOS: %d CR\nARMAS Nv.%d  |  CASCO Nv.%d" % [
			sector_num, credits, w_lvl, h_lvl
		]

	if _quest_manager == null:
		return

	var indicator_col := Color(0.95, 0.78, 0.18)
	var btn_text := "ACEITAR QUEST [E]"

	match _quest_manager.current_state:
		SectorQuestManager.QuestState.AVAILABLE:
			indicator_col = Color(0.96, 0.78, 0.18)
			btn_text = "[E] ACEITAR QUEST & ABRIR SAÍDA"
		SectorQuestManager.QuestState.ACTIVE_HUNT:
			indicator_col = Color(0.25, 0.82, 0.98)
			btn_text = "SAÍDA ABERTA - CAÇADA EM CURSO"
		SectorQuestManager.QuestState.TROPHY_DROPPED:
			indicator_col = Color(0.95, 0.45, 0.85)
			btn_text = "COLETE O NÚCLEO DO BOSS NA ARENA!"
		SectorQuestManager.QuestState.READY_TO_TURN_IN:
			indicator_col = Color(0.95, 0.35, 0.88)
			btn_text = "[E] ENTREGAR NÚCLEO (OU JOGUE NO FUNIL)"
		SectorQuestManager.QuestState.COMPLETED:
			indicator_col = Color(0.22, 0.95, 0.45)
			btn_text = "[E] VIAJAR PARA ESTAÇÃO %02d" % (_quest_manager.current_sector + 1)

	if status_label != null:
		var coords_line := ""
		if not _quest_manager.next_station_coords.is_empty():
			coords_line = "\nCOORD: " + _quest_manager.next_station_coords
		status_label.text = "%s\n%s%s" % [
			_quest_manager.get_quest_title(),
			_quest_manager.get_objective_text(),
			coords_line
		]
	if action_label != null:
		action_label.text = btn_text
	if action_interactable != null:
		action_interactable.action_prompt = btn_text
	if _mat_indicator != null:
		_mat_indicator.albedo_color = indicator_col
		_mat_indicator.emission = indicator_col


func _play_sfx(preset: StringName) -> void:
	if board_sound != null and board_sound.is_inside_tree():
		board_sound.stream = ProceduralSoundLibrary.get_stream(preset, false)
		board_sound.play_sfx()


func _is_authoritative() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()
