@tool
class_name FPIKAnimatorDock
extends VBoxContainer
## Painel inferior completo do FP IK Animator Studio no editor do Godot.
## Controla: Cena de Estudio, Timeline Dope Sheet, Auto-Key, Copy/Paste/Mirror Pose,
## Easing, Eventos, Equipar Itens, Blend Preview (Clip A <-> Clip B) e Preview 1a Pessoa PiP.

signal request_open_stage()
signal request_select_handle(handle_name: String)
signal request_filesystem_scan()

const DEFAULT_SAVE_DIR: String = "res://game/submarine_coop/data/fp_animations/"
const ITEMS_DIR: String = "res://game/submarine_coop/items/"

var stage: FPIKStage3D = null
var active_clip: FPIKAnimationClip = null
var active_clip_path: String = ""
var blend_clip_b: FPIKAnimationClip = null

var _is_playing: bool = false
var _playhead: float = 0.0
var _auto_key: bool = true
var _clipboard_pose: FPIKPoseState = null
var _updating_ui: bool = false

# Blend preview state
var _blend_preview_enabled: bool = false
var _blend_alpha: float = 0.0
var _blend_additive: bool = false
var _blend_mask: int = FPIKPoseState.MASK_ALL
var _blend_test_animating: bool = false

# UI controls
var _btn_play: Button = null
var _chk_loop: CheckBox = null
var _chk_autokey: CheckBox = null
var _spin_dur: SpinBox = null
var _spin_fps: SpinBox = null
var _opt_item: OptionButton = null
var _opt_easing: OptionButton = null
var _timeline: FPIKTimelineWidget = null
var _lbl_status: Label = null

var _spin_r_grip: HSlider = null
var _spin_l_grip: HSlider = null
var _opt_r_fpose: OptionButton = null
var _opt_l_fpose: OptionButton = null
var _spin_r_ik: HSlider = null
var _spin_l_ik: HSlider = null
var _spin_blend_in: SpinBox = null
var _spin_blend_out: SpinBox = null
var _chk_additive: CheckBox = null
var _edit_ev_name: LineEdit = null
var _edit_ev_payload: LineEdit = null
var _mask_checks: Dictionary = {}

# Blend preview UI
var _chk_blend_on: CheckBox = null
var _chk_blend_add: CheckBox = null
var _slider_blend: HSlider = null
var _lbl_clip_b: Label = null

# PiP Preview
var _pip_viewport: SubViewport = null
var _pip_cam: Camera3D = null

var _file_dialog: FileDialog = null
var _file_dialog_mode: String = "load" # load | save | load_b | bake
var _finger_edit_right: bool = true
var _finger_selected_group: int = 1 # 0=Thumb, 1=Index, 2=Middle, 3=Ring, 4=Little
var _slider_r_hand_close: HSlider = null
var _slider_l_hand_close: HSlider = null
var _bone_rows_container: VBoxContainer = null
var _bone_sliders: Dictionary = {} # StringName(bone_name) -> {bend: HSlider, splay: HSlider}
var _btn_finger_hand: Button = null
var _opt_finger_group: OptionButton = null


func _init() -> void:
	name = "FPIKAnimatorDock"
	custom_minimum_size = Vector2(0.0, 260.0)


func _ready() -> void:
	_build_ui()
	_create_new_clip()
	_scan_items_dropdown()


func set_stage(new_stage: FPIKStage3D) -> void:
	stage = new_stage
	_sync_pip_world()
	if stage != null and active_clip != null:
		_apply_current_playhead_to_stage()
	_set_status("Estúdio conectado: %s" % (stage.name if stage != null else "Nenhum (clique em Abrir Estúdio)"))


func _process(delta: float) -> void:
	if stage == null or not is_instance_valid(stage):
		return

	# Atualiza camera PiP para acompanhar PreviewCamera3D do estúdio
	if _pip_cam != null and stage.get_preview_camera() != null:
		_pip_cam.global_transform = stage.get_preview_camera().global_transform
		_pip_cam.fov = stage.get_preview_camera().fov

	if _blend_test_animating:
		_blend_alpha = minf(1.0, _blend_alpha + delta * 1.4)
		if _slider_blend != null:
			_slider_blend.value = _blend_alpha
		if _blend_alpha >= 1.0:
			_blend_test_animating = false
		_apply_current_playhead_to_stage()
		return

	if _is_playing and active_clip != null:
		var dur: float = maxf(active_clip.duration_sec, 0.1)
		_playhead += delta
		if _playhead >= dur:
			if active_clip.loop:
				_playhead = fposmod(_playhead, dur)
			else:
				_playhead = dur
				_is_playing = false
				if _btn_play != null:
					_btn_play.text = "▶ Play"
		if _timeline != null:
			_timeline.playhead_time = _playhead
		_apply_current_playhead_to_stage()
	elif _auto_key and not _blend_preview_enabled and stage.poll_handles_moved():
		_insert_keyframe_from_stage()


