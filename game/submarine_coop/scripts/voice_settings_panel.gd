class_name VoiceSettingsPanel
extends PanelContainer
## Painel modular de configuração de tratamento de áudio e voz por proximidade.
## Permite ajustar redução de ruído, filtro passa-alta, limite de ativação,
## ganho, hangover, limitador, dispositivo de entrada e retorno local de teste.

signal closed_requested

var _voice_chat: ProximityVoiceChat3D
var _syncing_ui: bool = false

var _device_opt: OptionButton
var _open_mic_chk: CheckButton
var _noise_gate_chk: CheckBox
var _noise_red_chk: CheckBox
var _limiter_chk: CheckBox
var _loopback_chk: CheckButton

var _gain_slider: HSlider
var _gain_val: Label
var _thresh_slider: HSlider
var _thresh_val: Label
var _hangover_slider: HSlider
var _hangover_val: Label
var _nr_strength_slider: HSlider
var _nr_strength_val: Label
var _hpf_slider: HSlider
var _hpf_val: Label

var _meter_bar: ProgressBar
var _meter_fill: StyleBoxFlat
var _thresh_marker: ColorRect
var _status_label: Label


func _init() -> void:
	name = "VoiceSettingsPanel"
	visible = false
	custom_minimum_size = Vector2(460, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()


func bind_voice_chat(vc: ProximityVoiceChat3D) -> void:
	_voice_chat = vc
	refresh_from_voice_chat()


func open_panel() -> void:
	refresh_from_voice_chat()
	visible = true


func close_panel() -> void:
	if _voice_chat != null:
		_voice_chat.set_mic_test_loopback(false)
		_voice_chat.save_audio_settings()
	visible = false
	closed_requested.emit()


func refresh_from_voice_chat() -> void:
	if _voice_chat == null:
		return
	_syncing_ui = true
	_populate_devices()
	_open_mic_chk.button_pressed = _voice_chat.open_mic_enabled
	_noise_gate_chk.button_pressed = _voice_chat.noise_gate_enabled
	_noise_red_chk.button_pressed = _voice_chat.noise_reduction_enabled
	_limiter_chk.button_pressed = _voice_chat.soft_limiter_enabled
	_loopback_chk.button_pressed = _voice_chat.mic_test_loopback

	_gain_slider.value = _voice_chat.mic_gain
	_thresh_slider.value = _voice_chat.voice_activation_threshold
	_hangover_slider.value = _voice_chat.voice_hangover_sec
	_nr_strength_slider.value = _voice_chat.noise_reduction_strength
	_hpf_slider.value = _voice_chat.highpass_cutoff_hz
	_update_value_labels()
	_syncing_ui = false


func _process(_delta: float) -> void:
	if not visible or _voice_chat == null:
		return
	var lvl := _voice_chat.current_raw_level
	_meter_bar.value = lvl * 100.0
	var active := _voice_chat.is_transmitting or (lvl >= _voice_chat.voice_activation_threshold * 2.5)
	_meter_fill.bg_color = Color(0.25, 0.92, 0.58, 1.0) if active else Color(0.25, 0.65, 0.85, 0.85)
	_update_threshold_marker()

	var floor_pct := int(round(_voice_chat.current_noise_floor * 250.0))
	if _voice_chat.is_transmitting:
		_status_label.text = "Status: Transmitindo | Ruído ambiente: ~%d%%" % floor_pct
	elif _voice_chat.mic_test_loopback:
		_status_label.text = "Status: Teste local ativo | Ruído ambiente: ~%d%%" % floor_pct
	else:
		_status_label.text = "Status: Silencioso | Ruído ambiente: ~%d%%" % floor_pct


func _build_ui() -> void:
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.05, 0.08, 0.12, 0.95)
	panel_style.border_color = Color(0.25, 0.88, 1.0, 0.65)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(10)
	panel_style.set_content_margin_all(16)
	add_theme_stylebox_override(&"panel", panel_style)

	var root := VBoxContainer.new()
	root.add_theme_constant_override(&"separation", 8)
	add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	var title := Label.new()
	title.text = "TRATAMENTO DE ÁUDIO & VOZ [F8]"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override(&"font_size", 15)
	title.add_theme_color_override(&"font_color", Color(0.25, 0.88, 1.0, 1.0))
	header.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "X"
	close_btn.custom_minimum_size = Vector2(28, 26)
	close_btn.pressed.connect(close_panel)
	header.add_child(close_btn)

	# Medidor de nível em tempo real + linha do limite de ativação
	var meter_wrap := Control.new()
	meter_wrap.custom_minimum_size = Vector2(0, 18)
	root.add_child(meter_wrap)

	_meter_bar = ProgressBar.new()
	_meter_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_meter_bar.show_percentage = false
	_meter_bar.max_value = 100.0
	var meter_bg := StyleBoxFlat.new()
	meter_bg.bg_color = Color(0.08, 0.12, 0.17, 1.0)
	meter_bg.set_corner_radius_all(4)
	_meter_fill = StyleBoxFlat.new()
	_meter_fill.bg_color = Color(0.25, 0.88, 1.0, 1.0)
	_meter_fill.set_corner_radius_all(4)
	_meter_bar.add_theme_stylebox_override(&"background", meter_bg)
	_meter_bar.add_theme_stylebox_override(&"fill", _meter_fill)
	meter_wrap.add_child(_meter_bar)

	_thresh_marker = ColorRect.new()
	_thresh_marker.color = Color(1.0, 0.76, 0.28, 0.95)
	_thresh_marker.custom_minimum_size = Vector2(2, 18)
	_thresh_marker.size = Vector2(2, 18)
	_thresh_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter_wrap.add_child(_thresh_marker)

	_status_label = Label.new()
	_status_label.text = "Status: Silencioso"
	_status_label.add_theme_font_size_override(&"font_size", 11)
	_status_label.add_theme_color_override(&"font_color", Color(0.65, 0.76, 0.86, 1.0))
	root.add_child(_status_label)

	# Dispositivo
	var dev_row := HBoxContainer.new()
	root.add_child(dev_row)
	var dev_lbl := Label.new()
	dev_lbl.text = "Microfone:"
	dev_lbl.custom_minimum_size = Vector2(140, 0)
	dev_row.add_child(dev_lbl)
	_device_opt = OptionButton.new()
	_device_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_device_opt.item_selected.connect(_on_device_selected)
	dev_row.add_child(_device_opt)

	_open_mic_chk = CheckButton.new()
	_open_mic_chk.text = "Microfone Aberto [M] (desligado = PTT [V])"
	_open_mic_chk.toggled.connect(func(v: bool) -> void:
		if not _syncing_ui and _voice_chat != null:
			_voice_chat.set_open_mic(v)
	)
	root.add_child(_open_mic_chk)

	# Sliders
	var gain_row := _add_slider_row(root, "Ganho do Mic:", 0.2, 4.0, 0.05)
	_gain_slider = gain_row["slider"]
	_gain_val = gain_row["val"]
	_gain_slider.value_changed.connect(func(v: float) -> void:
		if not _syncing_ui and _voice_chat != null:
			_voice_chat.mic_gain = v
		_update_value_labels()
	)

	var thresh_row := _add_slider_row(root, "Limite de Ativação:", 0.002, 0.15, 0.002)
	_thresh_slider = thresh_row["slider"]
	_thresh_val = thresh_row["val"]
	_thresh_slider.value_changed.connect(func(v: float) -> void:
		if not _syncing_ui and _voice_chat != null:
			_voice_chat.voice_activation_threshold = v
		_update_value_labels()
	)

	var hang_row := _add_slider_row(root, "Sustentação (Hangover):", 0.08, 0.80, 0.02)
	_hangover_slider = hang_row["slider"]
	_hangover_val = hang_row["val"]
	_hangover_slider.value_changed.connect(func(v: float) -> void:
		if not _syncing_ui and _voice_chat != null:
			_voice_chat.voice_hangover_sec = v
		_update_value_labels()
	)

	_noise_red_chk = CheckBox.new()
	_noise_red_chk.text = "Redução de Ruído Adaptativa (chiado / ventoinha)"
	_noise_red_chk.toggled.connect(func(v: bool) -> void:
		if not _syncing_ui and _voice_chat != null:
			_voice_chat.noise_reduction_enabled = v
	)
	root.add_child(_noise_red_chk)

	var nr_row := _add_slider_row(root, "Força Redução Ruído:", 0.0, 1.0, 0.05)
	_nr_strength_slider = nr_row["slider"]
	_nr_strength_val = nr_row["val"]
	_nr_strength_slider.value_changed.connect(func(v: float) -> void:
		if not _syncing_ui and _voice_chat != null:
			_voice_chat.noise_reduction_strength = v
		_update_value_labels()
	)

	var hpf_row := _add_slider_row(root, "Filtro Graves (HPF):", 0.0, 260.0, 10.0)
	_hpf_slider = hpf_row["slider"]
	_hpf_val = hpf_row["val"]
	_hpf_slider.value_changed.connect(func(v: float) -> void:
		if not _syncing_ui and _voice_chat != null:
			_voice_chat.highpass_cutoff_hz = v
		_update_value_labels()
	)

	_noise_gate_chk = CheckBox.new()
	_noise_gate_chk.text = "Aplicar Limite de Ativação também no PTT [V]"
	_noise_gate_chk.toggled.connect(func(v: bool) -> void:
		if not _syncing_ui and _voice_chat != null:
			_voice_chat.noise_gate_enabled = v
	)
	root.add_child(_noise_gate_chk)

	_limiter_chk = CheckBox.new()
	_limiter_chk.text = "Limitador Anti-Estouro (Soft Limiter)"
	_limiter_chk.toggled.connect(func(v: bool) -> void:
		if not _syncing_ui and _voice_chat != null:
			_voice_chat.soft_limiter_enabled = v
	)
	root.add_child(_limiter_chk)

	_loopback_chk = CheckButton.new()
	_loopback_chk.text = "Testar Microfone (Ouvir retorno local tratado)"
	_loopback_chk.toggled.connect(func(v: bool) -> void:
		if not _syncing_ui and _voice_chat != null:
			_voice_chat.set_mic_test_loopback(v)
	)
	root.add_child(_loopback_chk)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 8)
	root.add_child(footer)

	var reset_btn := Button.new()
	reset_btn.text = "Restaurar Padrão"
	reset_btn.pressed.connect(func() -> void:
		if _voice_chat != null:
			_voice_chat.reset_audio_settings_to_default()
			refresh_from_voice_chat()
	)
	footer.add_child(reset_btn)

	var save_btn := Button.new()
	save_btn.text = "Salvar e Fechar [F8]"
	save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_btn.pressed.connect(close_panel)
	footer.add_child(save_btn)


