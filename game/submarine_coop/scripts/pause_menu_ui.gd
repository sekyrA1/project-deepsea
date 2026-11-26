class_name PauseMenuUI
extends CanvasLayer
## Menu de Pausa e Configurações in-game com estética Abissal-Industrial.
## Garante que sessões Co-op nunca congelem `get_tree().paused`, mantendo simulação e rede ENet vivas,
## e gerencia cursor/bloqueio via grupo `&"ui_blocking_input"` no painel visível.

signal pause_opened
signal pause_closed
signal disconnect_requested
signal restart_requested

const SETTINGS_FILE := "user://game_settings.cfg"
const SETTINGS_SECTION := "gameplay_audio"
const GROUP_PAUSE_MENUS := &"pause_menus"
const GROUP_UI_BLOCKING := &"ui_blocking_input"
const GROUP_FP_CONTROLLERS := &"player_fp_controllers"
const BUS_MASTER := &"Master"
const BUS_SFX := &"SFX"
const BUS_VOICE := &"VoiceProximity3D"
const DEFAULT_SENSITIVITY := 0.0024
const MIN_SENSITIVITY := 0.0005
const MAX_SENSITIVITY := 0.0060

const ProximityVoiceScript := preload("res://addons/coop_enet_session/proximity_voice_chat_3d.gd")

const COL_VOID := Color(0.014, 0.024, 0.030, 0.78)
const COL_IRON_BG := Color(0.068, 0.078, 0.080, 0.96)
const COL_IRON_INSET := Color(0.045, 0.052, 0.056, 0.96)
const COL_BRASS := Color(0.58, 0.37, 0.16, 0.95)
const COL_BRASS_HOT := Color(0.84, 0.56, 0.22, 1.0)
const COL_AMBER := Color(0.96, 0.64, 0.22, 1.0)
const COL_TEAL := Color(0.30, 0.78, 0.72, 1.0)
const COL_EMERALD := Color(0.36, 0.80, 0.52, 1.0)
const COL_RUST_RED := Color(0.84, 0.30, 0.22, 1.0)
const COL_TEXT_MAIN := Color(0.92, 0.90, 0.84, 1.0)
const COL_TEXT_MUTED := Color(0.62, 0.65, 0.60, 1.0)

@export var session_manager: CoopSessionManager
@export var match_manager: CoopMatchManager
@export var lobby_ui: CanvasLayer

var _dim_overlay: ColorRect
var _panel_root: PanelContainer
var _main_view: VBoxContainer
var _controls_view: VBoxContainer
var _session_badge: Label
var _coop_notice_label: Label
var _restart_btn: Button
var _disconnect_btn: Button
var _settings_refs: Dictionary = {}
var _opened_frame: int = -1
var _settings_signal_bound: bool = false


func _init() -> void:
	add_to_group(GROUP_PAUSE_MENUS)


func _ready() -> void:
	layer = 25
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not is_in_group(GROUP_PAUSE_MENUS):
		add_to_group(GROUP_PAUSE_MENUS)

	ensure_audio_buses(get_tree())
	load_and_apply_settings(get_tree())
	_build_ui()
	_bind_tree_audio_hook()
	_bind_match_signals()
	refresh_settings_ui()


func _exit_tree() -> void:
	if _panel_root != null and _panel_root.is_in_group(GROUP_UI_BLOCKING):
		_panel_root.remove_from_group(GROUP_UI_BLOCKING)
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if not is_open():
		return
	if Engine.get_process_frames() == _opened_frame:
		return
	if event.is_action_pressed(&"ui_cancel"):
		handle_cancel()
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.set_input_as_handled()


func bind_managers(p_session: CoopSessionManager, p_match: CoopMatchManager, p_lobby: CanvasLayer = null) -> void:
	session_manager = p_session
	match_manager = p_match
	if p_lobby != null:
		lobby_ui = p_lobby
	_bind_match_signals()
	_refresh_session_labels()


func is_open() -> bool:
	return visible and _panel_root != null and _panel_root.visible


func open_pause() -> bool:
	if not can_open_pause():
		return false
	_opened_frame = Engine.get_process_frames()
	_show_main_view()
	_refresh_session_labels()
	refresh_settings_ui()

	visible = true
	if _dim_overlay != null:
		_dim_overlay.visible = true
	if _panel_root != null:
		_panel_root.visible = true
		if not _panel_root.is_in_group(GROUP_UI_BLOCKING):
			_panel_root.add_to_group(GROUP_UI_BLOCKING)

	if _is_strictly_singleplayer():
		get_tree().paused = true
	else:
		get_tree().paused = false

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause_opened.emit()
	return true


func close_pause(capture_mouse: bool = true) -> void:
	var was_open: bool = visible or (_panel_root != null and _panel_root.is_in_group(GROUP_UI_BLOCKING))
	if _panel_root != null:
		if _panel_root.is_in_group(GROUP_UI_BLOCKING):
			_panel_root.remove_from_group(GROUP_UI_BLOCKING)
		_panel_root.visible = false
	if _dim_overlay != null:
		_dim_overlay.visible = false
	visible = false

	if is_inside_tree():
		get_tree().paused = false
		if capture_mouse and not _is_other_ui_blocking():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if was_open:
		pause_closed.emit()