func _build_ui() -> void:
	# 1. Toolbar principal
	var bar := HFlowContainer.new()
	add_child(bar)

	var btn_stage := Button.new()
	btn_stage.text = "Abrir Estúdio FP IK"
	btn_stage.pressed.connect(func() -> void: request_open_stage.emit())
	bar.add_child(btn_stage)

	var btn_new := Button.new()
	btn_new.text = "Novo"
	btn_new.pressed.connect(_create_new_clip)
	bar.add_child(btn_new)

	var btn_load := Button.new()
	btn_load.text = "Abrir .tres"
	btn_load.pressed.connect(func() -> void: _open_file_dialog("load"))
	bar.add_child(btn_load)

	var btn_save := Button.new()
	btn_save.text = "Salvar .tres"
	btn_save.pressed.connect(func() -> void: _open_file_dialog("save"))
	bar.add_child(btn_save)

	var btn_bake := Button.new()
	btn_bake.text = "Bake .anim"
	btn_bake.pressed.connect(func() -> void: _open_file_dialog("bake"))
	bar.add_child(btn_bake)

	_btn_play = Button.new()
	_btn_play.text = "▶ Play"
	_btn_play.pressed.connect(_toggle_play)
	bar.add_child(_btn_play)

	_chk_loop = CheckBox.new()
	_chk_loop.text = "Loop"
	_chk_loop.toggled.connect(func(v: bool) -> void:
		if active_clip != null:
			active_clip.loop = v
	)
	bar.add_child(_chk_loop)

	var lbl_d := Label.new()
	lbl_d.text = "Dur(s):"
	bar.add_child(lbl_d)
	_spin_dur = SpinBox.new()
	_spin_dur.min_value = 0.1
	_spin_dur.max_value = 20.0
	_spin_dur.step = 0.05
	_spin_dur.value = 1.0
	_spin_dur.value_changed.connect(func(v: float) -> void:
		if active_clip != null and not _updating_ui:
			active_clip.duration_sec = v
			if _timeline != null:
				_timeline.queue_redraw()
	)
	bar.add_child(_spin_dur)

	var lbl_f := Label.new()
	lbl_f.text = "FPS:"
	bar.add_child(lbl_f)
	_spin_fps = SpinBox.new()
	_spin_fps.min_value = 12
	_spin_fps.max_value = 120
	_spin_fps.step = 1
	_spin_fps.value = 30
	_spin_fps.value_changed.connect(func(v: float) -> void:
		if active_clip != null and not _updating_ui:
			active_clip.fps = int(v)
	)
	bar.add_child(_spin_fps)

	_chk_autokey = CheckBox.new()
	_chk_autokey.text = "Auto-Key"
	_chk_autokey.button_pressed = true
	_chk_autokey.toggled.connect(func(v: bool) -> void: _auto_key = v)
	bar.add_child(_chk_autokey)

	var btn_key := Button.new()
	btn_key.text = "+ Key (K)"
	btn_key.pressed.connect(_insert_keyframe_from_stage)
	bar.add_child(btn_key)

	var btn_copy := Button.new()
	btn_copy.text = "Copiar Pose"
	btn_copy.pressed.connect(_copy_pose)
	bar.add_child(btn_copy)

	var btn_paste := Button.new()
	btn_paste.text = "Colar"
	btn_paste.pressed.connect(_paste_pose)
	bar.add_child(btn_paste)

	var btn_mirror := Button.new()
	btn_mirror.text = "Espelhar L↔R"
	btn_mirror.pressed.connect(_mirror_pose)
	bar.add_child(btn_mirror)

	var btn_reset := Button.new()
	btn_reset.text = "Reset"
	btn_reset.pressed.connect(_reset_pose)
	bar.add_child(btn_reset)

	_opt_item = OptionButton.new()
	_opt_item.item_selected.connect(_on_item_selected)
	bar.add_child(_opt_item)

	# 2. Split principal: Timeline + Inspector/Blend/PiP
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)

	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_stretch_ratio = 2.0
	split.add_child(left_col)

	_timeline = FPIKTimelineWidget.new()
	_timeline.time_scrubbed.connect(_on_timeline_scrubbed)
	_timeline.keyframe_selected.connect(_on_keyframe_selected)
	_timeline.keyframe_delete_requested.connect(_on_keyframe_delete_requested)
	left_col.add_child(_timeline)

	# Barra de easing + eventos abaixo da timeline
	var ev_bar := HBoxContainer.new()
	left_col.add_child(ev_bar)

	var lbl_e := Label.new()
	lbl_e.text = "Easing:"
	ev_bar.add_child(lbl_e)

	_opt_easing = OptionButton.new()
	for ename: String in ["Linear", "Ease In", "Ease Out", "Ease In-Out", "Back Out", "Bounce Out", "Step"]:
		_opt_easing.add_item(ename)
	_opt_easing.selected = FPIKAnimationClip.EasingType.EASE_IN_OUT
	_opt_easing.item_selected.connect(_on_easing_changed)
	ev_bar.add_child(_opt_easing)

	_edit_ev_name = LineEdit.new()
	_edit_ev_name.placeholder_text = "Evento (ex: hit_frame)"
	_edit_ev_name.custom_minimum_size = Vector2(150.0, 0.0)
	ev_bar.add_child(_edit_ev_name)

	_edit_ev_payload = LineEdit.new()
	_edit_ev_payload.placeholder_text = "Payload (opcional)"
	_edit_ev_payload.custom_minimum_size = Vector2(120.0, 0.0)
	ev_bar.add_child(_edit_ev_payload)

	var btn_add_ev := Button.new()
	btn_add_ev.text = "+ Evento"
	btn_add_ev.pressed.connect(_on_add_event_pressed)
	ev_bar.add_child(btn_add_ev)

	_lbl_status = Label.new()
	_lbl_status.text = "Pronto."
	_lbl_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ev_bar.add_child(_lbl_status)

	# 3. Abas da direita: Pose/Dedos | Blend Preview | Preview 1ª Pessoa (PiP)
	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(340.0, 0.0)
	split.add_child(tabs)

	tabs.add_child(_build_pose_tab())
	tabs.add_child(_build_fingers_tab())
	tabs.add_child(_build_blend_tab())
	tabs.add_child(_build_pip_tab())

	# FileDialog
	_file_dialog = FileDialog.new()
	_file_dialog.access = FileDialog.ACCESS_RESOURCES
	_file_dialog.filters = PackedStringArray(["*.tres ; FPIKAnimationClip"])
	_file_dialog.file_selected.connect(_on_file_selected)
	add_child(_file_dialog)


