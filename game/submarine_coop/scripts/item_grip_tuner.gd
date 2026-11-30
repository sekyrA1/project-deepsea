extends Node3D
## Cena de estúdio para ajustar manualmente grip_position_offset e grip_rotation_degrees
## de todos os itens em tempo real e salvar diretamente nos arquivos .tres.

const ITEMS_DIR := "res://game/submarine_coop/items/"
const PLAYER_SCENE := preload("res://game/submarine_coop/scenes/player_mechanic.tscn")

enum CameraMode { FIRST_PERSON, HAND_CLOSEUP, SIDE_PROFILE }
enum EditTarget { ITEM_ONLY, BOTH, LEFT_HAND }

var _player: ModularFPCharacter
var _fp_controller: PlayerFPController
var _hand_holder: PhysicsHandHolder3D
var _fp_camera: Camera3D
var _studio_camera: Camera3D
var _camera_mode: int = CameraMode.FIRST_PERSON
var _edit_target: int = EditTarget.ITEM_ONLY

var _item_paths: Array[String] = []
var _current_idx: int = 0
var _current_item: Grabbable3D = null
var _current_def: ItemDefinition = null
var _updating_ui: bool = false

var _item_select: OptionButton
var _cam_select: OptionButton
var _mode_buttons: Array[Button] = []
var _two_handed_check: CheckButton
var _pos_hdr: Label
var _rot_hdr: Label
var _status_label: Label
var _pos_controls: Dictionary = {} # axis -> {slider, spin}
var _rot_controls: Dictionary = {} # axis -> {slider, spin}

var _orbit_yaw: float = 0.65
var _orbit_pitch: float = -0.18
var _orbit_dist: float = 0.78
var _dragging_orbit: bool = false


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_studio_environment()
	_spawn_player()
	_scan_items()
	_build_ui()
	_apply_camera_mode(CameraMode.FIRST_PERSON)
	if not _item_paths.is_empty():
		_load_item_at(0)


func _unhandled_input(event: InputEvent) -> void:
	if _camera_mode == CameraMode.FIRST_PERSON or _studio_camera == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_orbit = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_orbit_dist = clampf(_orbit_dist - 0.08, 0.35, 2.2)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_orbit_dist = clampf(_orbit_dist + 0.08, 0.35, 2.2)
	elif event is InputEventMouseMotion and _dragging_orbit:
		var mm := event as InputEventMouseMotion
		_orbit_yaw -= mm.relative.x * 0.008
		_orbit_pitch = clampf(_orbit_pitch - mm.relative.y * 0.008, -1.1, 1.1)


func _process(_delta: float) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _camera_mode != CameraMode.FIRST_PERSON and _studio_camera != null and _hand_holder != null:
		var pivot := _hand_holder.global_position
		var offset := Basis.from_euler(Vector3(_orbit_pitch, _orbit_yaw, 0.0)) * Vector3(0.0, 0.0, _orbit_dist)
		_studio_camera.global_position = pivot + offset
		_studio_camera.look_at(pivot, Vector3.UP)


func _build_studio_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.09, 0.13, 0.18, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.58, 0.68, 0.78, 1.0)
	env.ambient_light_energy = 0.85

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	add_child(sun)

	var fill_light := OmniLight3D.new()
	fill_light.position = Vector3(0.8, 1.8, -0.9)
	fill_light.light_energy = 0.9
	fill_light.omni_range = 6.0
	add_child(fill_light)

	var floor_body := StaticBody3D.new()
	floor_body.name = "StudioFloor"
	add_child(floor_body)

	var floor_col := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(16.0, 0.4, 16.0)
	floor_col.shape = box_shape
	floor_col.position = Vector3(0.0, -0.2, 0.0)
	floor_body.add_child(floor_col)

	var floor_mesh := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(16.0, 0.4, 16.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.14, 0.18, 0.23, 1.0)
	mat.roughness = 0.85
	mesh.material = mat
	floor_mesh.mesh = mesh
	floor_mesh.position = Vector3(0.0, -0.2, 0.0)
	floor_body.add_child(floor_mesh)

	_studio_camera = Camera3D.new()
	_studio_camera.name = "StudioCamera"
	_studio_camera.near = 0.04
	add_child(_studio_camera)


func _spawn_player() -> void:
	_player = PLAYER_SCENE.instantiate() as ModularFPCharacter
	_player.position = Vector3.ZERO
	add_child(_player)

	_fp_controller = _player.find_child("PlayerFPController", true, false) as PlayerFPController
	if _fp_controller != null:
		_fp_controller.set_process(false)
		_fp_controller.set_physics_process(false)
		_fp_controller.set_process_input(false)
		_fp_controller.set_process_unhandled_input(false)

	var hud := _player.find_child("SubmarineHUD", true, false) as CanvasLayer
	if hud != null:
		hud.visible = false

	_hand_holder = _player.hand_holder
	_fp_camera = _player.find_child("Camera3D", true, false) as Camera3D


