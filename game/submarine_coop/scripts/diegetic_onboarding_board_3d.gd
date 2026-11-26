class_name DiegeticOnboardingBoard3D
extends Node3D
## Placa 3D diegética estilo Abissal-Industrial (aço rebitado, latão oxidado, luz âmbar engaiolada
## e tipografia stencil Label3D) com leitura passiva (read-only) do estado de Quest/Fornalha/Submarino.

const GROUP_ONBOARDING_BOARDS := &"diegetic_onboarding_boards"
const BOARD_ID_DOCK := &"dock_contract"
const BOARD_ID_AIRLOCK := &"airlock_eva"
const BOARD_ID_CABIN := &"cabin_ops"

const COL_STEEL_FRAME := Color(0.11, 0.13, 0.135, 1.0)
const COL_SLATE_FACE := Color(0.038, 0.045, 0.048, 1.0)
const COL_BRASS_TRIM := Color(0.46, 0.28, 0.12, 1.0)
const COL_AMBER_LAMP := Color(1.0, 0.64, 0.20, 1.0)
const COL_TEXT_HEADER := Color(0.98, 0.74, 0.30, 1.0)
const COL_TEXT_PENDING := Color(0.86, 0.85, 0.76, 1.0)
const COL_TEXT_DONE := Color(0.46, 0.92, 0.58, 1.0)
const COL_TEXT_WARN := Color(1.0, 0.38, 0.22, 1.0)
const COL_TEXT_MUTED := Color(0.62, 0.66, 0.60, 1.0)

@export var board_id: StringName = &"dock_contract"
@export var board_title: String = ""
@export var board_subtitle: String = ""
@export var board_rows: PackedStringArray = PackedStringArray()
@export var board_size: Vector2 = Vector2(1.70, 1.04)
@export var include_support_pylon: bool = false
@export var pylon_height: float = 2.2
@export var enable_amber_light: bool = true
@export var enable_interact_inspect: bool = true

var _header_label: Label3D
var _status_label: Label3D
var _row_labels: Array[Label3D] = []
var _row_base_texts: PackedStringArray = PackedStringArray()
var _lamp_light: OmniLight3D
var _lamp_bulb_mat: StandardMaterial3D
var _interactable: Interactable3D
var _inspect_sound: SpatialSoundEmitter3D
var _poll_timer: float = 0.0
var _flash_timer: float = 0.0
var _built: bool = false
var _last_inspect_msg: String = ""


func _ready() -> void:
	add_to_group(GROUP_ONBOARDING_BOARDS)
	_apply_preset_defaults_if_empty()
	if not _built:
		_build_plaque_geometry()
	_refresh_live_state()


func _process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)
		if _lamp_light != null:
			_lamp_light.light_energy = _base_light_energy() + _flash_timer * 2.2
		if _lamp_bulb_mat != null:
			_lamp_bulb_mat.emission_energy_multiplier = 2.2 + _flash_timer * 3.0

	_poll_timer += delta
	if _poll_timer >= 0.4:
		_poll_timer = 0.0
		_refresh_live_state()


func get_board_id() -> StringName:
	return board_id


func get_row_count() -> int:
	return _row_labels.size()


func get_row_text(idx: int) -> String:
	if idx < 0 or idx >= _row_labels.size():
		return ""
	return _row_labels[idx].text


func _base_light_energy() -> float:
	return 1.35 if board_size.x >= 1.2 else 0.85


