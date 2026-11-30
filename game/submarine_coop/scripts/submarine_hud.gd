class_name SubmarineHUD
extends CanvasLayer
## HUD minimalista abissal-industrial: exibe apenas retícula e opções de interação + hotbar de 3 slots (teclas 1, 2, 3),
## sem barras de telemetria, profundidade ou controles fixos.

const HOTBAR_SLOT_COUNT := 3
const VoiceSettingsPanelScript := preload("res://game/submarine_coop/scripts/voice_settings_panel.gd")
const EquipmentInventoryPanelScript := preload("res://game/submarine_coop/scripts/equipment_inventory_panel.gd")

const COL_BG_DARK := Color(0.055, 0.060, 0.058, 0.90)
const COL_BG_INACTIVE := Color(0.045, 0.050, 0.048, 0.78)
const COL_BG_ACTIVE := Color(0.145, 0.120, 0.085, 0.94)
const COL_BORDER_DIM := Color(0.28, 0.29, 0.26, 0.65)
const COL_CYAN := Color(0.88, 0.58, 0.24, 1.0)
const COL_AMBER := Color(0.95, 0.64, 0.22, 1.0)
const COL_EMERALD := Color(0.46, 0.72, 0.52, 1.0)
const COL_CORAL := Color(0.85, 0.34, 0.24, 1.0)
const COL_TEXT_MAIN := Color(0.90, 0.89, 0.84, 1.0)
const COL_TEXT_MUTED := Color(0.56, 0.58, 0.54, 1.0)

@export var character: ModularFPCharacter
@export var ray_interactor: RayInteractor3D
@export var fp_controller: PlayerFPController
@export var grid_builder: CraftGridBuilder3D
@export var voice_chat: ProximityVoiceChat3D

@onready var hotbar_container: HBoxContainer = %HotbarContainer

var _hud_root: Control

var _crosshair_ticks: Array[ColorRect] = []
var _crosshair_dot: ColorRect
var _prompt_pill: PanelContainer
var _prompt_icon: TextureRect
var prompt_label: Label
var hold_progress_bar: ProgressBar

var _slot_panels: Array[PanelContainer] = []
var _slot_keycaps: Array[PanelContainer] = []
var _slot_keycap_labels: Array[Label] = []
var _slot_icons: Array[TextureRect] = []
var _slot_labels: Array[Label] = []
var _slot_sublabels: Array[Label] = []
var _slot_accent_bars: Array[ColorRect] = []

var _style_active: StyleBoxFlat
var _style_inactive: StyleBoxFlat
var _style_keycap_active: StyleBoxFlat
var _style_keycap_inactive: StyleBoxFlat

var _last_signature: String = ""
var _ray_prompt: String = ""
var _ray_progress: float = 0.0
var _build_prompt: String = ""
var _build_valid: bool = true
var _transient_notice: String = ""
var _transient_timer: float = 0.0
var _reticle_accum: float = 0.0
var _voice_panel: PanelContainer
var _equip_panel: EquipmentInventoryPanel


func _ready() -> void:
	_build_styles()
	_ensure_hud_root()
	_configure_hotbar_container()
	_build_hotbar_slots()
	_build_center_reticle_and_prompt()

	if voice_chat == null and character != null:
		voice_chat = character.find_child("ProximityVoiceChat", true, false) as ProximityVoiceChat3D

	_ensure_voice_settings_panel()

	if character != null and character.hand_holder != null:
		if not character.hand_holder.slots_changed.is_connected(_refresh_hotbar):
			character.hand_holder.slots_changed.connect(_refresh_hotbar)

	if ray_interactor != null and not ray_interactor.focus_prompt_changed.is_connected(_on_ray_prompt_changed):
		ray_interactor.focus_prompt_changed.connect(_on_ray_prompt_changed)

	if grid_builder != null and not grid_builder.build_prompt_changed.is_connected(_on_build_prompt_changed):
		grid_builder.build_prompt_changed.connect(_on_build_prompt_changed)

	_refresh_hotbar()
	_refresh_interaction_ui()