func _add_slider_row(parent: Control, label_text: String, min_v: float, max_v: float, step_v: float) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(165, 0)
	lbl.add_theme_font_size_override(&"font_size", 12)
	row.add_child(lbl)

	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)

	var val := Label.new()
	val.custom_minimum_size = Vector2(58, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.add_theme_font_size_override(&"font_size", 12)
	row.add_child(val)
	return {"slider": slider, "val": val}


func _populate_devices() -> void:
	_device_opt.clear()
	if _voice_chat == null:
		return
	var devices := _voice_chat.get_input_devices()
	var selected_idx := 0
	for i in range(devices.size()):
		var dev := devices[i]
		_device_opt.add_item(dev)
		if dev == _voice_chat.input_device_name:
			selected_idx = i
	if _device_opt.item_count > 0:
		_device_opt.select(selected_idx)


func _on_device_selected(idx: int) -> void:
	if _syncing_ui or _voice_chat == null:
		return
	var dev_name := _device_opt.get_item_text(idx)
	_voice_chat.set_input_device(dev_name)


func _update_value_labels() -> void:
	_gain_val.text = "%.2fx" % _gain_slider.value
	_thresh_val.text = "%d%%" % int(round(_thresh_slider.value * 250.0))
	_hangover_val.text = "%.2fs" % _hangover_slider.value
	_nr_strength_val.text = "%d%%" % int(round(_nr_strength_slider.value * 100.0))
	_hpf_val.text = "%d Hz" % int(round(_hpf_slider.value))
	_update_threshold_marker()


func _update_threshold_marker() -> void:
	if _meter_bar.size.x <= 1.0 or _voice_chat == null:
		return
	var norm := clampf(_voice_chat.voice_activation_threshold * 2.5, 0.0, 1.0)
	_thresh_marker.position.x = clampf(norm * _meter_bar.size.x - 1.0, 0.0, _meter_bar.size.x - 2.0)