func toggle_pause() -> bool:
	if is_open():
		close_pause(true)
		return false
	return open_pause()


func handle_cancel() -> void:
	if not is_open():
		return
	if _controls_view != null and _controls_view.visible:
		_show_main_view()
		return
	close_pause(true)


func can_open_pause() -> bool:
	if not is_inside_tree():
		return false
	if is_open():
		return false
	if lobby_ui != null and is_instance_valid(lobby_ui) and lobby_ui.visible:
		return false
	if match_manager != null and is_instance_valid(match_manager):
		if int(match_manager.current_state) != int(CoopMatchManager.MatchState.PLAYING):
			return false
	if _is_other_ui_blocking():
		return false
	return true


func _is_other_ui_blocking() -> bool:
	if not is_inside_tree():
		return false
	for raw_node in get_tree().get_nodes_in_group(GROUP_UI_BLOCKING):
		var node: Node = raw_node as Node
		if node == null or node == _panel_root or node == self:
			continue
		if node is CanvasItem and (node as CanvasItem).visible:
			return true
		if node is CanvasLayer and (node as CanvasLayer).visible:
			return true
	return false


func _is_strictly_singleplayer() -> bool:
	if not is_inside_tree():
		return false
	if bool(get_tree().root.get_meta(&"is_coop_session", false)):
		return false
	if multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		return false
	if not multiplayer.get_peers().is_empty():
		return false
	return true


func _is_host_or_solo() -> bool:
	if _is_strictly_singleplayer():
		return true
	if multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		return multiplayer.is_server()
	return true


func _bind_match_signals() -> void:
	if match_manager != null and is_instance_valid(match_manager):
		if not match_manager.match_state_changed.is_connected(_on_match_state_changed):
			match_manager.match_state_changed.connect(_on_match_state_changed)
	if session_manager != null and is_instance_valid(session_manager):
		if not session_manager.connection_failed.is_connected(_on_session_ended):
			session_manager.connection_failed.connect(_on_session_ended)


func _on_match_state_changed(new_state: int, _reason: String) -> void:
	if new_state != int(CoopMatchManager.MatchState.PLAYING) and is_open():
		close_pause(false)


func _on_session_ended(_reason: String) -> void:
	if is_open():
		close_pause(false)