func _build_pose_tab() -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "Pose & Dedos"
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vb)

	# Botoes de selecao rapida dos alvos IK no viewport 3D
	var sel_row := HFlowContainer.new()
	vb.add_child(sel_row)
	for pair in [["Mão Dir", "RightHandTarget"], ["Mão Esq", "LeftHandTarget"], ["Cotovelo Dir", "RightElbowPole"], ["Cotovelo Esq", "LeftElbowPole"]]:
		var b := Button.new()
		b.text = "Sel. " + String(pair[0])
		var target_name: String = String(pair[1])
		b.pressed.connect(func() -> void: request_select_handle.emit(target_name))
		sel_row.add_child(b)

	_spin_r_grip = _add_slider_row(vb, "Grip Dir:", 0.0, 1.0, 0.05, func(v: float) -> void:
		if _updating_ui or stage == null:
			return
		stage.right_finger_pose = 0
		stage.right_grip = v
		_sync_finger_sliders_from_stage()
		if _auto_key:
			_insert_keyframe_from_stage()
	)
	_spin_l_grip = _add_slider_row(vb, "Grip Esq:", 0.0, 1.0, 0.05, func(v: float) -> void:
		if _updating_ui or stage == null:
			return
		stage.left_finger_pose = 0
		stage.left_grip = v
		_sync_finger_sliders_from_stage()
		if _auto_key:
			_insert_keyframe_from_stage()
	)

	var f_row := HBoxContainer.new()
	vb.add_child(f_row)
	_opt_r_fpose = _make_finger_pose_dropdown()
	_opt_r_fpose.item_selected.connect(func(idx: int) -> void:
		if stage != null:
			stage.right_finger_pose = idx
			if _auto_key:
				_insert_keyframe_from_stage()
	)
	f_row.add_child(_opt_r_fpose)

	_opt_l_fpose = _make_finger_pose_dropdown()
	_opt_l_fpose.item_selected.connect(func(idx: int) -> void:
		if stage != null:
			stage.left_finger_pose = idx
			if _auto_key:
				_insert_keyframe_from_stage()
	)
	f_row.add_child(_opt_l_fpose)

	_spin_r_ik = _add_slider_row(vb, "IK Dir:", 0.0, 1.0, 0.05, func(v: float) -> void:
		if stage != null:
			stage.right_ik_weight = v
	)
	_spin_r_ik.value = 1.0
	_spin_l_ik = _add_slider_row(vb, "IK Esq:", 0.0, 1.0, 0.05, func(v: float) -> void:
		if stage != null:
			stage.left_ik_weight = v
	)
	_spin_l_ik.value = 1.0

	# Blend In/Out + Additive + Masks
	var b_row := HBoxContainer.new()
	vb.add_child(b_row)
	var lb_in := Label.new()
	lb_in.text = "BlendIn:"
	b_row.add_child(lb_in)
	_spin_blend_in = SpinBox.new()
	_spin_blend_in.max_value = 2.0
	_spin_blend_in.step = 0.02
	_spin_blend_in.value = 0.14
	_spin_blend_in.value_changed.connect(func(v: float) -> void:
		if active_clip != null:
			active_clip.default_blend_in = v
			if _timeline != null:
				_timeline.queue_redraw()
	)
	b_row.add_child(_spin_blend_in)

	var lb_out := Label.new()
	lb_out.text = "Out:"
	b_row.add_child(lb_out)
	_spin_blend_out = SpinBox.new()
	_spin_blend_out.max_value = 2.0
	_spin_blend_out.step = 0.02
	_spin_blend_out.value = 0.16
	_spin_blend_out.value_changed.connect(func(v: float) -> void:
		if active_clip != null:
			active_clip.default_blend_out = v
			if _timeline != null:
				_timeline.queue_redraw()
	)
	b_row.add_child(_spin_blend_out)

	_chk_additive = CheckBox.new()
	_chk_additive.text = "Aditivo"
	_chk_additive.toggled.connect(func(v: bool) -> void:
		if active_clip != null:
			active_clip.is_additive = v
	)
	b_row.add_child(_chk_additive)

	var mask_flow := HFlowContainer.new()
	vb.add_child(mask_flow)
	var mask_defs := [
		["Braço Dir", FPIKPoseState.MASK_RIGHT_ARM],
		["Braço Esq", FPIKPoseState.MASK_LEFT_ARM],
		["Dedos Dir", FPIKPoseState.MASK_RIGHT_FINGERS],
		["Dedos Esq", FPIKPoseState.MASK_LEFT_FINGERS],
		["Item", FPIKPoseState.MASK_ITEM],
		["Câmera", FPIKPoseState.MASK_CAMERA],
	]
	for md in mask_defs:
		var cb := CheckBox.new()
		cb.text = String(md[0])
		cb.button_pressed = true
		var bit: int = int(md[1])
		cb.toggled.connect(func(on: bool) -> void:
			if active_clip != null:
				if on:
					active_clip.limb_mask |= bit
				else:
					active_clip.limb_mask &= ~bit
		)
		_mask_checks[bit] = cb
		mask_flow.add_child(cb)

	return scroll