func _apply_preset_defaults_if_empty() -> void:
	match board_id:
		BOARD_ID_DOCK:
			if board_title.is_empty():
				board_title = "PLACA 01 // DOCA — CONTRATO & BALCÃO"
			if board_subtitle.is_empty():
				board_subtitle = "PROTOCOLO DE PREPARO ANTES DE ZARPAR"
			if board_rows.is_empty():
				board_rows = PackedStringArray([
					"Aceitar contrato no Quadro ou Cap. Barbatana [E]",
					"Comprar Kits de Propulsor, Janela e Estação no Balcão",
					"Vender sucata no Funil e embarcar equipado no Sub",
				])
		BOARD_ID_AIRLOCK:
			if board_title.is_empty():
				board_title = "PLACA 02 // ESCOTILHA — PARTIDA & RISCO EVA"
			if board_subtitle.is_empty():
				board_subtitle = "EMBARQUE, OXIGÊNIO E RESGATE DE TRIPULAÇÃO"
			if board_rows.is_empty():
				board_rows = PackedStringArray([
					"Entrar no submarino pela escotilha do convés superior",
					"Vigiar O2 fora do casco (EVA) — retorne antes de zerar",
					"Reanimar colegas caídos [E] no Co-op (Sem morte permanente)",
				])
		BOARD_ID_CABIN:
			if board_title.is_empty():
				board_title = "PLACA 03 // CABINE — CHECKLIST DE OPERAÇÃO"
			if board_subtitle.is_empty():
				board_subtitle = "SEQUÊNCIA DE PARTIDA E NAVEGAÇÃO"
			if board_rows.is_empty():
				board_rows = PackedStringArray([
					"1. Carvão + Alavanca da Fornalha (Vapor)",
					"2. Válvula de Resfriamento antes do Vermelho",
					"3. Sonar, Leme e Propulsores ([R] gira c/ Chave)",
					"4. Cumprir Contrato & Entregar Troféu na Doca",
				])
		_:
			if board_title.is_empty():
				board_title = "QUADRO INDUSTRIAL ABISSAL"
			if board_subtitle.is_empty():
				board_subtitle = "BOLETIM OPERACIONAL"
			if board_rows.is_empty():
				board_rows = PackedStringArray(["Verificar status da expedição."])
	_row_base_texts = board_rows.duplicate()


