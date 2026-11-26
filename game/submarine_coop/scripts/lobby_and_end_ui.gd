class_name LobbyAndEndUI
extends CanvasLayer
## Menu Principal Abissal-Industrial (Solo / Co-op Host / Conectar IP+Porta / Configurações /
## Manual da Tripulação / Sair) e telas estilizadas de Vitória / Derrota.

const PauseMenuScript := preload("res://game/submarine_coop/scripts/pause_menu_ui.gd")
const DiegeticOnboardingScript := preload("res://game/submarine_coop/scripts/diegetic_onboarding_board_3d.gd")

const COL_BACKDROP := Color(0.012, 0.022, 0.028, 0.88)
const COL_IRON_PANEL := Color(0.064, 0.074, 0.078, 0.96)
const COL_IRON_INNER := Color(0.044, 0.052, 0.056, 0.96)
const COL_BRASS := Color(0.58, 0.37, 0.16, 0.95)
const COL_AMBER := Color(0.96, 0.64, 0.22, 1.0)
const COL_TEAL := Color(0.30, 0.78, 0.72, 1.0)
const COL_EMERALD := Color(0.36, 0.84, 0.52, 1.0)
const COL_RUST_RED := Color(0.84, 0.30, 0.22, 1.0)
const COL_TEXT_MAIN := Color(0.92, 0.90, 0.84, 1.0)
const COL_TEXT_MUTED := Color(0.62, 0.66, 0.60, 1.0)

@export var session_manager: CoopSessionManager
@export var match_manager: CoopMatchManager

var _overlay: Control
var _root_panel: PanelContainer
var _title_label: Label
var _telemetry_label: Label
var _status_label: Label
var _ip_input: LineEdit
var _port_input: LineEdit
var _buttons_box: VBoxContainer
var _lobby_box: VBoxContainer
var _settings_box: VBoxContainer
var _manual_box: VBoxContainer
var _end_box: VBoxContainer
var _end_badge_label: Label
var _end_reason_label: Label
var _restart_btn: Button
var _settings_refs: Dictionary = {}
var _pause_menu: PauseMenuScript = null
var _was_multiplayer: bool = false
var _was_host: bool = true


class _SonarTelemetryBackdrop:
	extends Control
	## Desenha varredura procedural de sonar, grade batimétrica e rebites industriais no fundo do menu.

	var _angle: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_angle = wrapf(_angle + delta * 0.75, 0.0, TAU)
		queue_redraw()

	func _draw() -> void:
		var sz: Vector2 = size
		if sz.x <= 10.0 or sz.y <= 10.0:
			return

		# Grade batimétrica sutil
		var grid_col: Color = Color(0.16, 0.30, 0.32, 0.14)
		var step: float = 64.0
		var gx: float = step
		while gx < sz.x:
			draw_line(Vector2(gx, 0.0), Vector2(gx, sz.y), grid_col, 1.0)
			gx += step
		var gy: float = step
		while gy < sz.y:
			draw_line(Vector2(0.0, gy), Vector2(sz.x, gy), grid_col, 1.0)
			gy += step

		# Escala de profundidade lateral esquerda
		var scale_col: Color = Color(0.76, 0.50, 0.20, 0.28)
		draw_line(Vector2(28.0, 48.0), Vector2(28.0, sz.y - 48.0), scale_col, 2.0)
		for idx in range(11):
			var tick_y: float = lerpf(64.0, sz.y - 64.0, float(idx) / 10.0)
			var tick_w: float = 16.0 if (idx % 2 == 0) else 8.0
			draw_line(Vector2(28.0, tick_y), Vector2(28.0 + tick_w, tick_y), scale_col, 1.5)

		# Anel de sonar procedural no canto direito inferior
		var sonar_center: Vector2 = Vector2(sz.x - 160.0, sz.y - 150.0)
		var sonar_r: float = 110.0
		if sz.x > 640.0 and sz.y > 420.0:
			draw_circle(sonar_center, sonar_r, Color(0.02, 0.06, 0.07, 0.42))
			draw_arc(sonar_center, sonar_r, 0.0, TAU, 48, Color(0.24, 0.72, 0.66, 0.28), 1.5)
			draw_arc(sonar_center, sonar_r * 0.66, 0.0, TAU, 36, Color(0.24, 0.72, 0.66, 0.18), 1.0)
			draw_arc(sonar_center, sonar_r * 0.33, 0.0, TAU, 24, Color(0.24, 0.72, 0.66, 0.18), 1.0)
			draw_line(sonar_center + Vector2(-sonar_r, 0.0), sonar_center + Vector2(sonar_r, 0.0), Color(0.24, 0.72, 0.66, 0.16), 1.0)
			draw_line(sonar_center + Vector2(0.0, -sonar_r), sonar_center + Vector2(0.0, sonar_r), Color(0.24, 0.72, 0.66, 0.16), 1.0)
			var sweep_dir: Vector2 = Vector2(cos(_angle), sin(_angle))
			draw_line(sonar_center, sonar_center + sweep_dir * sonar_r, Color(0.96, 0.64, 0.22, 0.55), 2.0)
			var trail_dir: Vector2 = Vector2(cos(_angle - 0.35), sin(_angle - 0.35))
			draw_line(sonar_center, sonar_center + trail_dir * (sonar_r * 0.92), Color(0.30, 0.78, 0.72, 0.20), 1.5)
			draw_circle(sonar_center + Vector2(-42.0, -28.0), 4.0, Color(0.96, 0.64, 0.22, 0.55))
			draw_circle(sonar_center + Vector2(36.0, 44.0), 3.5, Color(0.30, 0.78, 0.72, 0.50))