func _build_fingers_tab() -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "Rig Dedos (L/R)"
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vb)

	# 2 Sliders Mestres com Constraints: Abrir (-0.35) <-> Fechar (+1.0)
	var hdr_master := Label.new()
	hdr_master.text = "Abrir ↔ Fechar Mãos (com Constraints Anatômicas):"
	vb.add_child(hdr_master)

	_slider_r_hand_close = _add_slider_row(vb, "Mão Dir:", -0.35, 1.0, 0.02, func(v: float) -> void:
		if _updating_ui or stage == null:
			return
		stage.right_finger_pose = 0
		stage.set_hand_close(true, v)
		if _auto_key:
			_insert_keyframe_from_stage()
	)
	_slider_r_hand_close.tooltip_text = "-0.35 = Mão Bem Aberta (em leque) | 0.0 = Relaxada | 1.0 = Punho Fechado"

	_slider_l_hand_close = _add_slider_row(vb, "Mão Esq:", -0.35, 1.0, 0.02, func(v: float) -> void:
		if _updating_ui or stage == null:
			return
		stage.left_finger_pose = 0
		stage.set_hand_close(false, v)
		if _auto_key:
			_insert_keyframe_from_stage()
	)
	_slider_l_hand_close.tooltip_text = "-0.35 = Mão Bem Aberta (em leque) | 0.0 = Relaxada | 1.0 = Punho Fechado"

	var sep := HSeparator.new()
	vb.add_child(sep)

	# Rig Individual por Bone (30 ossos FK com constraints)
	var top_row := HFlowContainer.new()
	vb.add_child(top_row)
	_btn_finger_hand = Button.new()
	_btn_finger_hand.text = "Mão: Direita"
	_btn_finger_hand.pressed.connect(func() -> void:
		_finger_edit_right = not _finger_edit_right
		_btn_finger_hand.text = "Mão: Direita" if _finger_edit_right else "Mão: Esquerda"
		_rebuild_finger_bone_rows()
	)
	top_row.add_child(_btn_finger_hand)

	_opt_finger_group = OptionButton.new()
	for g_name: String in ["Polegar", "Indicador", "Médio", "Anelar", "Mindinho"]:
		_opt_finger_group.add_item(g_name)
	_opt_finger_group.selected = _finger_selected_group
	_opt_finger_group.item_selected.connect(func(idx: int) -> void:
		_finger_selected_group = idx
		_rebuild_finger_bone_rows()
	)
	top_row.add_child(_opt_finger_group)

	var btn_reset_bones := Button.new()
	btn_reset_bones.text = "Zerar Ossos"
	btn_reset_bones.pressed.connect(func() -> void:
		if stage != null:
			stage.reset_finger_bone_offsets("Right" if _finger_edit_right else "Left")
			_sync_finger_sliders_from_stage()
			if _auto_key:
				_insert_keyframe_from_stage()
	)
	top_row.add_child(btn_reset_bones)

	_bone_rows_container = VBoxContainer.new()
	_bone_rows_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(_bone_rows_container)
	_rebuild_finger_bone_rows()

	return scroll