func _process(delta: float) -> void:
	if not visible:
		return
	if _transient_timer > 0.0:
		_transient_timer = maxf(0.0, _transient_timer - delta)
		if _transient_timer <= 0.0:
			_transient_notice = ""
			_refresh_interaction_ui()

	var sig := _compute_signature()
	if sig != _last_signature:
		_refresh_hotbar()

	_reticle_accum += delta
	if _reticle_accum >= 0.08:
		_reticle_accum = 0.0
		_refresh_interaction_ui()


func show_transient_notice(text: String, duration: float = 1.6) -> void:
	_transient_notice = text
	_transient_timer = maxf(duration, 0.2)
	_refresh_interaction_ui()


func get_interaction_prompt_text() -> String:
	if fp_controller != null and fp_controller.bound_pilot_seat != null:
		return "[E] Sair do Leme"
	if fp_controller != null and fp_controller.bound_periscope != null:
		var bearing := roundi(fp_controller.bound_periscope.get_bearing_deg()) % 360
		return "[E] Sair do Periscópio (360°) | Scroll: Zoom | %03d°" % bearing
	if not _ray_prompt.is_empty():
		return _ray_prompt
	if not _build_prompt.is_empty():
		return _build_prompt
	if voice_chat != null and voice_chat.is_transmitting:
		return "[VOZ 3D] Transmitindo (%s)..." % ("Mic Aberto [M]" if voice_chat.open_mic_enabled else "PTT [V]")
	if _transient_timer > 0.0 and not _transient_notice.is_empty():
		return _transient_notice
	return ""


func get_hold_progress_ratio() -> float:
	if not _ray_prompt.is_empty():
		return _ray_progress
	return 0.0


func _on_ray_prompt_changed(prompt_text: String, progress: float) -> void:
	_ray_prompt = prompt_text
	_ray_progress = progress
	_refresh_interaction_ui()


func _on_build_prompt_changed(prompt_text: String, is_valid_placement: bool) -> void:
	_build_prompt = prompt_text
	_build_valid = is_valid_placement
	_refresh_interaction_ui()


func _build_styles() -> void:
	_style_active = StyleBoxFlat.new()
	_style_active.bg_color = COL_BG_ACTIVE
	_style_active.border_color = COL_CYAN
	_style_active.set_border_width_all(2)
	_style_active.set_corner_radius_all(9)
	_style_active.content_margin_left = 10
	_style_active.content_margin_right = 10
	_style_active.content_margin_top = 8
	_style_active.content_margin_bottom = 6

	_style_inactive = StyleBoxFlat.new()
	_style_inactive.bg_color = COL_BG_INACTIVE
	_style_inactive.border_color = COL_BORDER_DIM
	_style_inactive.set_border_width_all(1)
	_style_inactive.set_corner_radius_all(9)
	_style_inactive.content_margin_left = 10
	_style_inactive.content_margin_right = 10
	_style_inactive.content_margin_top = 8
	_style_inactive.content_margin_bottom = 6

	_style_keycap_active = StyleBoxFlat.new()
	_style_keycap_active.bg_color = COL_CYAN
	_style_keycap_active.set_corner_radius_all(5)
	_style_keycap_active.content_margin_left = 6
	_style_keycap_active.content_margin_right = 6
	_style_keycap_active.content_margin_top = 1
	_style_keycap_active.content_margin_bottom = 1

	_style_keycap_inactive = StyleBoxFlat.new()
	_style_keycap_inactive.bg_color = Color(0.14, 0.20, 0.27, 0.92)
	_style_keycap_inactive.border_color = COL_BORDER_DIM
	_style_keycap_inactive.set_border_width_all(1)
	_style_keycap_inactive.set_corner_radius_all(5)
	_style_keycap_inactive.content_margin_left = 6
	_style_keycap_inactive.content_margin_right = 6
	_style_keycap_inactive.content_margin_top = 1
	_style_keycap_inactive.content_margin_bottom = 1


func _ensure_hud_root() -> void:
	_hud_root = Control.new()
	_hud_root.name = "HudOverlayRoot"
	_hud_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_root)