func _build_plaque_geometry() -> void:
	_built = true
	var w: float = maxf(0.55, board_size.x)
	var h: float = maxf(0.42, board_size.y)
	var scale_factor: float = clampf(w / 1.70, 0.42, 1.25)

	var mat_steel: StandardMaterial3D = StandardMaterial3D.new()
	mat_steel.albedo_color = COL_STEEL_FRAME
	mat_steel.metallic = 0.58
	mat_steel.roughness = 0.72

	var mat_slate: StandardMaterial3D = StandardMaterial3D.new()
	mat_slate.albedo_color = COL_SLATE_FACE
	mat_slate.metallic = 0.18
	mat_slate.roughness = 0.90

	var mat_brass: StandardMaterial3D = StandardMaterial3D.new()
	mat_brass.albedo_color = COL_BRASS_TRIM
	mat_brass.metallic = 0.65
	mat_brass.roughness = 0.46

	_lamp_bulb_mat = StandardMaterial3D.new()
	_lamp_bulb_mat.albedo_color = COL_AMBER_LAMP
	_lamp_bulb_mat.emission_enabled = true
	_lamp_bulb_mat.emission = COL_AMBER_LAMP
	_lamp_bulb_mat.emission_energy_multiplier = 2.2

	var visual_root: Node3D = Node3D.new()
	visual_root.name = "PlaqueVisuals"
	add_child(visual_root)

	# Chapa traseira em aço rebitado + painel fosco interno
	_add_box_mesh(visual_root, "BackingPlate", Vector3(0.0, 0.0, 0.0), Vector3(w, h, 0.045), mat_steel)
	_add_box_mesh(visual_root, "SlateSurface", Vector3(0.0, 0.0, 0.022), Vector3(w - 0.08 * scale_factor, h - 0.08 * scale_factor, 0.015), mat_slate)

	# Moldura em latão oxidado (4 trilhos)
	var rail_t: float = 0.045 * scale_factor
	var rail_d: float = 0.062
	_add_box_mesh(visual_root, "FrameTop", Vector3(0.0, h * 0.5 - rail_t * 0.5, 0.012), Vector3(w + 0.02, rail_t, rail_d), mat_brass)
	_add_box_mesh(visual_root, "FrameBottom", Vector3(0.0, -h * 0.5 + rail_t * 0.5, 0.012), Vector3(w + 0.02, rail_t, rail_d), mat_brass)
	_add_box_mesh(visual_root, "FrameLeft", Vector3(-w * 0.5 + rail_t * 0.5, 0.0, 0.012), Vector3(rail_t, h, rail_d), mat_brass)
	_add_box_mesh(visual_root, "FrameRight", Vector3(w * 0.5 - rail_t * 0.5, 0.0, 0.012), Vector3(rail_t, h, rail_d), mat_brass)

	# Rebites nos 4 cantos + centro superior/inferior
	var rivet_off_x: float = w * 0.5 - rail_t * 0.65
	var rivet_off_y: float = h * 0.5 - rail_t * 0.65
	var rivet_coords: Array[Vector2] = [
		Vector2(-rivet_off_x, rivet_off_y),
		Vector2(rivet_off_x, rivet_off_y),
		Vector2(-rivet_off_x, -rivet_off_y),
		Vector2(rivet_off_x, -rivet_off_y),
		Vector2(0.0, -rivet_off_y),
	]
	for idx in range(rivet_coords.size()):
		var rv: Vector2 = rivet_coords[idx]
		var rivet: MeshInstance3D = MeshInstance3D.new()
		rivet.name = "Rivet_%d" % idx
		var cm: CylinderMesh = CylinderMesh.new()
		cm.top_radius = 0.018 * scale_factor
		cm.bottom_radius = 0.022 * scale_factor
		cm.height = 0.024
		cm.radial_segments = 10
		cm.material = mat_brass
		rivet.mesh = cm
		rivet.position = Vector3(rv.x, rv.y, 0.044)
		rivet.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		visual_root.add_child(rivet)

	# Luminária âmbar engaiolada no topo da placa
	var hood_y: float = h * 0.5 + 0.04 * scale_factor
	_add_box_mesh(visual_root, "LampArm", Vector3(0.0, hood_y, 0.07 * scale_factor), Vector3(0.24 * scale_factor, 0.03 * scale_factor, 0.16 * scale_factor), mat_steel)
	_add_box_mesh(visual_root, "LampHood", Vector3(0.0, hood_y - 0.02 * scale_factor, 0.13 * scale_factor), Vector3(0.22 * scale_factor, 0.025 * scale_factor, 0.10 * scale_factor), mat_brass)

	var bulb: MeshInstance3D = MeshInstance3D.new()
	bulb.name = "AmberBulb"
	var bulb_mesh: SphereMesh = SphereMesh.new()
	bulb_mesh.radius = 0.032 * scale_factor
	bulb_mesh.height = 0.064 * scale_factor
	bulb_mesh.radial_segments = 12
	bulb_mesh.rings = 8
	bulb_mesh.material = _lamp_bulb_mat
	bulb.mesh = bulb_mesh
	bulb.position = Vector3(0.0, hood_y - 0.055 * scale_factor, 0.13 * scale_factor)
	visual_root.add_child(bulb)

	# Barras da gaiola protetora ao redor da lâmpada
	for cage_x in [-0.05 * scale_factor, 0.05 * scale_factor]:
		_add_box_mesh(
			visual_root,
			"LampCageBar",
			Vector3(cage_x, hood_y - 0.055 * scale_factor, 0.155 * scale_factor),
			Vector3(0.012 * scale_factor, 0.07 * scale_factor, 0.012 * scale_factor),
			mat_steel
		)

	if enable_amber_light:
		_lamp_light = OmniLight3D.new()
		_lamp_light.name = "CagedAmberLight"
		_lamp_light.light_color = COL_AMBER_LAMP
		_lamp_light.light_energy = _base_light_energy()
		_lamp_light.omni_range = 4.2 if w >= 1.2 else 2.8
		_lamp_light.omni_attenuation = 1.45
		_lamp_light.shadow_enabled = false
		_lamp_light.position = Vector3(0.0, hood_y - 0.08 * scale_factor, 0.24 * scale_factor)
		visual_root.add_child(_lamp_light)

	# Coluna estrutural opcional para placas de beira de doca (ex.: Placa 02)
	if include_support_pylon:
		var p_h: float = maxf(0.8, pylon_height)
		_add_box_mesh(visual_root, "SupportPost", Vector3(0.0, -h * 0.5 - p_h * 0.5, -0.025), Vector3(0.14, p_h, 0.14), mat_steel)
		_add_box_mesh(visual_root, "SupportCollar", Vector3(0.0, -h * 0.5 - 0.06, -0.025), Vector3(0.24, 0.08, 0.24), mat_brass)
		_add_box_mesh(visual_root, "SupportBase", Vector3(0.0, -h * 0.5 - p_h, -0.025), Vector3(0.42, 0.08, 0.42), mat_brass)

	# Tipografia Stencil Label3D
	var text_z: float = 0.036
	var px_size: float = 0.0028 * scale_factor
	var wrap_w: float = (w - 0.18 * scale_factor) / maxf(px_size, 0.0005)

	_header_label = Label3D.new()
	_header_label.name = "HeaderLabel3D"
	_header_label.position = Vector3(0.0, h * 0.36, text_z)
	_header_label.pixel_size = px_size
	_header_label.font_size = 28
	_header_label.outline_size = 5
	_header_label.modulate = COL_TEXT_HEADER
	_header_label.text = board_title
	_header_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_header_label.width = wrap_w
	visual_root.add_child(_header_label)

	_status_label = Label3D.new()
	_status_label.name = "StatusLabel3D"
	_status_label.position = Vector3(0.0, h * 0.21, text_z)
	_status_label.pixel_size = px_size
	_status_label.font_size = 20
	_status_label.outline_size = 4
	_status_label.modulate = COL_TEXT_MUTED
	_status_label.text = board_subtitle
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.width = wrap_w
	visual_root.add_child(_status_label)

	_row_labels.clear()
	var count: int = _row_base_texts.size()
	var top_y: float = h * 0.05
	var bottom_y: float = -h * 0.34
	var step_y: float = (top_y - bottom_y) / float(maxi(1, count - 1)) if count > 1 else 0.0

	for i in range(count):
		var row_lbl: Label3D = Label3D.new()
		row_lbl.name = "ChecklistRow_%d" % i
		row_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		row_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row_lbl.position = Vector3(-w * 0.43, top_y - float(i) * step_y, text_z)
		row_lbl.pixel_size = px_size
		row_lbl.font_size = 21
		row_lbl.outline_size = 4
		row_lbl.modulate = COL_TEXT_PENDING
		row_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row_lbl.width = wrap_w * 0.96
		row_lbl.text = "[ ] %s" % _row_base_texts[i]
		visual_root.add_child(row_lbl)
		_row_labels.append(row_lbl)

	if enable_interact_inspect:
		_interact_setup(w, h)