func _get_bones_for_group(is_right: bool, group_idx: int) -> Array[StringName]:
	var side: String = "Right" if is_right else "Left"
	var sufs: PackedStringArray
	match group_idx:
		0: sufs = PackedStringArray(["ThumbMetacarpal", "ThumbProximal", "ThumbDistal"])
		1: sufs = PackedStringArray(["IndexProximal", "IndexIntermediate", "IndexDistal"])
		2: sufs = PackedStringArray(["MiddleProximal", "MiddleIntermediate", "MiddleDistal"])
		3: sufs = PackedStringArray(["RingProximal", "RingIntermediate", "RingDistal"])
		_: sufs = PackedStringArray(["LittleProximal", "LittleIntermediate", "LittleDistal"])
	var out: Array[StringName] = []
	for s: String in sufs:
		out.append(StringName(side + s))
	return out


func _rebuild_finger_bone_rows() -> void:
	if _bone_rows_container == null:
		return
	for c in _bone_rows_container.get_children():
		c.queue_free()
	_bone_sliders.clear()

	var bones: Array[StringName] = _get_bones_for_group(_finger_edit_right, _finger_selected_group)
	for bname in bones:
		var lim: Dictionary = UpperBodyIKModifier3D.get_bone_constraints_deg(bname)
		var mn: Vector3 = lim["min"] as Vector3
		var mx: Vector3 = lim["max"] as Vector3

		var row := HBoxContainer.new()
		_bone_rows_container.add_child(row)

		var short_lbl: String = String(bname).replace("Right", "").replace("Left", "")
		var btn_sel := Button.new()
		btn_sel.text = short_lbl
		btn_sel.tooltip_text = "Selecionar controle 3D do osso %s (rotacione com E no viewport)" % String(bname)
		btn_sel.custom_minimum_size = Vector2(118.0, 0.0)
		var sel_bn: String = String(bname)
		btn_sel.pressed.connect(func() -> void: request_select_handle.emit(sel_bn))
		row.add_child(btn_sel)

		var sb := HSlider.new()
		sb.min_value = mn.x
		sb.max_value = mx.x
		sb.step = 1.0
		sb.value = 0.0
		sb.tooltip_text = "Dobrar (Bend): %.0f° a %.0f°" % [mn.x, mx.x]
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bn_ref: StringName = bname
		sb.value_changed.connect(func(v: float) -> void:
			if _updating_ui or stage == null:
				return
			var cur: Vector3 = stage.finger_bone_offsets_deg.get(bn_ref, Vector3.ZERO) as Vector3
			stage.set_finger_bone_offset(bn_ref, Vector3(v, cur.y, cur.z))
			if _auto_key:
				_insert_keyframe_from_stage()
		)
		row.add_child(sb)

		var ss := HSlider.new()
		ss.min_value = mn.z
		ss.max_value = mx.z
		ss.step = 1.0
		ss.value = 0.0
		ss.tooltip_text = "Lateral (Splay): %.0f° a %.0f°" % [mn.z, mx.z]
		ss.custom_minimum_size = Vector2(68.0, 0.0)
		ss.value_changed.connect(func(v: float) -> void:
			if _updating_ui or stage == null:
				return
			var cur: Vector3 = stage.finger_bone_offsets_deg.get(bn_ref, Vector3.ZERO) as Vector3
			stage.set_finger_bone_offset(bn_ref, Vector3(cur.x, cur.y, v))
			if _auto_key:
				_insert_keyframe_from_stage()
		)
		row.add_child(ss)

		_bone_sliders[bname] = {"bend": sb, "splay": ss}

	_sync_finger_sliders_from_stage()