func _scan_items() -> void:
	_item_paths.clear()
	var dir := DirAccess.open(ITEMS_DIR)
	if dir == null:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.ends_with(".tscn"):
			_item_paths.append(ITEMS_DIR + fname)
		fname = dir.get_next()
	dir.list_dir_end()
	_item_paths.sort()


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)

	var panel := PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_top = 0.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 0.0
	panel.offset_left = -430.0
	panel.offset_top = 16.0
	panel.offset_right = -16.0
	panel.offset_bottom = 635.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.09, 0.13, 0.90)
	style.border_color = Color(0.25, 0.85, 1.0, 0.85)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(14)
	panel.add_theme_stylebox_override(&"panel", style)
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "AJUSTE MANUAL DE ITENS NA MÃO"
	title.add_theme_font_size_override(&"font_size", 15)
	title.modulate = Color(0.30, 0.90, 1.0, 1.0)
	vbox.add_child(title)

	# Seletor de item
	var item_row := HBoxContainer.new()
	item_row.add_theme_constant_override(&"separation", 6)
	vbox.add_child(item_row)

	var prev_btn := Button.new()
	prev_btn.text = "<"
	prev_btn.pressed.connect(func(): _load_item_at(_current_idx - 1))
	item_row.add_child(prev_btn)

	_item_select = OptionButton.new()
	_item_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for p in _item_paths:
		_item_select.add_item(p.get_file().get_basename())
	_item_select.item_selected.connect(func(idx: int): _load_item_at(idx))
	item_row.add_child(_item_select)

	var next_btn := Button.new()
	next_btn.text = ">"
	next_btn.pressed.connect(func(): _load_item_at(_current_idx + 1))
	item_row.add_child(next_btn)

	# Seletor de câmera
	var cam_row := HBoxContainer.new()
	cam_row.add_theme_constant_override(&"separation", 8)
	vbox.add_child(cam_row)

	var cam_lbl := Label.new()
	cam_lbl.text = "Câmera:"
	cam_row.add_child(cam_lbl)

	_cam_select = OptionButton.new()
	_cam_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cam_select.add_item("1ª Pessoa (Real)")
	_cam_select.add_item("Close na Mão (Botão Dir. gira)")
	_cam_select.add_item("Perfil Lateral (Botão Dir. gira)")
	_cam_select.item_selected.connect(func(idx: int): _apply_camera_mode(idx))
	cam_row.add_child(_cam_select)

	vbox.add_child(HSeparator.new())

	# Modificador ativo: 1. Só Item | 2. Só Mão | 3. Os Dois
	var mode_lbl := Label.new()
	mode_lbl.text = "Modificador:"
	mode_lbl.add_theme_font_size_override(&"font_size", 12)
	mode_lbl.modulate = Color(0.75, 0.85, 0.95, 1.0)
	vbox.add_child(mode_lbl)

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override(&"separation", 6)
	vbox.add_child(mode_row)
	_mode_buttons.clear()
	for mode_spec in [
		[EditTarget.ITEM_ONLY, "1. Item"],
		[EditTarget.BOTH, "2. Mão + Item"],
		[EditTarget.LEFT_HAND, "3. Mão Esq."],
	]:
		var btn := Button.new()
		btn.text = mode_spec[1]
		btn.toggle_mode = true
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var target_id: int = mode_spec[0]
		btn.pressed.connect(func(): _set_edit_target(target_id))
		mode_row.add_child(btn)
		_mode_buttons.append(btn)

	_two_handed_check = CheckButton.new()
	_two_handed_check.text = "Usar Mão Esquerda no Item (two_handed)"
	_two_handed_check.visible = false
	_two_handed_check.toggled.connect(func(pressed: bool):
		if _updating_ui or _current_def == null:
			return
		_current_def.two_handed = pressed
	)
	vbox.add_child(_two_handed_check)

	vbox.add_child(HSeparator.new())

	# Controles de Posição do modificador selecionado
	_pos_hdr = Label.new()
	_pos_hdr.text = "Posição (X, Y, Z)"
	_pos_hdr.modulate = Color(1.0, 0.80, 0.35, 1.0)
	vbox.add_child(_pos_hdr)
	for axis in ["x", "y", "z"]:
		_pos_controls[axis] = _create_axis_row(vbox, axis.to_upper(), -0.35, 0.35, 0.005, _on_transform_ui_changed)

	vbox.add_child(HSeparator.new())

	# Controles de Rotação do modificador selecionado
	_rot_hdr = Label.new()
	_rot_hdr.text = "Rotação em Graus (X, Y, Z)"
	_rot_hdr.modulate = Color(0.35, 0.95, 0.72, 1.0)
	vbox.add_child(_rot_hdr)
	for axis in ["x", "y", "z"]:
		_rot_controls[axis] = _create_axis_row(vbox, axis.to_upper(), -180.0, 180.0, 1.0, _on_transform_ui_changed)

	_set_edit_target(EditTarget.ITEM_ONLY)

	vbox.add_child(HSeparator.new())

	# Botões de ação
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override(&"separation", 8)
	vbox.add_child(btn_row)

	var reset_btn := Button.new()
	reset_btn.text = "Zerar (0,0,0)"
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.pressed.connect(_on_reset_pressed)
	btn_row.add_child(reset_btn)

	var save_btn := Button.new()
	save_btn.text = "Salvar no .tres"
	save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_btn.pressed.connect(_on_save_pressed)
	btn_row.add_child(save_btn)

	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override(&"font_size", 12)
	_status_label.modulate = Color(0.75, 0.85, 0.95, 1.0)
	vbox.add_child(_status_label)


