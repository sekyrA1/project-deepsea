class_name EquipmentInventoryPanel
extends PanelContainer
## Painel de Equipamentos (Cabeça, Peitoral, Calça, Pés, Costas: Mochila/O2) e Inventário da Mochila.

signal closed_requested()

var _equip_inv: PlayerEquipmentInventory3D = null
var _slot_rows: Dictionary = {} # slot_name -> { "label": Label, "btn": Button }
var _stats_label: Label = null
var _bp_header: Label = null
var _bp_container: VBoxContainer = null
var _store_btn: Button = null


func _ready() -> void:
	visible = false
	custom_minimum_size = Vector2(560.0, 440.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.068, 0.075, 0.95)
	style.border_color = Color(0.88, 0.58, 0.24, 0.90)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(16)
	add_theme_stylebox_override(&"panel", style)
	_build_ui()


func bind_equipment(equip_inv: PlayerEquipmentInventory3D) -> void:
	if _equip_inv == equip_inv:
		return
	if _equip_inv != null and is_instance_valid(_equip_inv):
		if _equip_inv.equipment_changed.is_connected(_on_data_changed):
			_equip_inv.equipment_changed.disconnect(_on_data_changed)
		if _equip_inv.backpack_changed.is_connected(_refresh):
			_equip_inv.backpack_changed.disconnect(_refresh)
	_equip_inv = equip_inv
	if _equip_inv != null:
		if not _equip_inv.equipment_changed.is_connected(_on_data_changed):
			_equip_inv.equipment_changed.connect(_on_data_changed)
		if not _equip_inv.backpack_changed.is_connected(_refresh):
			_equip_inv.backpack_changed.connect(_refresh)
	_refresh()


func open_panel() -> void:
	visible = true
	_refresh()


func close_panel() -> void:
	visible = false
	closed_requested.emit()


func _on_data_changed(_slot: StringName, _def: ItemDefinition) -> void:
	_refresh()