func _configure_hotbar_container() -> void:
	if hotbar_container == null:
		return
	hotbar_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hotbar_container.anchor_left = 0.5
	hotbar_container.anchor_top = 1.0
	hotbar_container.anchor_right = 0.5
	hotbar_container.anchor_bottom = 1.0
	hotbar_container.offset_left = -310.0
	hotbar_container.offset_top = -94.0
	hotbar_container.offset_right = 310.0
	hotbar_container.offset_bottom = -18.0
	hotbar_container.add_theme_constant_override(&"separation", 12)


func _build_center_reticle_and_prompt() -> void:
	var center := Control.new()
	center.name = "CenterReticleRoot"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.anchor_left = 0.5
	center.anchor_top = 0.5
	center.anchor_right = 0.5
	center.anchor_bottom = 0.5
	center.offset_left = -160.0
	center.offset_top = -30.0
	center.offset_right = 160.0
	center.offset_bottom = 120.0
	_hud_root.add_child(center)

	# Retícula em cruz + ponto central
	var reticle_box := Control.new()
	reticle_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reticle_box.position = Vector2(160.0, 30.0)
	center.add_child(reticle_box)

	_crosshair_dot = ColorRect.new()
	_crosshair_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair_dot.size = Vector2(3.0, 3.0)
	_crosshair_dot.position = Vector2(-1.5, -1.5)
	_crosshair_dot.color = Color(1.0, 1.0, 1.0, 0.9)
	reticle_box.add_child(_crosshair_dot)

	var tick_specs := [
		[Vector2(-10.0, -1.0), Vector2(5.0, 2.0)],
		[Vector2(5.0, -1.0), Vector2(5.0, 2.0)],
		[Vector2(-1.0, -10.0), Vector2(2.0, 5.0)],
		[Vector2(-1.0, 5.0), Vector2(2.0, 5.0)],
	]
	for spec in tick_specs:
		var tick := ColorRect.new()
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick.position = spec[0]
		tick.size = spec[1]
		tick.color = Color(0.85, 0.95, 1.0, 0.65)
		reticle_box.add_child(tick)
		_crosshair_ticks.append(tick)

	# Prompt contextual abaixo da retícula
	var prompt_vbox := VBoxContainer.new()
	prompt_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_vbox.anchor_left = 0.5
	prompt_vbox.anchor_top = 0.0
	prompt_vbox.anchor_right = 0.5
	prompt_vbox.anchor_bottom = 0.0
	prompt_vbox.offset_left = -150.0
	prompt_vbox.offset_top = 52.0
	prompt_vbox.offset_right = 150.0
	prompt_vbox.offset_bottom = 110.0
	prompt_vbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	prompt_vbox.add_theme_constant_override(&"separation", 6)
	center.add_child(prompt_vbox)

	var align_center := CenterContainer.new()
	align_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_vbox.add_child(align_center)

	_prompt_pill = PanelContainer.new()
	_prompt_pill.name = "PromptPill"
	_prompt_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill_style := StyleBoxFlat.new()
	pill_style.bg_color = COL_BG_DARK
	pill_style.border_color = COL_CYAN
	pill_style.set_border_width_all(1)
	pill_style.set_corner_radius_all(8)
	pill_style.content_margin_left = 12
	pill_style.content_margin_right = 12
	pill_style.content_margin_top = 5
	pill_style.content_margin_bottom = 5
	_prompt_pill.add_theme_stylebox_override(&"panel", pill_style)
	_prompt_pill.visible = false
	align_center.add_child(_prompt_pill)

	var pill_row := HBoxContainer.new()
	pill_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill_row.add_theme_constant_override(&"separation", 8)
	_prompt_pill.add_child(pill_row)

	_prompt_icon = TextureRect.new()
	_prompt_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_icon.custom_minimum_size = Vector2(22.0, 22.0)
	_prompt_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_prompt_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_prompt_icon.visible = false
	pill_row.add_child(_prompt_icon)

	prompt_label = Label.new()
	prompt_label.name = "PromptLabel"
	prompt_label.visible = false
	prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_label.add_theme_font_size_override(&"font_size", 13)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pill_row.add_child(prompt_label)

	var bar_center := CenterContainer.new()
	bar_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_vbox.add_child(bar_center)

	hold_progress_bar = ProgressBar.new()
	hold_progress_bar.name = "HoldProgressBar"
	hold_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hold_progress_bar.min_value = 0.0
	hold_progress_bar.max_value = 1.0
	hold_progress_bar.show_percentage = false
	hold_progress_bar.custom_minimum_size = Vector2(180.0, 7.0)
	hold_progress_bar.visible = false
	var h_bg := StyleBoxFlat.new()
	h_bg.bg_color = Color(0.05, 0.08, 0.12, 0.88)
	h_bg.set_corner_radius_all(4)
	hold_progress_bar.add_theme_stylebox_override(&"background", h_bg)
	var h_fill := StyleBoxFlat.new()
	h_fill.bg_color = COL_CYAN
	h_fill.set_corner_radius_all(4)
	hold_progress_bar.add_theme_stylebox_override(&"fill", h_fill)
	bar_center.add_child(hold_progress_bar)