func _interact_setup(w: float, h: float) -> void:
	_interactable = Interactable3D.new()
	_interactable.name = "InspectInteractable"
	_interactable.collision_layer = 16
	_interactable.collision_mask = 0
	_interactable.action_prompt = "Inspecionar %s" % ("Checklist da Cabine" if board_id == BOARD_ID_CABIN else "Placa da Doca")
	_interactable.hold_duration = 0.0
	_interactable.interaction_completed.connect(_on_inspect_interacted)
	add_child(_interactable)

	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(w * 0.95, h * 0.95, 0.44)
	shape.shape = box
	shape.position = Vector3(0.0, 0.0, 0.16)
	_interactable.add_child(shape)

	_inspect_sound = SpatialSoundEmitter3D.new()
	_inspect_sound.name = "InspectSound"
	_inspect_sound.preset_id = &"fuse_snap"
	_inspect_sound.base_volume_db = -8.0
	_inspect_sound.max_distance = 12.0
	add_child(_inspect_sound)


func _on_inspect_interacted(interactor: Node) -> void:
	_flash_timer = 0.45
	_refresh_live_state()
	if _inspect_sound != null and _inspect_sound.is_inside_tree():
		_inspect_sound.play_sfx()
	if interactor != null and not _last_inspect_msg.is_empty():
		var hud: Node = interactor.get_node_or_null("SubmarineHUD")
		if hud != null and hud.has_method(&"show_transient_notice"):
			hud.call(&"show_transient_notice", _last_inspect_msg, 2.8)