func _create_axis_row(parent: Control, label_text: String, min_v: float, max_v: float, step_v: float, cb: Callable) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(18.0, 0.0)
	row.add_child(lbl)

	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)

	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step_v
	spin.custom_minimum_size = Vector2(88.0, 0.0)
	row.add_child(spin)

	slider.value_changed.connect(func(v: float):
		if _updating_ui:
			return
		_updating_ui = true
		spin.value = v
		_updating_ui = false
		cb.call()
	)
	spin.value_changed.connect(func(v: float):
		if _updating_ui:
			return
		_updating_ui = true
		slider.value = v
		_updating_ui = false
		cb.call()
	)
	return {"slider": slider, "spin": spin}


func _apply_camera_mode(mode: int) -> void:
	_camera_mode = mode
	if mode == CameraMode.FIRST_PERSON:
		if _fp_camera != null:
			_fp_camera.current = true
	elif mode == CameraMode.HAND_CLOSEUP:
		_orbit_yaw = 0.55
		_orbit_pitch = -0.15
		_orbit_dist = 0.65
		_studio_camera.current = true
	elif mode == CameraMode.SIDE_PROFILE:
		_orbit_yaw = 1.57
		_orbit_pitch = -0.05
		_orbit_dist = 0.85
		_studio_camera.current = true


func _load_item_at(idx: int) -> void:
	if _item_paths.is_empty():
		return
	_current_idx = posmod(idx, _item_paths.size())
	if _item_select != null and _item_select.selected != _current_idx:
		_item_select.select(_current_idx)

	# Limpa item anterior da mão
	if _hand_holder != null and _hand_holder.is_holding_item():
		var old := _hand_holder.drop_current_item()
		if old != null and is_instance_valid(old.body):
			old.body.queue_free()
	if _current_item != null and is_instance_valid(_current_item.body):
		_current_item.body.queue_free()
	_current_item = null
	_current_def = null

	var scene_path := _item_paths[_current_idx]
	var packed := load(scene_path) as PackedScene
	if packed == null:
		_status_label.text = "Erro ao carregar: " + scene_path
		return

	var inst := packed.instantiate() as Node3D
	add_child(inst)
	var grabbable := inst.find_child("Grabbable3D", true, false) as Grabbable3D
	if grabbable == null:
		for c in inst.get_children():
			if c is Grabbable3D:
				grabbable = c as Grabbable3D
				break

	if grabbable == null or _hand_holder == null:
		_status_label.text = "Item sem Grabbable3D: " + scene_path.get_file()
		return

	_current_item = grabbable
	_current_def = grabbable.definition
	_hand_holder.grab_item(grabbable)
	_sync_ui_from_def()

	if _current_def != null:
		_status_label.text = "Editando: %s\n(%s)" % [_current_def.display_name, _current_def.resource_path]
	else:
		_status_label.text = "Aviso: este item não possui ItemDefinition (.tres) vinculado."