func _build_hotbar_slots() -> void:
	if hotbar_container == null:
		return
	for child in hotbar_container.get_children():
		child.queue_free()
	_slot_panels.clear()
	_slot_keycaps.clear()
	_slot_keycap_labels.clear()
	_slot_icons.clear()
	_slot_labels.clear()
	_slot_sublabels.clear()
	_slot_accent_bars.clear()

	for i in range(HOTBAR_SLOT_COUNT):
		var panel := PanelContainer.new()
		panel.name = "HotbarSlot_%d" % (i + 1)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.custom_minimum_size = Vector2(198.0, 74.0)
		panel.add_theme_stylebox_override(&"panel", _style_inactive)

		var outer_vbox := VBoxContainer.new()
		outer_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		outer_vbox.add_theme_constant_override(&"separation", 4)
		panel.add_child(outer_vbox)

		var row := HBoxContainer.new()
		row.name = "SlotRow"
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override(&"separation", 8)
		outer_vbox.add_child(row)

		# Badge da tecla [1..3]
		var keycap := PanelContainer.new()
		keycap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		keycap.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		keycap.add_theme_stylebox_override(&"panel", _style_keycap_inactive)
		row.add_child(keycap)

		var keycap_lbl := Label.new()
		keycap_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		keycap_lbl.text = str(i + 1)
		keycap_lbl.add_theme_font_size_override(&"font_size", 11)
		keycap.add_child(keycap_lbl)

		# Ícone cartoon do item
		var icon_rect := TextureRect.new()
		icon_rect.name = "SlotIcon"
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_rect.custom_minimum_size = Vector2(40.0, 40.0)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.visible = false
		row.add_child(icon_rect)

		# Nome + subtítulo/munição
		var text_col := VBoxContainer.new()
		text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_col.alignment = BoxContainer.ALIGNMENT_CENTER
		text_col.add_theme_constant_override(&"separation", 1)
		row.add_child(text_col)

		var lbl := Label.new()
		lbl.name = "SlotLabel"
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		lbl.add_theme_font_size_override(&"font_size", 12)
		text_col.add_child(lbl)

		var sub_lbl := Label.new()
		sub_lbl.name = "SlotSubLabel"
		sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub_lbl.add_theme_font_size_override(&"font_size", 11)
		text_col.add_child(sub_lbl)

		# Barra de destaque inferior
		var accent := ColorRect.new()
		accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
		accent.custom_minimum_size = Vector2(0.0, 3.0)
		accent.color = Color(0.25, 0.35, 0.45, 0.4)
		outer_vbox.add_child(accent)

		hotbar_container.add_child(panel)
		_slot_panels.append(panel)
		_slot_keycaps.append(keycap)
		_slot_keycap_labels.append(keycap_lbl)
		_slot_icons.append(icon_rect)
		_slot_labels.append(lbl)
		_slot_sublabels.append(sub_lbl)
		_slot_accent_bars.append(accent)