func _refresh_live_state() -> void:
	if not is_inside_tree() or _row_labels.is_empty():
		return

	var quest_mgr: Node = _first_in_group(&"quest_managers")
	var eco_mgr: Node = _first_in_group(&"economy_managers")
	var furnace: Node = _find_furnace()
	var assembler: GridCraftAssembler3D = _first_in_group(&"craft_grid_assemblers") as GridCraftAssembler3D

	match board_id:
		BOARD_ID_DOCK:
			_update_dock_board(quest_mgr, eco_mgr)
		BOARD_ID_AIRLOCK:
			_update_airlock_board(quest_mgr)
		BOARD_ID_CABIN:
			_update_cabin_board(quest_mgr, furnace, assembler)


func _update_dock_board(quest_mgr: Node, eco_mgr: Node) -> void:
	var quest_accepted: bool = false
	var quest_done: bool = false
	if quest_mgr != null:
		if quest_mgr.has_method(&"is_departure_unlocked"):
			quest_accepted = bool(quest_mgr.call(&"is_departure_unlocked"))
		if quest_mgr.has_method(&"is_next_station_unlocked"):
			quest_done = bool(quest_mgr.call(&"is_next_station_unlocked"))

	var credits: int = 30
	var shop_used: bool = false
	if eco_mgr != null:
		credits = int(eco_mgr.get(&"scrap_credits"))
		var w_lvl: int = int(eco_mgr.get(&"weapon_upgrade_level"))
		var h_lvl: int = int(eco_mgr.get(&"hull_upgrade_level"))
		shop_used = (credits != 30) or (w_lvl > 0) or (h_lvl > 0)

	var states: Array[bool] = [quest_accepted, shop_used, quest_accepted]
	for i in range(mini(_row_labels.size(), states.size())):
		_set_row_visual(i, states[i], false)

	if _status_label != null:
		if quest_done:
			_status_label.text = "CONTRATO CONCLUÍDO // CRÉDITOS: %d CR" % credits
			_status_label.modulate = COL_TEXT_DONE
		elif quest_accepted:
			_status_label.text = "SAÍDA LIBERADA // CRÉDITOS: %d CR" % credits
			_status_label.modulate = COL_TEXT_DONE
		else:
			_status_label.text = "AGUARDANDO CONTRATO // CRÉDITOS: %d CR" % credits
			_status_label.modulate = COL_TEXT_HEADER

	_last_inspect_msg = (
		"Doca: Contrato %s | %d CR disponíveis no Balcão"
		% ["ACEITO" if quest_accepted else "PENDENTE", credits]
	)


func _update_airlock_board(quest_mgr: Node) -> void:
	var departure_ok: bool = false
	if quest_mgr != null and quest_mgr.has_method(&"is_departure_unlocked"):
		departure_ok = bool(quest_mgr.call(&"is_departure_unlocked"))

	var is_coop: bool = bool(get_tree().root.get_meta(&"is_coop_session", false))
	if multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		is_coop = true

	var o2_pct: int = 100
	var in_water: bool = false
	var any_downed: bool = false
	for raw_v in get_tree().get_nodes_in_group(&"player_vitals"):
		var vitals: Node = raw_v as Node
		if vitals == null or not is_instance_valid(vitals):
			continue
		if vitals.is_multiplayer_authority():
			var cur_o2: Variant = vitals.get(&"current_oxygen")
			var max_o2: Variant = vitals.get(&"max_oxygen")
			if cur_o2 != null and max_o2 != null and float(max_o2) > 0.01:
				o2_pct = roundi((float(cur_o2) / float(max_o2)) * 100.0)
		if bool(vitals.get(&"is_downed")):
			any_downed = true

	for raw_p in get_tree().get_nodes_in_group(&"players"):
		var ch: ModularFPCharacter = raw_p as ModularFPCharacter
		if ch != null and ch.is_multiplayer_authority():
			in_water = ch.current_locomotion_mode != &"walk"
			break

	var row_flags: Array[bool] = [departure_ok and not in_water, o2_pct >= 65 and not in_water, is_coop and not any_downed]
	var row_warns: Array[bool] = [false, o2_pct < 35, any_downed]
	for i in range(mini(_row_labels.size(), row_flags.size())):
		_set_row_visual(i, row_flags[i], row_warns[i])

	if _status_label != null:
		if any_downed:
			_status_label.text = "ALERTA: COLEGA CAÍDO — REANIME COM [E]!"
			_status_label.modulate = COL_TEXT_WARN
		elif in_water:
			_status_label.text = "MODO EVA ATIVO // O2: %d%%" % o2_pct
			_status_label.modulate = COL_TEXT_WARN if o2_pct < 35 else COL_TEXT_HEADER
		else:
			_status_label.text = "MODO: %s // O2 RESERVA: %d%%" % ["CO-OP (SEM MORTE)" if is_coop else "SOLO", o2_pct]
			_status_label.modulate = COL_TEXT_DONE if departure_ok else COL_TEXT_MUTED

	_last_inspect_msg = "Escotilha: O2 %d%% | Modo %s" % [o2_pct, "Co-op (Reanimar [E])" if is_coop else "Solo"]