func _sync_finger_sliders_from_stage() -> void:
	if stage == null:
		return
	_updating_ui = true
	if _slider_r_hand_close != null:
		_slider_r_hand_close.set_value_no_signal(stage.right_hand_close)
	if _slider_l_hand_close != null:
		_slider_l_hand_close.set_value_no_signal(stage.left_hand_close)
	for raw_bn in _bone_sliders.keys():
		var bname: StringName = raw_bn as StringName
		var pair: Dictionary = _bone_sliders[bname] as Dictionary
		var off: Vector3 = stage.finger_bone_offsets_deg.get(bname, Vector3.ZERO) as Vector3
		var sb: HSlider = pair.get("bend", null) as HSlider
		var ss: HSlider = pair.get("splay", null) as HSlider
		if sb != null:
			sb.set_value_no_signal(off.x)
		if ss != null:
			ss.set_value_no_signal(off.z)
	_updating_ui = false


func _build_blend_tab() -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.name = "Blend Preview"

	_chk_blend_on = CheckBox.new()
	_chk_blend_on.text = "Ativar Preview de Blend (Clipe A ↔ Clipe B)"
	_chk_blend_on.toggled.connect(func(v: bool) -> void:
		_blend_preview_enabled = v
		_apply_current_playhead_to_stage()
	)
	vb.add_child(_chk_blend_on)

	var row_b := HBoxContainer.new()
	vb.add_child(row_b)
	var btn_load_b := Button.new()
	btn_load_b.text = "Escolher Clipe B (.tres)"
	btn_load_b.pressed.connect(func() -> void: _open_file_dialog("load_b"))
	row_b.add_child(btn_load_b)

	_lbl_clip_b = Label.new()
	_lbl_clip_b.text = "(Nenhum)"
	row_b.add_child(_lbl_clip_b)

	_chk_blend_add = CheckBox.new()
	_chk_blend_add.text = "Modo Aditivo no Preview"
	_chk_blend_add.toggled.connect(func(v: bool) -> void:
		_blend_additive = v
		_apply_current_playhead_to_stage()
	)
	vb.add_child(_chk_blend_add)

	_slider_blend = _add_slider_row(vb, "Blend A→B:", 0.0, 1.0, 0.01, func(v: float) -> void:
		_blend_alpha = v
		_apply_current_playhead_to_stage()
	)

	var btn_test := Button.new()
	btn_test.text = "▶ Testar Transição 0% → 100%"
	btn_test.pressed.connect(func() -> void:
		_blend_preview_enabled = true
		_chk_blend_on.button_pressed = true
		_blend_alpha = 0.0
		_blend_test_animating = true
	)
	vb.add_child(btn_test)

	return vb


func _build_pip_tab() -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.name = "1ª Pessoa (PiP)"

	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	svc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(svc)

	_pip_viewport = SubViewport.new()
	_pip_viewport.size = Vector2i(320, 180)
	_pip_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(_pip_viewport)

	_pip_cam = Camera3D.new()
	_pip_cam.cull_mask = 1048573
	_pip_cam.fov = 75.0
	_pip_cam.near = 0.04
	_pip_viewport.add_child(_pip_cam)

	return vb


func _sync_pip_world() -> void:
	if _pip_viewport != null and stage != null and stage.is_inside_tree():
		_pip_viewport.world_3d = stage.get_world_3d()


func _add_slider_row(parent: Control, label_text: String, min_v: float, max_v: float, step_v: float, cb: Callable) -> HSlider:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(78.0, 0.0)
	row.add_child(lbl)
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step_v
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(cb)
	row.add_child(s)
	return s


func _make_finger_pose_dropdown() -> OptionButton:
	var ob := OptionButton.new()
	for p_name: String in ["Grip Padrão", "Acenar", "Joinha", "Apontar", "Continência", "Paz", "Rock"]:
		ob.add_item(p_name)
	return ob