func _refresh_interaction_ui() -> void:
	var active_prompt := get_interaction_prompt_text()
	var show_prompt := not active_prompt.is_empty()
	if _prompt_pill != null:
		_prompt_pill.visible = show_prompt
	if prompt_label != null:
		prompt_label.text = active_prompt
		prompt_label.visible = show_prompt
		if fp_controller != null and (fp_controller.bound_pilot_seat != null or fp_controller.bound_periscope != null):
			prompt_label.modulate = COL_CYAN
		elif not _ray_prompt.is_empty():
			prompt_label.modulate = COL_AMBER if _ray_prompt.begins_with("[Hotbar") else COL_TEXT_MAIN
		elif not _build_prompt.is_empty():
			prompt_label.modulate = COL_EMERALD if _build_valid else COL_CORAL
		elif voice_chat != null and voice_chat.is_transmitting:
			prompt_label.modulate = COL_EMERALD
		elif _transient_timer > 0.0:
			prompt_label.modulate = COL_CYAN
	if hold_progress_bar != null:
		var show_bar := (not _ray_prompt.is_empty() and _ray_progress > 0.001)
		hold_progress_bar.visible = show_bar
		hold_progress_bar.value = _ray_progress if show_bar else 0.0
	_refresh_prompt_icon_and_reticle()


func _refresh_prompt_icon_and_reticle() -> void:
	var has_focus := false
	var reticle_col := Color(0.88, 0.96, 1.0, 0.72)
	var icon_tex: Texture2D = null

	if ray_interactor != null:
		if ray_interactor.focused_grabbable != null and is_instance_valid(ray_interactor.focused_grabbable):
			has_focus = true
			reticle_col = COL_AMBER
			if ray_interactor.focused_grabbable.has_method(&"get_icon"):
				icon_tex = ray_interactor.focused_grabbable.get_icon()
		elif ray_interactor.focused_interactable != null and is_instance_valid(ray_interactor.focused_interactable):
			has_focus = true
			reticle_col = COL_CYAN
	elif not _build_prompt.is_empty():
		has_focus = true
		reticle_col = COL_EMERALD if _build_valid else COL_CORAL

	if _prompt_icon != null:
		_prompt_icon.texture = icon_tex
		_prompt_icon.visible = icon_tex != null

	if _crosshair_dot != null:
		_crosshair_dot.color = reticle_col
	for tick in _crosshair_ticks:
		tick.color = reticle_col if has_focus else Color(0.85, 0.95, 1.0, 0.55)


func _compute_signature() -> String:
	if character == null or character.hand_holder == null:
		return ""
	var hand := character.hand_holder
	hand.ensure_slots_initialized()
	var parts: PackedStringArray = [str(hand.active_slot)]
	for i in range(HOTBAR_SLOT_COUNT):
		parts.append(_format_slot_text(hand.get_slot_item(i), i))
	return "|".join(parts)


func _refresh_hotbar() -> void:
	if character == null or character.hand_holder == null or _slot_panels.size() < HOTBAR_SLOT_COUNT:
		return
	var hand := character.hand_holder
	hand.ensure_slots_initialized()
	for i in range(HOTBAR_SLOT_COUNT):
		var is_active := (i == hand.active_slot)
		_slot_panels[i].add_theme_stylebox_override(&"panel", _style_active if is_active else _style_inactive)
		_slot_keycaps[i].add_theme_stylebox_override(&"panel", _style_keycap_active if is_active else _style_keycap_inactive)
		_slot_keycap_labels[i].modulate = Color(0.04, 0.08, 0.12, 1.0) if is_active else COL_TEXT_MUTED
		_slot_accent_bars[i].color = COL_CYAN if is_active else Color(0.22, 0.30, 0.38, 0.35)

		var item := hand.get_slot_item(i)
		var has_item := item != null and is_instance_valid(item)
		var icon_tex := item.get_icon() if (has_item and item.has_method(&"get_icon")) else null

		_slot_icons[i].texture = icon_tex
		_slot_icons[i].visible = icon_tex != null
		_slot_icons[i].modulate = Color(1.0, 1.0, 1.0, 1.0 if is_active else 0.82)

		if has_item:
			_slot_labels[i].text = item.get_display_name()
			_slot_labels[i].modulate = COL_TEXT_MAIN if is_active else Color(0.84, 0.90, 0.96, 1.0)
			_slot_sublabels[i].text = _get_item_sublabel(item, is_active)
			_slot_sublabels[i].modulate = COL_CYAN if is_active else COL_TEXT_MUTED
		else:
			_slot_labels[i].text = "Vazio"
			_slot_labels[i].modulate = Color(0.55, 0.66, 0.76, 1.0) if is_active else Color(0.40, 0.48, 0.56, 1.0)
			_slot_sublabels[i].text = "Livre" if is_active else "—"
			_slot_sublabels[i].modulate = Color(0.42, 0.52, 0.60, 0.85)
	_last_signature = _compute_signature()