func _update_cabin_board(quest_mgr: Node, furnace: Node, assembler: GridCraftAssembler3D) -> void:
	var furnace_ok: bool = false
	var cooling_ok: bool = true
	var temp_pct: int = 25
	if furnace != null:
		var ignited: bool = bool(furnace.get(&"is_ignited"))
		var fuel: float = float(furnace.get(&"fuel_ratio"))
		var temp: float = float(furnace.get(&"temperature_ratio"))
		var overheat_th: float = float(furnace.get(&"overheat_threshold"))
		if overheat_th <= 0.01:
			overheat_th = 0.72
		furnace_ok = ignited and fuel > 0.05
		cooling_ok = temp < overheat_th
		temp_pct = roundi(temp * 100.0)

	var thrusters_ok: bool = true
	var thruster_count: int = 0
	if assembler != null:
		var mounted: Array[Node3D] = assembler.get_active_mounted_thrusters()
		thruster_count = mounted.size()
		thrusters_ok = thruster_count > 0

	var contract_ok: bool = false
	if quest_mgr != null:
		var q_state: int = int(quest_mgr.get(&"current_state"))
		var unlocked_next: bool = quest_mgr.has_method(&"is_next_station_unlocked") and bool(quest_mgr.call(&"is_next_station_unlocked"))
		contract_ok = unlocked_next or q_state >= 3

	var done_flags: Array[bool] = [furnace_ok, cooling_ok and furnace != null, thrusters_ok, contract_ok]
	var warn_flags: Array[bool] = [not furnace_ok and furnace != null, not cooling_ok, not thrusters_ok, false]
	for i in range(mini(_row_labels.size(), done_flags.size())):
		_set_row_visual(i, done_flags[i], warn_flags[i])

	if _status_label != null:
		if not cooling_ok:
			_status_label.text = "ALERTA CALDEIRA %d%% — ACIONE VÁLVULA!" % temp_pct
			_status_label.modulate = COL_TEXT_WARN
		elif contract_ok:
			_status_label.text = "TROFÉU PRONTO // RETORNE À DOCA!"
			_status_label.modulate = COL_TEXT_DONE
		else:
			_status_label.text = "CALDEIRA: %d%% // PROPULSORES: %d" % [temp_pct, thruster_count]
			_status_label.modulate = COL_TEXT_HEADER

	_last_inspect_msg = "Cabine: Caldeira %d%% | %d Propulsores ativos" % [temp_pct, thruster_count]


func _set_row_visual(idx: int, is_done: bool, is_warn: bool) -> void:
	if idx < 0 or idx >= _row_labels.size():
		return
	var lbl: Label3D = _row_labels[idx]
	var base: String = _row_base_texts[idx]
	if is_warn:
		lbl.text = "[!] %s" % base
		lbl.modulate = COL_TEXT_WARN
	elif is_done:
		lbl.text = "[X] %s" % base
		lbl.modulate = COL_TEXT_DONE
	else:
		lbl.text = "[ ] %s" % base
		lbl.modulate = COL_TEXT_PENDING


func _first_in_group(group_name: StringName) -> Node:
	if not is_inside_tree():
		return null
	var nodes: Array[Node] = get_tree().get_nodes_in_group(group_name)
	for n in nodes:
		if is_instance_valid(n):
			return n
	return null