func _build_ui() -> void:
	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override(&"separation", 10)
	add_child(root_v)

	var top_bar := HBoxContainer.new()
	root_v.add_child(top_bar)
	var title := Label.new()
	title.text = "EQUIPAMENTO & MOCHILA  [TAB / I]"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override(&"font_size", 16)
	title.modulate = Color(0.95, 0.68, 0.28, 1.0)
	top_bar.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "Fechar [ESC]"
	close_btn.pressed.connect(close_panel)
	top_bar.add_child(close_btn)

	_stats_label = Label.new()
	_stats_label.add_theme_font_size_override(&"font_size", 12)
	_stats_label.modulate = Color(0.56, 0.88, 0.94, 1.0)
	root_v.add_child(_stats_label)

	root_v.add_child(HSeparator.new())

	var body_h := HBoxContainer.new()
	body_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_h.add_theme_constant_override(&"separation", 16)
	root_v.add_child(body_h)

	# Coluna esquerda: 5 slots de roupa / equipamento
	var left_v := VBoxContainer.new()
	left_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_v.add_theme_constant_override(&"separation", 8)
	body_h.add_child(left_v)

	var eq_hdr := Label.new()
	eq_hdr.text = "SLOTS DO CORPO"
	eq_hdr.add_theme_font_size_override(&"font_size", 13)
	eq_hdr.modulate = Color(0.90, 0.89, 0.84, 1.0)
	left_v.add_child(eq_hdr)

	for slot_name: StringName in PlayerEquipmentInventory3D.EQUIP_SLOTS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 6)
		left_v.add_child(row)

		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override(&"font_size", 13)
		row.add_child(lbl)

		var btn := Button.new()
		btn.text = "Tirar"
		var s_copy: StringName = slot_name
		btn.pressed.connect(func() -> void:
			if _equip_inv != null:
				_equip_inv.unequip_slot(s_copy, true)
		)
		row.add_child(btn)
		_slot_rows[slot_name] = {"label": lbl, "btn": btn}

	var equip_hand_btn := Button.new()
	equip_hand_btn.text = "Equipar Item da Mão [LMB]"
	equip_hand_btn.pressed.connect(func() -> void:
		if _equip_inv != null:
			_equip_inv.equip_held_item()
	)
	left_v.add_child(equip_hand_btn)

	# Coluna direita: Mochila
	var right_v := VBoxContainer.new()
	right_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_v.add_theme_constant_override(&"separation", 8)
	body_h.add_child(right_v)

	_bp_header = Label.new()
	_bp_header.text = "MOCHILA (0/0)"
	_bp_header.add_theme_font_size_override(&"font_size", 13)
	_bp_header.modulate = Color(0.90, 0.89, 0.84, 1.0)
	right_v.add_child(_bp_header)

	_store_btn = Button.new()
	_store_btn.text = "Guardar Item da Mão [B]"
	_store_btn.pressed.connect(func() -> void:
		if _equip_inv != null:
			_equip_inv.store_held_item_in_backpack()
	)
	right_v.add_child(_store_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_v.add_child(scroll)

	_bp_container = VBoxContainer.new()
	_bp_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bp_container.add_theme_constant_override(&"separation", 6)
	scroll.add_child(_bp_container)


func _refresh() -> void:
	if _equip_inv == null or not is_instance_valid(_equip_inv) or _stats_label == null:
		return
	var stats: Dictionary = _equip_inv.get_stat_summary()
	_stats_label.text = "O2 +%d  |  Nado +%.1f m/s  |  Armadura %d%%  |  Máscara: %s" % [
		roundi(float(stats["bonus_max_oxygen"])),
		float(stats["bonus_swim_speed"]),
		roundi(float(stats["damage_reduction"]) * 100.0),
		"SIM" if bool(stats["grants_diving_mask"]) else "NÃO",
	]

	for slot_name: StringName in PlayerEquipmentInventory3D.EQUIP_SLOTS:
		var row_info: Dictionary = _slot_rows.get(slot_name, {}) as Dictionary
		var lbl: Label = row_info.get("label", null) as Label
		var btn: Button = row_info.get("btn", null) as Button
		var def: ItemDefinition = _equip_inv.get_equipped_definition(slot_name)
		var slot_title: String = _equip_inv.get_slot_display_name(slot_name)
		if lbl != null:
			lbl.text = "%s: %s" % [slot_title, def.display_name if def != null else "— Vazio —"]
			lbl.modulate = Color(0.95, 0.93, 0.86, 1.0) if def != null else Color(0.55, 0.58, 0.56, 1.0)
		if btn != null:
			btn.disabled = (def == null)

	var cap: int = _equip_inv.get_backpack_capacity()
	_bp_header.text = "MOCHILA (%d / %d)" % [_equip_inv.backpack_items.size(), cap]
	_store_btn.disabled = (cap <= 0)

	for child: Node in _bp_container.get_children():
		child.queue_free()

	if cap <= 0:
		var hint := Label.new()
		hint.text = "Equipe uma Mochila no slot Costas para guardar munição e itens."
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.modulate = Color(0.65, 0.68, 0.66, 1.0)
		_bp_container.add_child(hint)
		return

	if _equip_inv.backpack_items.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "Mochila vazia. Aperte [B] segurando grampos, cenouras ou itens para guardar."
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.modulate = Color(0.65, 0.68, 0.66, 1.0)
		_bp_container.add_child(empty_lbl)
		return

	for i: int in range(_equip_inv.backpack_items.size()):
		var entry: Dictionary = _equip_inv.backpack_items[i]
		var def: ItemDefinition = entry.get("definition", null) as ItemDefinition
		var count: int = int(entry.get("count", 1))
		var ammo_u: int = int(entry.get("ammo_units", 0))
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 6)
		_bp_container.add_child(row)

		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var dname: String = def.display_name if def != null else "Item"
		if def != null and def.ammo_type != &"":
			lbl.text = "%s  [%d un.]" % [dname, ammo_u]
		elif count > 1:
			lbl.text = "%s x%d" % [dname, count]
		else:
			lbl.text = dname
		row.add_child(lbl)

		var take_btn := Button.new()
		take_btn.text = "Pegar"
		var idx_copy: int = i
		take_btn.pressed.connect(func() -> void:
			if _equip_inv != null:
				_equip_inv.withdraw_backpack_item(idx_copy, true)
		)
		row.add_child(take_btn)