func _build_ui() -> void:
	_dim_overlay = ColorRect.new()
	_dim_overlay.name = "PauseDimOverlay"
	_dim_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim_overlay.color = COL_VOID
	_dim_overlay.visible = false
	_dim_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim_overlay)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim_overlay.add_child(center)

	_panel_root = PanelContainer.new()
	_panel_root.name = "PausePanelRoot"
	_panel_root.custom_minimum_size = Vector2(560.0, 0.0)
	_panel_root.visible = false
	_panel_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel_root.add_theme_stylebox_override(&"panel", create_abyssal_panel_style(COL_IRON_BG, COL_BRASS, 2))
	center.add_child(_panel_root)

	var outer_margin: MarginContainer = MarginContainer.new()
	outer_margin.add_theme_constant_override(&"margin_left", 22)
	outer_margin.add_theme_constant_override(&"margin_right", 22)
	outer_margin.add_theme_constant_override(&"margin_top", 18)
	outer_margin.add_theme_constant_override(&"margin_bottom", 20)
	_panel_root.add_child(outer_margin)

	var root_col: VBoxContainer = VBoxContainer.new()
	root_col.add_theme_constant_override(&"separation", 12)
	outer_margin.add_child(root_col)

	var header_strip: PanelContainer = create_riveted_header_bar(
		"PAUSA TÁTICA // CONTROLE DE BORDO",
		"SISTEMA INDUSTRIAL SUBMERSO"
	)
	root_col.add_child(header_strip)

	var badge_row: HBoxContainer = HBoxContainer.new()
	badge_row.add_theme_constant_override(&"separation", 8)
	root_col.add_child(badge_row)

	_session_badge = Label.new()
	_session_badge.name = "SessionModeBadge"
	_session_badge.text = "EXPEDIÇÃO SOLO"
	_session_badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_session_badge.add_theme_font_size_override(&"font_size", 12)
	_session_badge.add_theme_color_override(&"font_color", COL_AMBER)
	badge_row.add_child(_session_badge)

	_coop_notice_label = Label.new()
	_coop_notice_label.name = "LiveSimulationBadge"
	_coop_notice_label.text = "SIMULAÇÃO PAUSADA"
	_coop_notice_label.add_theme_font_size_override(&"font_size", 11)
	_coop_notice_label.add_theme_color_override(&"font_color", COL_TEXT_MUTED)
	badge_row.add_child(_coop_notice_label)

	_main_view = VBoxContainer.new()
	_main_view.name = "PauseMainView"
	_main_view.add_theme_constant_override(&"separation", 10)
	root_col.add_child(_main_view)

	var resume_btn: Button = create_abyssal_button("Continuar Expedição [ESC]", true)
	resume_btn.name = "ResumeButton"
	resume_btn.pressed.connect(func() -> void: close_pause(true))
	_main_view.add_child(resume_btn)

	var settings_frame: PanelContainer = PanelContainer.new()
	settings_frame.add_theme_stylebox_override(&"panel", create_abyssal_panel_style(COL_IRON_INSET, Color(0.32, 0.34, 0.30, 0.85), 1))
	_main_view.add_child(settings_frame)

	var settings_margin: MarginContainer = MarginContainer.new()
	settings_margin.add_theme_constant_override(&"margin_left", 14)
	settings_margin.add_theme_constant_override(&"margin_right", 14)
	settings_margin.add_theme_constant_override(&"margin_top", 12)
	settings_margin.add_theme_constant_override(&"margin_bottom", 12)
	settings_frame.add_child(settings_margin)

	var settings_vbox: VBoxContainer = VBoxContainer.new()
	settings_vbox.add_theme_constant_override(&"separation", 8)
	settings_margin.add_child(settings_vbox)

	var sec_lbl: Label = Label.new()
	sec_lbl.text = "CALIBRAGEM DE CONTROLES & ÁUDIO"
	sec_lbl.add_theme_font_size_override(&"font_size", 12)
	sec_lbl.add_theme_color_override(&"font_color", COL_TEAL)
	settings_vbox.add_child(sec_lbl)

	_settings_refs = build_settings_widgets(settings_vbox, get_tree())

	var controls_btn: Button = create_abyssal_button("Guia Rápido de Controles", false)
	controls_btn.name = "ControlsButton"
	controls_btn.pressed.connect(_show_controls_view)
	_main_view.add_child(controls_btn)

	var action_row: HBoxContainer = HBoxContainer.new()
	action_row.add_theme_constant_override(&"separation", 10)
	_main_view.add_child(action_row)

	_restart_btn = create_abyssal_button("Reiniciar Expedição", false)
	_restart_btn.name = "RestartButton"
	_restart_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_restart_btn.pressed.connect(_on_restart_pressed)
	action_row.add_child(_restart_btn)

	_disconnect_btn = create_abyssal_button("Desconectar / Menu Principal", false, COL_RUST_RED)
	_disconnect_btn.name = "DisconnectButton"
	_disconnect_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_disconnect_btn.pressed.connect(_on_disconnect_pressed)
	action_row.add_child(_disconnect_btn)

	_controls_view = VBoxContainer.new()
	_controls_view.name = "PauseControlsView"
	_controls_view.visible = false
	_controls_view.add_theme_constant_override(&"separation", 10)
	root_col.add_child(_controls_view)

	var guide_panel: PanelContainer = PanelContainer.new()
	guide_panel.add_theme_stylebox_override(&"panel", create_abyssal_panel_style(COL_IRON_INSET, COL_BRASS, 1))
	_controls_view.add_child(guide_panel)

	var guide_margin: MarginContainer = MarginContainer.new()
	guide_margin.add_theme_constant_override(&"margin_left", 14)
	guide_margin.add_theme_constant_override(&"margin_right", 14)
	guide_margin.add_theme_constant_override(&"margin_top", 12)
	guide_margin.add_theme_constant_override(&"margin_bottom", 12)
	guide_panel.add_child(guide_margin)

	var guide_text: RichTextLabel = RichTextLabel.new()
	guide_text.bbcode_enabled = true
	guide_text.fit_content = true
	guide_text.scroll_active = false
	guide_text.custom_minimum_size = Vector2(0.0, 220.0)
	guide_text.add_theme_font_size_override(&"normal_font_size", 13)
	guide_text.text = get_controls_guide_bbcode()
	guide_margin.add_child(guide_text)

	var controls_back_btn: Button = create_abyssal_button("Voltar ao Menu de Pausa", true)
	controls_back_btn.name = "ControlsBackButton"
	controls_back_btn.pressed.connect(_show_main_view)
	_controls_view.add_child(controls_back_btn)


func _show_main_view() -> void:
	if _main_view != null:
		_main_view.visible = true
	if _controls_view != null:
		_controls_view.visible = false


func _show_controls_view() -> void:
	if _main_view != null:
		_main_view.visible = false
	if _controls_view != null:
		_controls_view.visible = true


func refresh_settings_ui() -> void:
	if not _settings_refs.is_empty():
		sync_settings_widgets(_settings_refs, get_tree())