func _scan_items_dropdown() -> void:
	if _opt_item == null:
		return
	_opt_item.clear()
	_opt_item.add_item("Sem Item na Mão")
	_opt_item.set_item_metadata(0, "")
	var dir: DirAccess = DirAccess.open(ITEMS_DIR)
	if dir == null:
		return
	var idx: int = 1
	for f: String in dir.get_files():
		if f.ends_with(".tscn"):
			_opt_item.add_item(f.get_basename())
			_opt_item.set_item_metadata(idx, ITEMS_DIR + f)
			idx += 1


func _on_item_selected(idx: int) -> void:
	if stage == null:
		return
	var path: String = String(_opt_item.get_item_metadata(idx))
	if path.is_empty():
		stage.clear_preview_item()
	else:
		stage.equip_preview_item(path)


func _create_new_clip() -> void:
	active_clip = FPIKAnimationClip.new()
	active_clip.clip_name = "nova_anim_fp"
	active_clip.duration_sec = 1.0
	active_clip.insert_or_update_keyframe(0.0, FPIKPoseState.create_default_idle())
	active_clip_path = ""
	_playhead = 0.0
	_sync_clip_to_ui()
	_apply_current_playhead_to_stage()


func _sync_clip_to_ui() -> void:
	if active_clip == null:
		return
	_updating_ui = true
	if _timeline != null:
		_timeline.clip = active_clip
		_timeline.playhead_time = _playhead
	if _chk_loop != null:
		_chk_loop.button_pressed = active_clip.loop
	if _spin_dur != null:
		_spin_dur.value = active_clip.duration_sec
	if _spin_fps != null:
		_spin_fps.value = active_clip.fps
	if _spin_blend_in != null:
		_spin_blend_in.value = active_clip.default_blend_in
	if _spin_blend_out != null:
		_spin_blend_out.value = active_clip.default_blend_out
	if _chk_additive != null:
		_chk_additive.button_pressed = active_clip.is_additive
	for bit in _mask_checks.keys():
		var cb: CheckBox = _mask_checks[bit] as CheckBox
		if cb != null:
			cb.button_pressed = (active_clip.limb_mask & int(bit)) != 0
	_updating_ui = false


func _toggle_play() -> void:
	_is_playing = not _is_playing
	if _is_playing and active_clip != null and _playhead >= active_clip.duration_sec - 0.01:
		_playhead = 0.0
	if _btn_play != null:
		_btn_play.text = "⏸ Pause" if _is_playing else "▶ Play"


func _on_timeline_scrubbed(new_time: float) -> void:
	_playhead = new_time
	_apply_current_playhead_to_stage()


func _on_keyframe_selected(idx: int) -> void:
	if active_clip == null or idx < 0 or idx >= active_clip.keyframes.size():
		return
	if _opt_easing != null:
		_opt_easing.selected = int(active_clip.keyframes[idx].get("easing", FPIKAnimationClip.EasingType.EASE_IN_OUT))


func _on_keyframe_delete_requested(idx: int) -> void:
	if active_clip == null:
		return
	active_clip.remove_keyframe_index(idx)
	if _timeline != null:
		_timeline.queue_redraw()
	_apply_current_playhead_to_stage()


func _on_easing_changed(idx: int) -> void:
	if active_clip == null or _timeline == null:
		return
	var ki: int = _timeline.selected_key_idx
	if ki >= 0 and ki < active_clip.keyframes.size():
		active_clip.keyframes[ki]["easing"] = idx


func _on_add_event_pressed() -> void:
	if active_clip == null or _edit_ev_name == null:
		return
	var ename: String = _edit_ev_name.text.strip_edges()
	if ename.is_empty():
		ename = "hit_frame"
	active_clip.add_event(_playhead, StringName(ename), _edit_ev_payload.text if _edit_ev_payload != null else "")
	if _timeline != null:
		_timeline.queue_redraw()
	_set_status("Evento '%s' adicionado em %.2fs" % [ename, _playhead])


func _insert_keyframe_from_stage() -> void:
	if active_clip == null or stage == null:
		return
	var pose: FPIKPoseState = stage.capture_pose()
	var easing: int = _opt_easing.selected if _opt_easing != null else FPIKAnimationClip.EasingType.EASE_IN_OUT
	var idx: int = active_clip.insert_or_update_keyframe(_playhead, pose, easing)
	if _timeline != null:
		_timeline.selected_key_idx = idx
		_timeline.queue_redraw()
	_set_status("Keyframe gravado em %.2fs (%d keys)" % [_playhead, active_clip.keyframes.size()])


func _copy_pose() -> void:
	if stage != null:
		_clipboard_pose = stage.capture_pose()
		_set_status("Pose copiada.")


func _paste_pose() -> void:
	if stage != null and _clipboard_pose != null:
		stage.apply_pose(_clipboard_pose)
		if _auto_key:
			_insert_keyframe_from_stage()
		_set_status("Pose colada.")