func _set_edit_target(target_id: int) -> void:
	_edit_target = target_id
	_mode_buttons[0].button_pressed = (_edit_target == EditTarget.ITEM_ONLY)
	_mode_buttons[1].button_pressed = (_edit_target == EditTarget.BOTH)
	if _mode_buttons.size() > 2:
		_mode_buttons[2].button_pressed = (_edit_target == EditTarget.LEFT_HAND)
	if _two_handed_check != null:
		_two_handed_check.visible = (_edit_target == EditTarget.LEFT_HAND)
	if _edit_target == EditTarget.ITEM_ONLY:
		_pos_hdr.text = "Posição — ITEM NO SOCKET (grip_position_offset)"
		_rot_hdr.text = "Rotação — ITEM NO SOCKET (grip_rotation_degrees)"
		_pos_hdr.modulate = Color(1.0, 0.80, 0.35, 1.0)
	elif _edit_target == EditTarget.BOTH:
		_pos_hdr.text = "Posição — MÃO + ITEM (both_position_offset)"
		_rot_hdr.text = "Rotação — MÃO + ITEM (both_rotation_degrees)"
		_pos_hdr.modulate = Color(0.95, 0.55, 1.0, 1.0)
	else:
		_pos_hdr.text = "Posição — MÃO ESQUERDA (left_hand_position_offset)"
		_rot_hdr.text = "Rotação — MÃO ESQUERDA (left_hand_rotation_degrees)"
		_pos_hdr.modulate = Color(0.35, 0.90, 1.0, 1.0)
	_sync_ui_from_def()


func _sync_ui_from_def() -> void:
	var pos := Vector3.ZERO
	var rot := Vector3.ZERO
	if _current_def != null:
		if _edit_target == EditTarget.ITEM_ONLY:
			pos = _current_def.grip_position_offset
			rot = _current_def.grip_rotation_degrees
		elif _edit_target == EditTarget.BOTH:
			pos = _current_def.both_position_offset
			rot = _current_def.both_rotation_degrees
		else:
			pos = _current_def.left_hand_position_offset
			rot = _current_def.left_hand_rotation_degrees

	_updating_ui = true
	if _two_handed_check != null:
		_two_handed_check.button_pressed = (_current_def != null and _current_def.two_handed)
	for axis in ["x", "y", "z"]:
		var pv: float = pos[axis]
		(_pos_controls[axis]["slider"] as HSlider).value = pv
		(_pos_controls[axis]["spin"] as SpinBox).value = pv
		var rv: float = rot[axis]
		(_rot_controls[axis]["slider"] as HSlider).value = rv
		(_rot_controls[axis]["spin"] as SpinBox).value = rv
	_updating_ui = false


func _on_transform_ui_changed() -> void:
	if _current_def == null:
		return
	var pos := Vector3(
		(_pos_controls["x"]["spin"] as SpinBox).value,
		(_pos_controls["y"]["spin"] as SpinBox).value,
		(_pos_controls["z"]["spin"] as SpinBox).value
	)
	var rot := Vector3(
		(_rot_controls["x"]["spin"] as SpinBox).value,
		(_rot_controls["y"]["spin"] as SpinBox).value,
		(_rot_controls["z"]["spin"] as SpinBox).value
	)
	if _edit_target == EditTarget.ITEM_ONLY:
		_current_def.grip_position_offset = pos
		_current_def.grip_rotation_degrees = rot
	elif _edit_target == EditTarget.BOTH:
		_current_def.both_position_offset = pos
		_current_def.both_rotation_degrees = rot
	else:
		_current_def.left_hand_position_offset = pos
		_current_def.left_hand_rotation_degrees = rot
		if not _current_def.two_handed and (pos != Vector3.ZERO or rot != Vector3.ZERO):
			_current_def.two_handed = true
			if _two_handed_check != null:
				_updating_ui = true
				_two_handed_check.button_pressed = true
				_updating_ui = false


func _on_reset_pressed() -> void:
	if _current_def == null:
		return
	if _edit_target == EditTarget.ITEM_ONLY:
		_current_def.grip_position_offset = Vector3.ZERO
		_current_def.grip_rotation_degrees = Vector3.ZERO
	elif _edit_target == EditTarget.BOTH:
		_current_def.both_position_offset = Vector3.ZERO
		_current_def.both_rotation_degrees = Vector3.ZERO
	else:
		_current_def.left_hand_position_offset = Vector3.ZERO
		_current_def.left_hand_rotation_degrees = Vector3.ZERO
	_sync_ui_from_def()
	_status_label.text = "Modificador atual zerado (clique em 'Salvar no .tres' para gravar)."


func _on_save_pressed() -> void:
	if _current_def == null or _current_def.resource_path.is_empty():
		_status_label.text = "Nenhum .tres válido para salvar."
		return
	var err := ResourceSaver.save(_current_def, _current_def.resource_path)
	if err == OK:
		_status_label.text = "Salvo com sucesso em:\n" + _current_def.resource_path
	else:
		_status_label.text = "Erro ao salvar (código %d)" % err