func _get_item_sublabel(item: Grabbable3D, is_active: bool) -> String:
	if is_instance_valid(item.body):
		for child in item.body.get_children():
			if child is ModularWeapon3D:
				var w := child as ModularWeapon3D
				if w.is_reloading():
					return "RECARREGANDO..."
				if w.definition != null and w.definition.max_ammo > 0:
					return "%d / %d  [R]" % [w.get_current_ammo(), w.definition.max_ammo]
				break
	if item.is_equippable():
		return "[LMB] EQUIPAR" if is_active else "EQUIPÁVEL"
	if item.get_ammo_type() != &"":
		return "%d UN. [B] MOCHILA" % item.get_ammo_units() if is_active else "%d UN." % item.get_ammo_units()
	return "EQUIPADO" if is_active else "GUARDADO"


func _format_slot_text(item: Grabbable3D, slot_idx: int) -> String:
	var key_num := slot_idx + 1
	if item == null or not is_instance_valid(item):
		return "[%d]\nVazio" % key_num
	var item_name := item.get_display_name()
	if is_instance_valid(item.body):
		for child in item.body.get_children():
			if child is ModularWeapon3D:
				var w := child as ModularWeapon3D
				if w.definition != null and w.definition.max_ammo > 0:
					return "[%d] %s\n(%d/%d)" % [key_num, item_name, w.get_current_ammo(), w.definition.max_ammo]
				break
	return "[%d]\n%s" % [key_num, item_name]


func _ensure_voice_settings_panel() -> void:
	if _voice_panel != null or _hud_root == null:
		return
	var center := CenterContainer.new()
	center.name = "VoiceSettingsCenter"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(center)

	_voice_panel = VoiceSettingsPanelScript.new()
	_voice_panel.bind_voice_chat(voice_chat)
	_voice_panel.closed_requested.connect(_on_voice_panel_closed)
	center.add_child(_voice_panel)


func toggle_voice_settings() -> bool:
	_ensure_voice_settings_panel()
	if _voice_panel == null:
		return false
	if _voice_panel.visible:
		_voice_panel.close_panel()
		return false
	_voice_panel.bind_voice_chat(voice_chat)
	_voice_panel.open_panel()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true


func is_voice_settings_open() -> bool:
	return _voice_panel != null and _voice_panel.visible


func close_voice_settings() -> void:
	if _voice_panel != null and _voice_panel.visible:
		_voice_panel.close_panel()


func _on_voice_panel_closed() -> void:
	if character != null and character.is_multiplayer_authority():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _ensure_equipment_panel() -> void:
	if _equip_panel != null or _hud_root == null:
		return
	var center := CenterContainer.new()
	center.name = "EquipmentInventoryCenter"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(center)

	_equip_panel = EquipmentInventoryPanelScript.new() as EquipmentInventoryPanel
	var eq_inv: PlayerEquipmentInventory3D = character.get_node_or_null("PlayerEquipmentInventory3D") as PlayerEquipmentInventory3D if character != null else null
	_equip_panel.bind_equipment(eq_inv)
	_equip_panel.closed_requested.connect(_on_voice_panel_closed)
	center.add_child(_equip_panel)


func toggle_equipment_panel() -> bool:
	_ensure_equipment_panel()
	if _equip_panel == null:
		return false
	if _equip_panel.visible:
		_equip_panel.close_panel()
		return false
	var eq_inv: PlayerEquipmentInventory3D = character.get_node_or_null("PlayerEquipmentInventory3D") as PlayerEquipmentInventory3D if character != null else null
	_equip_panel.bind_equipment(eq_inv)
	_equip_panel.open_panel()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true


func is_equipment_panel_open() -> bool:
	return _equip_panel != null and _equip_panel.visible


func close_equipment_panel() -> void:
	if _equip_panel != null and _equip_panel.visible:
		_equip_panel.close_panel()