func _ready() -> void:
	add_to_group(&"ui_blocking_input")
	layer = 20

	PauseMenuScript.ensure_audio_buses(get_tree())
	PauseMenuScript.load_and_apply_settings(get_tree())

	_build_ui()
	_set_overlay_visible(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if session_manager != null:
		session_manager.session_started.connect(_on_session_started)
		session_manager.connection_failed.connect(_on_connection_failed)
	if match_manager != null:
		match_manager.match_state_changed.connect(_on_match_state_changed)

	call_deferred(&"_post_ready_setup")


func _post_ready_setup() -> void:
	if not is_inside_tree():
		return
	_pause_menu = PauseMenuScript.ensure_for_tree(get_tree(), session_manager, match_manager, self)
	DiegeticOnboardingScript.ensure_cabin_board_mounted(get_tree())
	_check_auto_start_mode()


func _check_auto_start_mode() -> void:
	if not is_inside_tree() or session_manager == null:
		return
	var root: Window = get_tree().root
	if not root.has_meta(&"auto_start_mode"):
		return
	var mode: String = str(root.get_meta(&"auto_start_mode", ""))
	root.remove_meta(&"auto_start_mode")
	if mode == "solo":
		_on_solo_pressed()
	elif mode == "host":
		_on_host_pressed()


func _set_overlay_visible(is_vis: bool) -> void:
	visible = is_vis
	if _overlay != null:
		_overlay.visible = is_vis
		if is_vis and not _overlay.is_in_group(&"ui_blocking_input"):
			_overlay.add_to_group(&"ui_blocking_input")
		elif not is_vis and _overlay.is_in_group(&"ui_blocking_input"):
			_overlay.remove_from_group(&"ui_blocking_input")


func _build_ui() -> void:
	_overlay = ColorRect.new()
	_overlay.name = "DimBackground"
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	(_overlay as ColorRect).color = COL_BACKDROP
	_overlay.add_to_group(&"ui_blocking_input")
	add_child(_overlay)

	var backdrop_fx: _SonarTelemetryBackdrop = _SonarTelemetryBackdrop.new()
	backdrop_fx.name = "SonarTelemetryBackdrop"
	backdrop_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(backdrop_fx)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)

	_root_panel = PanelContainer.new()
	_root_panel.name = "AbyssalMenuPanel"
	_root_panel.custom_minimum_size = Vector2(620.0, 0.0)
	_root_panel.add_theme_stylebox_override(&"panel", PauseMenuScript.create_abyssal_panel_style(COL_IRON_PANEL, COL_BRASS, 2))
	center.add_child(_root_panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", 24)
	margin.add_theme_constant_override(&"margin_right", 24)
	margin.add_theme_constant_override(&"margin_top", 20)
	margin.add_theme_constant_override(&"margin_bottom", 22)
	_root_panel.add_child(margin)

	_buttons_box = VBoxContainer.new()
	_buttons_box.add_theme_constant_override(&"separation", 12)
	margin.add_child(_buttons_box)

	var header_bar: PanelContainer = PauseMenuScript.create_riveted_header_bar(
		"PROJECT DELTA — EXPEDIÇÃO ABISSAL",
		"PROTOCOLO DE PROPULSÃO A VAPOR // CASCO MODULAR CO-OP"
	)
	_buttons_box.add_child(header_bar)

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.text = "TERMINAL DE EMBARQUE DA DOCA"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override(&"font_size", 15)
	_title_label.add_theme_color_override(&"font_color", COL_TEXT_MAIN)
	_buttons_box.add_child(_title_label)

	_telemetry_label = Label.new()
	_telemetry_label.name = "TelemetryStrip"
	_telemetry_label.text = "PROF. SETOR: -120m -> -1000m+  |  REDE ENET: PORTA 7777  |  SONAR: PRONTO"
	_telemetry_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_telemetry_label.add_theme_font_size_override(&"font_size", 11)
	_telemetry_label.add_theme_color_override(&"font_color", COL_TEAL)
	_buttons_box.add_child(_telemetry_label)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.text = "Selecione Expedição Solo ou conecte sua tripulação em Co-op ENet."
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override(&"font_size", 13)
	_status_label.add_theme_color_override(&"font_color", COL_TEXT_MUTED)
	_buttons_box.add_child(_status_label)

	_build_lobby_view()
	_build_settings_view()
	_build_manual_view()
	_build_end_view()


func _build_lobby_view() -> void:
	_lobby_box = VBoxContainer.new()
	_lobby_box.name = "LobbyView"
	_lobby_box.add_theme_constant_override(&"separation", 10)
	_buttons_box.add_child(_lobby_box)

	var solo_btn: Button = PauseMenuScript.create_abyssal_button("Expedição Solo (Singleplayer)", true)
	solo_btn.name = "SoloButton"
	solo_btn.pressed.connect(_on_solo_pressed)
	_lobby_box.add_child(solo_btn)

	var host_btn: Button = PauseMenuScript.create_abyssal_button("Hospedar Co-op (Servidor ENet)", false, COL_EMERALD)
	host_btn.name = "HostButton"
	host_btn.pressed.connect(_on_host_pressed)
	_lobby_box.add_child(host_btn)

	var join_frame: PanelContainer = PanelContainer.new()
	join_frame.add_theme_stylebox_override(&"panel", PauseMenuScript.create_abyssal_panel_style(COL_IRON_INNER, Color(0.34, 0.36, 0.32, 0.85), 1))
	_lobby_box.add_child(join_frame)

	var join_margin: MarginContainer = MarginContainer.new()
	join_margin.add_theme_constant_override(&"margin_left", 10)
	join_margin.add_theme_constant_override(&"margin_right", 10)
	join_margin.add_theme_constant_override(&"margin_top", 8)
	join_margin.add_theme_constant_override(&"margin_bottom", 8)
	join_frame.add_child(join_margin)

	var join_row: HBoxContainer = HBoxContainer.new()
	join_row.add_theme_constant_override(&"separation", 8)
	join_margin.add_child(join_row)

	_ip_input = LineEdit.new()
	_ip_input.name = "IpInput"
	_ip_input.text = "127.0.0.1"
	_ip_input.placeholder_text = "IP do Host"
	_ip_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(_ip_input)

	_port_input = LineEdit.new()
	_port_input.name = "PortInput"
	_port_input.text = "7777"
	_port_input.placeholder_text = "Porta"
	_port_input.custom_minimum_size = Vector2(78.0, 0.0)
	join_row.add_child(_port_input)

	var join_btn: Button = PauseMenuScript.create_abyssal_button("Conectar Co-op", false, COL_TEAL)
	join_btn.name = "JoinButton"
	join_btn.custom_minimum_size = Vector2(150.0, 36.0)
	join_btn.pressed.connect(_on_join_pressed)
	join_row.add_child(join_btn)

	var secondary_row: HBoxContainer = HBoxContainer.new()
	secondary_row.add_theme_constant_override(&"separation", 10)
	_lobby_box.add_child(secondary_row)

	var settings_btn: Button = PauseMenuScript.create_abyssal_button("Configurações", false)
	settings_btn.name = "SettingsButton"
	settings_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_btn.pressed.connect(_show_settings_view)
	secondary_row.add_child(settings_btn)

	var manual_btn: Button = PauseMenuScript.create_abyssal_button("Manual da Tripulação", false)
	manual_btn.name = "ManualButton"
	manual_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	manual_btn.pressed.connect(_show_manual_view)
	secondary_row.add_child(manual_btn)

	var quit_btn: Button = PauseMenuScript.create_abyssal_button("Sair do Jogo", false, COL_RUST_RED)
	quit_btn.name = "QuitButton"
	quit_btn.pressed.connect(_on_quit_pressed)
	_lobby_box.add_child(quit_btn)


func _build_settings_view() -> void:
	_settings_box = VBoxContainer.new()
	_settings_box.name = "SettingsView"
	_settings_box.visible = false
	_settings_box.add_theme_constant_override(&"separation", 10)
	_buttons_box.add_child(_settings_box)

	var box_panel: PanelContainer = PanelContainer.new()
	box_panel.add_theme_stylebox_override(&"panel", PauseMenuScript.create_abyssal_panel_style(COL_IRON_INNER, COL_BRASS, 1))
	_settings_box.add_child(box_panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", 14)
	margin.add_theme_constant_override(&"margin_right", 14)
	margin.add_theme_constant_override(&"margin_top", 12)
	margin.add_theme_constant_override(&"margin_bottom", 12)
	box_panel.add_child(margin)

	var inner: VBoxContainer = VBoxContainer.new()
	inner.add_theme_constant_override(&"separation", 8)
	margin.add_child(inner)

	var hdr: Label = Label.new()
	hdr.text = "AJUSTES DE ÁUDIO, SENSIBILIDADE & TELA"
	hdr.add_theme_font_size_override(&"font_size", 13)
	hdr.add_theme_color_override(&"font_color", COL_AMBER)
	inner.add_child(hdr)

	_settings_refs = PauseMenuScript.build_settings_widgets(inner, get_tree())

	var back_btn: Button = PauseMenuScript.create_abyssal_button("Voltar ao Menu Principal", true)
	back_btn.name = "SettingsBackButton"
	back_btn.pressed.connect(_show_lobby_view)
	_settings_box.add_child(back_btn)


func _build_manual_view() -> void:
	_manual_box = VBoxContainer.new()
	_manual_box.name = "ManualView"
	_manual_box.visible = false
	_manual_box.add_theme_constant_override(&"separation", 10)
	_buttons_box.add_child(_manual_box)

	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", PauseMenuScript.create_abyssal_panel_style(COL_IRON_INNER, COL_BRASS, 1))
	_manual_box.add_child(panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", 14)
	margin.add_theme_constant_override(&"margin_right", 14)
	margin.add_theme_constant_override(&"margin_top", 12)
	margin.add_theme_constant_override(&"margin_bottom", 12)
	panel.add_child(margin)

	var manual_rtl: RichTextLabel = RichTextLabel.new()
	manual_rtl.name = "CrewManualText"
	manual_rtl.bbcode_enabled = true
	manual_rtl.fit_content = true
	manual_rtl.scroll_active = false
	manual_rtl.custom_minimum_size = Vector2(0.0, 270.0)
	manual_rtl.add_theme_font_size_override(&"normal_font_size", 12)
	manual_rtl.text = (
		"[color=#f5a338][b]PAPÉIS DA TRIPULAÇÃO[/b][/color]\n"
		+ "[color=#d8d4c8]• [b]Piloto (Proa)[/b] — Assume o Leme e dispara o Canhão de Torpedos.\n"
		+ "• [b]Engenheiro (Popa)[/b] — Alimenta a Fornalha com carvão e abre a Válvula de Resfriamento.\n"
		+ "• [b]Mergulhador EVA[/b] — Sai pela Escotilha, coleta cristais/troféus e vigia o O2!\n"
		+ "• [b]Mecânico de Casco[/b] — Sela vazamentos, bombeia água e instala Propulsores/Janelas/Estações.[/color]\n\n"
		+ PauseMenuScript.get_controls_guide_bbcode()
	)
	margin.add_child(manual_rtl)

	var back_btn: Button = PauseMenuScript.create_abyssal_button("Voltar ao Menu Principal", true)
	back_btn.name = "ManualBackButton"
	back_btn.pressed.connect(_show_lobby_view)
	_manual_box.add_child(back_btn)


func _build_end_view() -> void:
	_end_box = VBoxContainer.new()
	_end_box.name = "EndScreenView"
	_end_box.visible = false
	_end_box.add_theme_constant_override(&"separation", 12)
	_buttons_box.add_child(_end_box)

	var end_card: PanelContainer = PanelContainer.new()
	end_card.add_theme_stylebox_override(&"panel", PauseMenuScript.create_abyssal_panel_style(COL_IRON_INNER, COL_BRASS, 1))
	_end_box.add_child(end_card)

	var end_margin: MarginContainer = MarginContainer.new()
	end_margin.add_theme_constant_override(&"margin_left", 16)
	end_margin.add_theme_constant_override(&"margin_right", 16)
	end_margin.add_theme_constant_override(&"margin_top", 14)
	end_margin.add_theme_constant_override(&"margin_bottom", 14)
	end_card.add_child(end_margin)

	var end_col: VBoxContainer = VBoxContainer.new()
	end_col.add_theme_constant_override(&"separation", 8)
	end_margin.add_child(end_col)

	_end_badge_label = Label.new()
	_end_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_badge_label.add_theme_font_size_override(&"font_size", 14)
	_end_badge_label.add_theme_color_override(&"font_color", COL_AMBER)
	end_col.add_child(_end_badge_label)

	_end_reason_label = Label.new()
	_end_reason_label.name = "EndReasonLabel"
	_end_reason_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_reason_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_end_reason_label.add_theme_font_size_override(&"font_size", 13)
	_end_reason_label.add_theme_color_override(&"font_color", COL_TEXT_MAIN)
	end_col.add_child(_end_reason_label)

	_restart_btn = PauseMenuScript.create_abyssal_button("Reiniciar Missão", true)
	_restart_btn.name = "RestartButton"
	_restart_btn.pressed.connect(_on_restart_pressed)
	_end_box.add_child(_restart_btn)

	var main_menu_btn: Button = PauseMenuScript.create_abyssal_button("Voltar ao Menu Principal", false)
	main_menu_btn.name = "MainMenuButton"
	main_menu_btn.pressed.connect(_on_return_main_menu_pressed)
	_end_box.add_child(main_menu_btn)


func _show_lobby_view() -> void:
	_lobby_box.visible = true
	_settings_box.visible = false
	_manual_box.visible = false
	_end_box.visible = false
	_title_label.text = "TERMINAL DE EMBARQUE DA DOCA"
	_status_label.text = "Selecione Expedição Solo ou conecte sua tripulação em Co-op ENet."
	_status_label.add_theme_color_override(&"font_color", COL_TEXT_MUTED)


func _show_settings_view() -> void:
	PauseMenuScript.sync_settings_widgets(_settings_refs, get_tree())
	_lobby_box.visible = false
	_settings_box.visible = true
	_manual_box.visible = false
	_end_box.visible = false
	_title_label.text = "CALIBRAGEM DO SUBMARINO & ÁUDIO"


func _show_manual_view() -> void:
	_lobby_box.visible = false
	_settings_box.visible = false
	_manual_box.visible = true
	_end_box.visible = false
	_title_label.text = "MANUAL OPERACIONAL DA TRIPULAÇÃO"


func _get_selected_port() -> int:
	if _port_input == null:
		return 7777
	var raw: String = _port_input.text.strip_edges()
	if raw.is_empty() or not raw.is_valid_int():
		return 7777
	return clampi(raw.to_int(), 1, 65535)


func _on_solo_pressed() -> void:
	if session_manager == null:
		return
	_was_multiplayer = false
	_was_host = true
	if is_inside_tree():
		get_tree().root.set_meta(&"is_coop_session", false)
	session_manager.start_solo()


func _on_host_pressed() -> void:
	if session_manager == null:
		return
	var port: int = _get_selected_port()
	_was_multiplayer = true
	_was_host = true
	if is_inside_tree():
		get_tree().root.set_meta(&"is_coop_session", true)
	var err: Error = session_manager.host_game(port)
	if err != OK:
		if is_inside_tree():
			get_tree().root.set_meta(&"is_coop_session", false)
		_status_label.text = "Erro ao abrir servidor na porta %d (cód. %d)." % [port, err]
		_status_label.add_theme_color_override(&"font_color", COL_RUST_RED)


func _on_join_pressed() -> void:
	if session_manager == null:
		return
	var ip: String = _ip_input.text.strip_edges() if _ip_input != null else "127.0.0.1"
	if ip.is_empty():
		ip = "127.0.0.1"
	var port: int = _get_selected_port()
	_was_multiplayer = true
	_was_host = false
	if is_inside_tree():
		get_tree().root.set_meta(&"is_coop_session", true)
	_status_label.text = "Conectando a %s:%d..." % [ip, port]
	_status_label.add_theme_color_override(&"font_color", COL_AMBER)
	var err: Error = session_manager.join_game(ip, port)
	if err != OK:
		if is_inside_tree():
			get_tree().root.set_meta(&"is_coop_session", false)
		_status_label.text = "Falha ao iniciar conexão para %s:%d (cód. %d)." % [ip, port, err]
		_status_label.add_theme_color_override(&"font_color", COL_RUST_RED)


func _on_quit_pressed() -> void:
	if is_inside_tree():
		get_tree().quit()


func _on_session_started(is_multiplayer: bool, is_host: bool) -> void:
	_was_multiplayer = is_multiplayer
	_was_host = is_host
	if is_inside_tree():
		get_tree().root.set_meta(&"is_coop_session", is_multiplayer)
		get_tree().paused = false
	_set_overlay_visible(false)
	if _pause_menu != null and _pause_menu.is_open():
		_pause_menu.close_pause(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	call_deferred(&"_post_session_mount")


func _post_session_mount() -> void:
	if is_inside_tree():
		DiegeticOnboardingScript.ensure_cabin_board_mounted(get_tree())
		PauseMenuScript.route_scene_sfx_players(get_tree())


func _on_connection_failed(reason: String) -> void:
	if is_inside_tree():
		get_tree().root.set_meta(&"is_coop_session", false)
		get_tree().paused = false
	if _pause_menu != null and _pause_menu.is_open():
		_pause_menu.close_pause(false)
	_set_overlay_visible(true)
	_show_lobby_view()
	_status_label.text = reason
	_status_label.add_theme_color_override(&"font_color", COL_RUST_RED)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_match_state_changed(new_state: int, reason: String) -> void:
	if new_state == int(CoopMatchManager.MatchState.VICTORY):
		if _pause_menu != null and _pause_menu.is_open():
			_pause_menu.close_pause(false)
		_set_overlay_visible(true)
		_lobby_box.visible = false
		_settings_box.visible = false
		_manual_box.visible = false
		_end_box.visible = true
		_title_label.text = "MISSÃO CONCLUÍDA — VITÓRIA!"
		_status_label.text = "O submarino alcançou a Doca de Extração."
		_status_label.add_theme_color_override(&"font_color", COL_EMERALD)
		_end_badge_label.text = "REGISTRO DE EXPEDIÇÃO // EXTRAÇÃO BEM-SUCEDIDA"
		_end_badge_label.add_theme_color_override(&"font_color", COL_EMERALD)
		_end_reason_label.text = reason
		_update_restart_button_access()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif new_state == int(CoopMatchManager.MatchState.DEFEAT):
		if _pause_menu != null and _pause_menu.is_open():
			_pause_menu.close_pause(false)
		_set_overlay_visible(true)
		_lobby_box.visible = false
		_settings_box.visible = false
		_manual_box.visible = false
		_end_box.visible = true
		_title_label.text = "SUBMARINO PERDIDO — DERROTA"
		_status_label.text = "A expedição terminou nas profundezas."
		_status_label.add_theme_color_override(&"font_color", COL_RUST_RED)
		_end_badge_label.text = "SINAL DE EMERGÊNCIA // PERDA DO CASCO"
		_end_badge_label.add_theme_color_override(&"font_color", COL_RUST_RED)
		_end_reason_label.text = reason
		_update_restart_button_access()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _update_restart_button_access() -> void:
	if _restart_btn == null:
		return
	var can_restart: bool = (not _was_multiplayer) or _was_host
	_restart_btn.disabled = not can_restart


func _on_restart_pressed() -> void:
	if is_inside_tree():
		if not _was_multiplayer:
			get_tree().root.set_meta(&"auto_start_mode", "solo")
		elif _was_host:
			get_tree().root.set_meta(&"auto_start_mode", "host")
	if match_manager != null and is_instance_valid(match_manager) and is_inside_tree() and get_tree().current_scene != null:
		match_manager.restart_match()
	else:
		return_to_main_menu(false)


func _on_return_main_menu_pressed() -> void:
	return_to_main_menu(false)


func return_to_main_menu(auto_restart: bool = false) -> void:
	if is_inside_tree():
		get_tree().paused = false
		get_tree().root.set_meta(&"is_coop_session", false)
		if not auto_restart and get_tree().root.has_meta(&"auto_start_mode"):
			get_tree().root.remove_meta(&"auto_start_mode")
	if _pause_menu != null and _pause_menu.is_open():
		_pause_menu.close_pause(false)
	if is_inside_tree() and get_tree().current_scene != null and match_manager != null and is_instance_valid(match_manager):
		match_manager.restart_match()
		return
	if session_manager != null and is_instance_valid(session_manager):
		session_manager.close_session()
	_set_overlay_visible(true)
	_show_lobby_view()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