func _mirror_pose() -> void:
	if stage != null:
		var m: FPIKPoseState = stage.capture_pose().mirrored()
		stage.apply_pose(m)
		if _auto_key:
			_insert_keyframe_from_stage()
		_set_status("Pose espelhada (L ↔ R).")


func _reset_pose() -> void:
	if stage != null:
		stage.apply_pose(FPIKPoseState.create_default_idle())
		if _auto_key:
			_insert_keyframe_from_stage()
		_set_status("Pose resetada para Idle.")


func _apply_current_playhead_to_stage() -> void:
	if stage == null or active_clip == null:
		return
	var pose: FPIKPoseState
	if _blend_preview_enabled and blend_clip_b != null:
		pose = FPIKBlendMixer.preview_blend_pair(
			active_clip, _playhead,
			blend_clip_b, fposmod(_playhead, maxf(blend_clip_b.duration_sec, 0.05)),
			_blend_alpha, _blend_additive, active_clip.limb_mask
		)
	else:
		pose = active_clip.sample(_playhead)
	stage.apply_pose(pose)
	_updating_ui = true
	if _spin_r_grip != null:
		_spin_r_grip.set_value_no_signal(pose.right_grip)
	if _spin_l_grip != null:
		_spin_l_grip.set_value_no_signal(pose.left_grip)
	if _opt_r_fpose != null:
		_opt_r_fpose.selected = clampi(pose.right_finger_pose, 0, 6)
	if _opt_l_fpose != null:
		_opt_l_fpose.selected = clampi(pose.left_finger_pose, 0, 6)
	_updating_ui = false
	_sync_finger_sliders_from_stage()


func _open_file_dialog(mode: String) -> void:
	_file_dialog_mode = mode
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DEFAULT_SAVE_DIR))
	_file_dialog.current_dir = DEFAULT_SAVE_DIR
	if mode == "save":
		_file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		_file_dialog.filters = PackedStringArray(["*.tres ; FPIKAnimationClip"])
		_file_dialog.title = "Salvar FPIKAnimationClip (.tres)"
		_file_dialog.current_file = (active_clip.clip_name if active_clip != null else "anim_fp") + ".tres"
	elif mode == "bake":
		_file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		_file_dialog.filters = PackedStringArray(["*.res ; Godot Animation (Baked)", "*.anim ; Godot Animation"])
		_file_dialog.title = "Fazer Bake para Animation padrão do Godot"
		_file_dialog.current_file = (active_clip.clip_name if active_clip != null else "anim_fp") + "_baked.res"
	else:
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.filters = PackedStringArray(["*.tres ; FPIKAnimationClip"])
		_file_dialog.title = "Abrir FPIKAnimationClip (.tres)"
	_file_dialog.popup_centered(Vector2i(680, 440))


func _on_file_selected(path: String) -> void:
	if _file_dialog_mode == "bake":
		if stage == null or active_clip == null:
			_set_status("Abra o Estúdio FP IK antes de fazer Bake.")
			return
		var baked: Animation = stage.bake_clip_to_animation(active_clip)
		if baked != null and ResourceSaver.save(baked, path) == OK:
			request_filesystem_scan.emit()
			_set_status("Bake concluído (%d tracks): %s" % [baked.get_track_count(), path.get_file()])
		else:
			_set_status("Erro ao salvar Bake.")
		return
	if _file_dialog_mode == "save":
		if active_clip == null:
			return
		active_clip.clip_name = path.get_file().get_basename()
		var err: Error = ResourceSaver.save(active_clip, path)
		if err == OK:
			active_clip_path = path
			request_filesystem_scan.emit()
			_set_status("Salvo: %s" % path.get_file())
		else:
			_set_status("Erro ao salvar (%d)" % err)
	elif _file_dialog_mode == "load":
		var loaded: FPIKAnimationClip = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as FPIKAnimationClip
		if loaded != null:
			active_clip = loaded
			active_clip_path = path
			_playhead = 0.0
			_sync_clip_to_ui()
			_apply_current_playhead_to_stage()
			_set_status("Carregado: %s" % path.get_file())
	elif _file_dialog_mode == "load_b":
		var loaded_b: FPIKAnimationClip = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as FPIKAnimationClip
		if loaded_b != null:
			blend_clip_b = loaded_b
			if _lbl_clip_b != null:
				_lbl_clip_b.text = path.get_file()
			_apply_current_playhead_to_stage()


func _set_status(msg: String) -> void:
	if _lbl_status != null:
		_lbl_status.text = msg