func _find_furnace() -> Node:
	if not is_inside_tree():
		return null
	for raw_craft in get_tree().get_nodes_in_group(&"craft_bodies"):
		var craft: Node = raw_craft as Node
		if not is_instance_valid(craft):
			continue
		var found: Node = craft.find_child("StationFurnace", true, false)
		if found != null:
			return found
		for child in craft.find_children("*", "FurnaceBoilerController3D", true, false):
			return child
	return null


func _add_box_mesh(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi


static func ensure_cabin_board_mounted(tree: SceneTree) -> DiegeticOnboardingBoard3D:
	if tree == null or tree.root == null:
		return null

	var assembler: GridCraftAssembler3D = null
	for raw_a in tree.get_nodes_in_group(&"craft_grid_assemblers"):
		if raw_a is GridCraftAssembler3D and is_instance_valid(raw_a):
			assembler = raw_a as GridCraftAssembler3D
			break

	if assembler != null:
		var cb: Callable = Callable(DiegeticOnboardingBoard3D, &"_on_craft_grid_rebuilt").bind(assembler)
		if not assembler.grid_rebuilt.is_connected(cb):
			assembler.grid_rebuilt.connect(cb)
		return _mount_cabin_board_on_assembler(assembler)

	# Fallback caso cena legado não use GridCraftAssembler3D
	for raw_body in tree.get_nodes_in_group(&"craft_bodies"):
		var craft: Node3D = raw_body as Node3D
		if craft == null or not is_instance_valid(craft):
			continue
		var existing: DiegeticOnboardingBoard3D = craft.get_node_or_null("CabinOnboardingBoard3D") as DiegeticOnboardingBoard3D
		if existing != null:
			return existing
		var board: DiegeticOnboardingBoard3D = _create_cabin_board_instance()
		board.position = Vector3(0.82, 1.38, -3.55)
		board.rotation_degrees = Vector3(0.0, -78.0, 0.0)
		craft.add_child(board)
		return board

	return null


static func _on_craft_grid_rebuilt(_cell_count: int, _bounds: Vector3, assembler: GridCraftAssembler3D) -> void:
	if is_instance_valid(assembler):
		_mount_cabin_board_on_assembler(assembler)


static func _mount_cabin_board_on_assembler(assembler: GridCraftAssembler3D) -> DiegeticOnboardingBoard3D:
	if assembler == null or not is_instance_valid(assembler):
		return null

	var cockpit_cell: Node3D = null
	for coord_key in assembler.spawned_cells_by_coord.keys():
		var cell_obj: Variant = assembler.spawned_cells_by_coord[coord_key]
		if cell_obj is GridHullCell3D and is_instance_valid(cell_obj):
			var hull_cell: GridHullCell3D = cell_obj as GridHullCell3D
			if hull_cell.cell_id == &"bow_cockpit":
				cockpit_cell = hull_cell
				break

	if cockpit_cell == null:
		cockpit_cell = assembler.get_cell_node(Vector3i(0, 0, -2))

	var mount_parent: Node3D = cockpit_cell if cockpit_cell != null else (assembler.craft_body as Node3D)
	if mount_parent == null:
		return null

	var existing: DiegeticOnboardingBoard3D = mount_parent.get_node_or_null("CabinOnboardingBoard3D") as DiegeticOnboardingBoard3D
	if existing != null and is_instance_valid(existing):
		return existing

	var board: DiegeticOnboardingBoard3D = _create_cabin_board_instance()
	if cockpit_cell != null:
		board.position = Vector3(0.83, 1.38, 0.46)
		board.rotation_degrees = Vector3(0.0, -76.0, 0.0)
	else:
		board.position = Vector3(0.83, 1.38, -3.54)
		board.rotation_degrees = Vector3(0.0, -76.0, 0.0)
	mount_parent.add_child(board)
	return board


static func _create_cabin_board_instance() -> DiegeticOnboardingBoard3D:
	var board_script: GDScript = load("res://game/submarine_coop/scripts/diegetic_onboarding_board_3d.gd") as GDScript
	var board: DiegeticOnboardingBoard3D = board_script.new() as DiegeticOnboardingBoard3D
	board.name = "CabinOnboardingBoard3D"
	board.board_id = BOARD_ID_CABIN
	board.board_size = Vector2(0.82, 0.54)
	board.enable_amber_light = true
	board.enable_interact_inspect = true
	return board