func _refresh_session_labels() -> void:
	var is_solo: bool = _is_strictly_singleplayer()
	var is_host: bool = _is_host_or_solo()
	if _session_badge != null:
		if is_solo:
			_session_badge.text = "MODO: EXPEDIÇÃO SOLO"
			_session_badge.add_theme_color_override(&"font_color", COL_AMBER)
		elif is_host:
			_session_badge.text = "MODO: CO-OP HOST (ENET ATIVO)"
			_session_badge.add_theme_color_override(&"font_color", COL_EMERALD)
		else:
			_session_badge.text = "MODO: CO-OP CLIENTE (ENET ATIVO)"
			_session_badge.add_theme_color_override(&"font_color", COL_TEAL)

	if _coop_notice_label != null:
		if is_solo:
			_coop_notice_label.text = "SIMULAÇÃO PAUSADA (SOLO)"
			_coop_notice_label.add_theme_color_override(&"font_color", COL_TEXT_MUTED)
		else:
			_coop_notice_label.text = "CO-OP AO VIVO (REDE NÃO PAUSA)"
			_coop_notice_label.add_theme_color_override(&"font_color", COL_EMERALD)

	if _restart_btn != null:
		_restart_btn.disabled = not is_host
		_restart_btn.tooltip_text = "" if is_host else "Apenas o Host pode reiniciar a expedição."

	if _disconnect_btn != null:
		_disconnect_btn.text = "Voltar ao Menu Principal" if is_solo else "Desconectar / Menu Principal"


func _on_restart_pressed() -> void:
	if not _is_host_or_solo():
		return
	var was_solo: bool = _is_strictly_singleplayer()
	close_pause(false)
	if is_inside_tree():
		get_tree().root.set_meta(&"auto_start_mode", "solo" if was_solo else "host")
	restart_requested.emit()
	if match_manager != null and is_instance_valid(match_manager) and get_tree().current_scene != null:
		match_manager.restart_match()
	elif lobby_ui != null and lobby_ui.has_method(&"return_to_main_menu"):
		lobby_ui.call(&"return_to_main_menu", true)


func _on_disconnect_pressed() -> void:
	close_pause(false)
	if is_inside_tree():
		get_tree().root.set_meta(&"is_coop_session", false)
		if get_tree().root.has_meta(&"auto_start_mode"):
			get_tree().root.remove_meta(&"auto_start_mode")
	disconnect_requested.emit()
	if lobby_ui != null and lobby_ui.has_method(&"return_to_main_menu"):
		lobby_ui.call(&"return_to_main_menu", false)
	elif match_manager != null and is_instance_valid(match_manager) and get_tree().current_scene != null:
		match_manager.restart_match()
	elif session_manager != null and is_instance_valid(session_manager):
		session_manager.close_session()


func _bind_tree_audio_hook() -> void:
	if _settings_signal_bound or not is_inside_tree():
		return
	_settings_signal_bound = true
	var tree: SceneTree = get_tree()
	if not tree.node_added.is_connected(_on_tree_node_added):
		tree.node_added.connect(_on_tree_node_added)
	route_scene_sfx_players(tree)


func _on_tree_node_added(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer3D:
		call_deferred(&"_route_single_audio_node", node)


func _route_single_audio_node(node: Node) -> void:
	if is_instance_valid(node):
		route_audio_node_to_sfx(node)


static func ensure_for_tree(
	tree: SceneTree,
	p_session: CoopSessionManager = null,
	p_match: CoopMatchManager = null,
	p_lobby: CanvasLayer = null
) -> PauseMenuUI:
	if tree == null or tree.root == null:
		return null
	var existing_list: Array[Node] = tree.get_nodes_in_group(GROUP_PAUSE_MENUS)
	for raw_node in existing_list:
		var pm: PauseMenuUI = raw_node as PauseMenuUI
		if pm != null and is_instance_valid(pm):
			if p_session != null or p_match != null or p_lobby != null:
				pm.bind_managers(
					p_session if p_session != null else pm.session_manager,
					p_match if p_match != null else pm.match_manager,
					p_lobby if p_lobby != null else pm.lobby_ui
				)
			return pm

	var resolved_session: CoopSessionManager = p_session
	if resolved_session == null:
		for raw_s in tree.get_nodes_in_group(&"session_managers"):
			if raw_s is CoopSessionManager:
				resolved_session = raw_s as CoopSessionManager
				break

	var resolved_match: CoopMatchManager = p_match
	if resolved_match == null:
		for raw_m in tree.get_nodes_in_group(&"match_managers"):
			if raw_m is CoopMatchManager:
				resolved_match = raw_m as CoopMatchManager
				break

	var script_res: GDScript = load("res://game/submarine_coop/scripts/pause_menu_ui.gd") as GDScript
	var instance: PauseMenuUI = script_res.new() as PauseMenuUI
	instance.name = "PauseMenuUI"
	instance.session_manager = resolved_session
	instance.match_manager = resolved_match
	instance.lobby_ui = p_lobby
	var parent_target: Node = p_lobby.get_parent() if (p_lobby != null and p_lobby.get_parent() != null) else (tree.current_scene if tree.current_scene != null else tree.root)
	if parent_target.is_node_ready():
		parent_target.add_child(instance)
	else:
		parent_target.add_child.call_deferred(instance)
	return instance


static func ensure_audio_buses(tree: SceneTree = null) -> void:
	ProximityVoiceScript.ensure_audio_buses()
	var sfx_idx: int = AudioServer.get_bus_index(BUS_SFX)
	if sfx_idx < 0:
		sfx_idx = AudioServer.bus_count
		AudioServer.add_bus(sfx_idx)
		AudioServer.set_bus_name(sfx_idx, BUS_SFX)
		AudioServer.set_bus_send(sfx_idx, BUS_MASTER)
	if tree != null:
		route_scene_sfx_players(tree)


static func route_scene_sfx_players(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var sfx_idx: int = AudioServer.get_bus_index(BUS_SFX)
	if sfx_idx < 0:
		return
	var stack: Array[Node] = [tree.root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back() as Node
		if cur == null or not is_instance_valid(cur):
			continue
		route_audio_node_to_sfx(cur)
		for child in cur.get_children():
			stack.append(child)


static func route_audio_node_to_sfx(node: Node) -> void:
	if AudioServer.get_bus_index(BUS_SFX) < 0:
		return
	var cur: Node = node.get_parent()
	while cur != null:
		if cur is ProximityVoiceChat3D:
			return
		cur = cur.get_parent()
	if node is AudioStreamPlayer3D:
		var p3d: AudioStreamPlayer3D = node as AudioStreamPlayer3D
		if p3d.bus == BUS_MASTER:
			p3d.bus = BUS_SFX
	elif node is AudioStreamPlayer:
		var p2d: AudioStreamPlayer = node as AudioStreamPlayer
		if p2d.bus == BUS_MASTER:
			p2d.bus = BUS_SFX


static func load_and_apply_settings(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	ensure_audio_buses(tree)
	var root: Window = tree.root
	if not root.has_meta(&"settings_loaded"):
		var cfg: ConfigFile = ConfigFile.new()
		var err: Error = cfg.load(SETTINGS_FILE)
		var sens: float = DEFAULT_SENSITIVITY
		var v_master: float = 0.90
		var v_sfx: float = 0.90
		var v_voice: float = 1.00
		var full: bool = false
		if err == OK:
			sens = clampf(float(cfg.get_value(SETTINGS_SECTION, "mouse_sensitivity", DEFAULT_SENSITIVITY)), MIN_SENSITIVITY, MAX_SENSITIVITY)
			v_master = clampf(float(cfg.get_value(SETTINGS_SECTION, "vol_master", 0.90)), 0.0, 1.0)
			v_sfx = clampf(float(cfg.get_value(SETTINGS_SECTION, "vol_sfx", 0.90)), 0.0, 1.0)
			v_voice = clampf(float(cfg.get_value(SETTINGS_SECTION, "vol_voice", 1.00)), 0.0, 1.0)
			full = bool(cfg.get_value(SETTINGS_SECTION, "fullscreen", false))
		root.set_meta(&"mouse_sensitivity", sens)
		root.set_meta(&"vol_master", v_master)
		root.set_meta(&"vol_sfx", v_sfx)
		root.set_meta(&"vol_voice", v_voice)
		root.set_meta(&"fullscreen_enabled", full)
		root.set_meta(&"settings_loaded", true)

	set_mouse_sensitivity(tree, float(root.get_meta(&"mouse_sensitivity", DEFAULT_SENSITIVITY)), false)
	set_bus_volume_linear(tree, BUS_MASTER, float(root.get_meta(&"vol_master", 0.90)), &"vol_master", false)
	set_bus_volume_linear(tree, BUS_SFX, float(root.get_meta(&"vol_sfx", 0.90)), &"vol_sfx", false)
	set_bus_volume_linear(tree, BUS_VOICE, float(root.get_meta(&"vol_voice", 1.00)), &"vol_voice", false)
	if DisplayServer.get_name() != "headless":
		set_fullscreen(tree, bool(root.get_meta(&"fullscreen_enabled", false)), false)


static func save_settings(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var root: Window = tree.root
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(SETTINGS_SECTION, "mouse_sensitivity", float(root.get_meta(&"mouse_sensitivity", DEFAULT_SENSITIVITY)))
	cfg.set_value(SETTINGS_SECTION, "vol_master", float(root.get_meta(&"vol_master", 0.90)))
	cfg.set_value(SETTINGS_SECTION, "vol_sfx", float(root.get_meta(&"vol_sfx", 0.90)))
	cfg.set_value(SETTINGS_SECTION, "vol_voice", float(root.get_meta(&"vol_voice", 1.00)))
	cfg.set_value(SETTINGS_SECTION, "fullscreen", bool(root.get_meta(&"fullscreen_enabled", false)))
	cfg.save(SETTINGS_FILE)


static func get_mouse_sensitivity(tree: SceneTree, fallback: float = DEFAULT_SENSITIVITY) -> float:
	if tree != null and tree.root != null:
		if not tree.root.has_meta(&"settings_loaded"):
			load_and_apply_settings(tree)
		return clampf(float(tree.root.get_meta(&"mouse_sensitivity", fallback)), MIN_SENSITIVITY, MAX_SENSITIVITY)
	return fallback


static func set_mouse_sensitivity(tree: SceneTree, sensitivity: float, persist: bool = true) -> void:
	var clamped: float = clampf(sensitivity, MIN_SENSITIVITY, MAX_SENSITIVITY)
	if tree == null or tree.root == null:
		return
	tree.root.set_meta(&"mouse_sensitivity", clamped)
	for raw_ctrl in tree.get_nodes_in_group(GROUP_FP_CONTROLLERS):
		var ctrl: Node = raw_ctrl as Node
		if is_instance_valid(ctrl):
			if ctrl.has_method(&"set_mouse_sensitivity"):
				ctrl.call(&"set_mouse_sensitivity", clamped)
			elif "mouse_sensitivity" in ctrl:
				ctrl.set(&"mouse_sensitivity", clamped)
	if persist:
		save_settings(tree)


static func get_bus_volume_linear(tree: SceneTree, meta_key: StringName, fallback: float = 0.90) -> float:
	if tree != null and tree.root != null and tree.root.has_meta(meta_key):
		return clampf(float(tree.root.get_meta(meta_key, fallback)), 0.0, 1.0)
	return fallback


static func set_bus_volume_linear(
	tree: SceneTree,
	bus_name: StringName,
	linear_val: float,
	meta_key: StringName,
	persist: bool = true
) -> void:
	var clamped: float = clampf(linear_val, 0.0, 1.0)
	ensure_audio_buses(tree)
	if tree != null and tree.root != null:
		tree.root.set_meta(meta_key, clamped)
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_mute(idx, clamped <= 0.001)
		var db_val: float = -60.0 if clamped <= 0.001 else linear_to_db(clamped)
		AudioServer.set_bus_volume_db(idx, db_val)
	if persist and tree != null:
		save_settings(tree)


static func is_fullscreen(tree: SceneTree) -> bool:
	if tree != null and tree.root != null and tree.root.has_meta(&"fullscreen_enabled"):
		return bool(tree.root.get_meta(&"fullscreen_enabled", false))
	if DisplayServer.get_name() != "headless":
		var mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
		return mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	return false


static func set_fullscreen(tree: SceneTree, enabled: bool, persist: bool = true) -> void:
	if tree != null and tree.root != null:
		tree.root.set_meta(&"fullscreen_enabled", enabled)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(
			DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED
		)
	if persist and tree != null:
		save_settings(tree)


static func reset_defaults(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	set_mouse_sensitivity(tree, DEFAULT_SENSITIVITY, false)
	set_bus_volume_linear(tree, BUS_MASTER, 0.90, &"vol_master", false)
	set_bus_volume_linear(tree, BUS_SFX, 0.90, &"vol_sfx", false)
	set_bus_volume_linear(tree, BUS_VOICE, 1.00, &"vol_voice", false)
	set_fullscreen(tree, false, false)
	save_settings(tree)


static func build_settings_widgets(parent: Control, tree: SceneTree) -> Dictionary:
	var refs: Dictionary = {"syncing": false}

	var sens_row: Dictionary = _create_slider_row(
		parent,
		"Sensibilidade Mouse",
		"SensitivitySlider",
		MIN_SENSITIVITY,
		MAX_SENSITIVITY,
		0.0001
	)
	var sens_slider: HSlider = sens_row["slider"] as HSlider
	var sens_val: Label = sens_row["val"] as Label
	refs["sens_slider"] = sens_slider
	refs["sens_val"] = sens_val
	sens_slider.value_changed.connect(func(v: float) -> void:
		if bool(refs.get("syncing", false)):
			return
		set_mouse_sensitivity(tree, v, true)
		sens_val.text = "%.2fx" % (v / DEFAULT_SENSITIVITY)
	)

	var master_row: Dictionary = _create_slider_row(parent, "Volume Geral", "MasterVolumeSlider", 0.0, 1.0, 0.02)
	var master_slider: HSlider = master_row["slider"] as HSlider
	var master_val: Label = master_row["val"] as Label
	refs["master_slider"] = master_slider
	refs["master_val"] = master_val
	master_slider.value_changed.connect(func(v: float) -> void:
		if bool(refs.get("syncing", false)):
			return
		set_bus_volume_linear(tree, BUS_MASTER, v, &"vol_master", true)
		master_val.text = "%d%%" % roundi(v * 100.0)
	)

	var sfx_row: Dictionary = _create_slider_row(parent, "Volume SFX", "SfxVolumeSlider", 0.0, 1.0, 0.02)
	var sfx_slider: HSlider = sfx_row["slider"] as HSlider
	var sfx_val: Label = sfx_row["val"] as Label
	refs["sfx_slider"] = sfx_slider
	refs["sfx_val"] = sfx_val
	sfx_slider.value_changed.connect(func(v: float) -> void:
		if bool(refs.get("syncing", false)):
			return
		set_bus_volume_linear(tree, BUS_SFX, v, &"vol_sfx", true)
		sfx_val.text = "%d%%" % roundi(v * 100.0)
	)

	var voice_row: Dictionary = _create_slider_row(parent, "Volume Voz 3D", "VoiceVolumeSlider", 0.0, 1.0, 0.02)
	var voice_slider: HSlider = voice_row["slider"] as HSlider
	var voice_val: Label = voice_row["val"] as Label
	refs["voice_slider"] = voice_slider
	refs["voice_val"] = voice_val
	voice_slider.value_changed.connect(func(v: float) -> void:
		if bool(refs.get("syncing", false)):
			return
		set_bus_volume_linear(tree, BUS_VOICE, v, &"vol_voice", true)
		voice_val.text = "%d%%" % roundi(v * 100.0)
	)

	var bottom_row: HBoxContainer = HBoxContainer.new()
	bottom_row.add_theme_constant_override(&"separation", 10)
	parent.add_child(bottom_row)

	var fs_chk: CheckButton = CheckButton.new()
	fs_chk.name = "FullscreenToggle"
	fs_chk.text = "Tela Cheia (Fullscreen)"
	fs_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fs_chk.add_theme_font_size_override(&"font_size", 13)
	fs_chk.add_theme_color_override(&"font_color", COL_TEXT_MAIN)
	fs_chk.toggled.connect(func(pressed: bool) -> void:
		if bool(refs.get("syncing", false)):
			return
		set_fullscreen(tree, pressed, true)
	)
	bottom_row.add_child(fs_chk)
	refs["fullscreen_chk"] = fs_chk

	var reset_btn: Button = create_abyssal_button("Padrões", false)
	reset_btn.name = "ResetSettingsButton"
	reset_btn.custom_minimum_size = Vector2(96.0, 30.0)
	reset_btn.pressed.connect(func() -> void:
		reset_defaults(tree)
		sync_settings_widgets(refs, tree)
	)
	bottom_row.add_child(reset_btn)

	sync_settings_widgets(refs, tree)
	return refs


static func sync_settings_widgets(refs: Dictionary, tree: SceneTree) -> void:
	if refs.is_empty():
		return
	refs["syncing"] = true
	var sens: float = get_mouse_sensitivity(tree, DEFAULT_SENSITIVITY)
	var v_master: float = get_bus_volume_linear(tree, &"vol_master", 0.90)
	var v_sfx: float = get_bus_volume_linear(tree, &"vol_sfx", 0.90)
	var v_voice: float = get_bus_volume_linear(tree, &"vol_voice", 1.00)
	var full: bool = is_fullscreen(tree)

	var sens_slider: HSlider = refs.get("sens_slider", null) as HSlider
	var sens_val: Label = refs.get("sens_val", null) as Label
	if sens_slider != null:
		sens_slider.value = sens
	if sens_val != null:
		sens_val.text = "%.2fx" % (sens / DEFAULT_SENSITIVITY)

	var master_slider: HSlider = refs.get("master_slider", null) as HSlider
	var master_val: Label = refs.get("master_val", null) as Label
	if master_slider != null:
		master_slider.value = v_master
	if master_val != null:
		master_val.text = "%d%%" % roundi(v_master * 100.0)

	var sfx_slider: HSlider = refs.get("sfx_slider", null) as HSlider
	var sfx_val: Label = refs.get("sfx_val", null) as Label
	if sfx_slider != null:
		sfx_slider.value = v_sfx
	if sfx_val != null:
		sfx_val.text = "%d%%" % roundi(v_sfx * 100.0)

	var voice_slider: HSlider = refs.get("voice_slider", null) as HSlider
	var voice_val: Label = refs.get("voice_val", null) as Label
	if voice_slider != null:
		voice_slider.value = v_voice
	if voice_val != null:
		voice_val.text = "%d%%" % roundi(v_voice * 100.0)

	var fs_chk: CheckButton = refs.get("fullscreen_chk", null) as CheckButton
	if fs_chk != null:
		fs_chk.button_pressed = full
	refs["syncing"] = false


static func _create_slider_row(
	parent: Control,
	title: String,
	slider_name: String,
	min_v: float,
	max_v: float,
	step_v: float
) -> Dictionary:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	parent.add_child(row)

	var lbl: Label = Label.new()
	lbl.text = title
	lbl.custom_minimum_size = Vector2(158.0, 0.0)
	lbl.add_theme_font_size_override(&"font_size", 13)
	lbl.add_theme_color_override(&"font_color", COL_TEXT_MAIN)
	row.add_child(lbl)

	var slider: HSlider = HSlider.new()
	slider.name = slider_name
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)

	var val_lbl: Label = Label.new()
	val_lbl.custom_minimum_size = Vector2(54.0, 0.0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.add_theme_font_size_override(&"font_size", 12)
	val_lbl.add_theme_color_override(&"font_color", COL_AMBER)
	row.add_child(val_lbl)

	return {"slider": slider, "val": val_lbl}


static func create_abyssal_panel_style(bg_col: Color, border_col: Color, border_w: int = 2) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(6)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	sb.shadow_size = 8
	return sb


static func create_abyssal_button(text_str: String, primary: bool = false, accent_col: Color = COL_AMBER) -> Button:
	var btn: Button = Button.new()
	btn.text = text_str
	btn.custom_minimum_size = Vector2(0.0, 38.0)
	btn.add_theme_font_size_override(&"font_size", 14)

	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = Color(0.16, 0.12, 0.07, 0.96) if primary else Color(0.10, 0.11, 0.11, 0.94)
	normal.border_color = accent_col if primary else COL_BRASS
	normal.set_border_width_all(2 if primary else 1)
	normal.set_corner_radius_all(5)
	normal.content_margin_left = 12
	normal.content_margin_right = 12
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6

	var hover: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.24, 0.17, 0.09, 0.98) if primary else Color(0.15, 0.16, 0.15, 0.98)
	hover.border_color = accent_col

	var pressed: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.08, 0.09, 0.09, 0.98)
	pressed.border_color = COL_BRASS_HOT

	var disabled: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.06, 0.065, 0.065, 0.72)
	disabled.border_color = Color(0.24, 0.24, 0.22, 0.45)

	btn.add_theme_stylebox_override(&"normal", normal)
	btn.add_theme_stylebox_override(&"hover", hover)
	btn.add_theme_stylebox_override(&"focus", hover)
	btn.add_theme_stylebox_override(&"pressed", pressed)
	btn.add_theme_stylebox_override(&"disabled", disabled)
	btn.add_theme_color_override(&"font_color", COL_TEXT_MAIN)
	btn.add_theme_color_override(&"font_hover_color", Color(1.0, 0.96, 0.86, 1.0))
	btn.add_theme_color_override(&"font_disabled_color", Color(0.45, 0.46, 0.44, 0.7))
	return btn


static func create_riveted_header_bar(title_str: String, subtitle_str: String) -> PanelContainer:
	var bar: PanelContainer = PanelContainer.new()
	bar.add_theme_stylebox_override(&"panel", create_abyssal_panel_style(Color(0.04, 0.05, 0.055, 0.98), COL_BRASS, 1))

	var m: MarginContainer = MarginContainer.new()
	m.add_theme_constant_override(&"margin_left", 12)
	m.add_theme_constant_override(&"margin_right", 12)
	m.add_theme_constant_override(&"margin_top", 8)
	m.add_theme_constant_override(&"margin_bottom", 8)
	bar.add_child(m)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override(&"separation", 10)
	m.add_child(hbox)

	var lamp_l: ColorRect = ColorRect.new()
	lamp_l.custom_minimum_size = Vector2(10.0, 10.0)
	lamp_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lamp_l.color = COL_AMBER
	hbox.add_child(lamp_l)

	var text_col: VBoxContainer = VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override(&"separation", 1)
	hbox.add_child(text_col)

	var title_lbl: Label = Label.new()
	title_lbl.text = title_str
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override(&"font_size", 16)
	title_lbl.add_theme_color_override(&"font_color", COL_AMBER)
	text_col.add_child(title_lbl)

	var sub_lbl: Label = Label.new()
	sub_lbl.text = subtitle_str
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.add_theme_font_size_override(&"font_size", 10)
	sub_lbl.add_theme_color_override(&"font_color", COL_TEXT_MUTED)
	text_col.add_child(sub_lbl)

	var lamp_r: ColorRect = ColorRect.new()
	lamp_r.custom_minimum_size = Vector2(10.0, 10.0)
	lamp_r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lamp_r.color = COL_AMBER
	hbox.add_child(lamp_r)

	return bar


static func get_controls_guide_bbcode() -> String:
	return (
		"[color=#f5a338][b]NAVEGAÇÃO & COMBATE[/b][/color]\n"
		+ "[color=#d8d4c8]• [b]W A S D[/b] — Mover / Pilotar (Avante, Ré e Leme no console)\n"
		+ "• [b]Espaço / C[/b] — Pular / Subir & Descer na água ou escadas\n"
		+ "• [b]E[/b] — Interagir (Alavancas, Válvulas, Leme, Quadro, Reanimar Co-op)\n"
		+ "• [b]F[/b] — Pegar / Soltar item | [b]G / Botão Dir.[/b] — Arremessar\n"
		+ "• [b]Botão Esq.[/b] — Usar item, instalar módulo ou disparar Canhão (no Leme)\n"
		+ "• [b]1 / 2 / 3[/b] — Hotbar | [b]R[/b] — Girar Kit/Propulsor ou Filtro do Sonar\n"
		+ "• [b]L[/b] — Lanterna | [b]V / M[/b] — Voz 3D (PTT / Mic Aberto) | [b]F8[/b] — Áudio Voz\n"
		+ "• [b]ESC[/b] — Menu de Pausa & Ajustes[/color]\n\n"
		+ "[color=#4cc7b8][b]REGRA DE SOBREVIVÊNCIA[/b][/color]\n"
		+ "[color=#aeb5aa]• Monitore o [b]O2 EVA[/b] ao nadar fora do casco e evite superaquecer a Fornalha.\n"
		+ "• No Co-op, colegas caídos podem ser reanimados com [b][E][/b] (ou resgatados pela cápsula).[/color]"
	)
