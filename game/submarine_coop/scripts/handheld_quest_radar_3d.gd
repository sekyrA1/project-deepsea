class_name HandheldQuestRadar3D
extends Node3D
## Controlador do item portátil Radar de Missão.
## Lê o estado atual da quest em SectorQuestManager e aponta a seta 3D + HUD do aparelho
## para o alvo da tarefa atual (NPC da Estação, Boss, Troféu caído ou Entrega), além de exibir blips do SonarScanner3D.

@export var grabbable: Grabbable3D
@export var scanner: SonarScanner3D
@export var screen_disc: Node3D
@export var quest_arrow_pivot: Node3D
@export var sweep_pivot: Node3D
@export var blips_container: Node3D
@export var task_header_label: Label3D
@export var task_dir_label: Label3D
@export var sonar_stats_label: Label3D
@export var screen_light: OmniLight3D
@export var disc_radius: float = 0.062
@export var max_blip_nodes: int = 24

var _blip_meshes: Array[MeshInstance3D] = []
var _quest_blip_mesh: MeshInstance3D = null
var _cat_materials: Dictionary = {}
var _quest_blip_mat: StandardMaterial3D
var _arrow_mat: StandardMaterial3D

var _current_task_title: String = "TASK: EXPLORAR"
var _current_target_node: Node3D = null
var _current_target_label: String = "Sem Sinal"
var _current_distance: float = 0.0
var _current_bearing_deg: float = 0.0
var _current_dir_hint: String = "---"
var _quest_manager: SectorQuestManager = null
var _director: EndlessSectorDirector3D = null


func _ready() -> void:
	add_to_group(&"handheld_quest_radars")
	if grabbable == null and get_parent() != null:
		grabbable = get_parent().get_node_or_null("Grabbable3D") as Grabbable3D
	if scanner == null and get_parent() != null:
		scanner = get_parent().get_node_or_null("SonarScanner3D") as SonarScanner3D
	if grabbable != null and not grabbable.activated_in_hand.is_connected(_on_activated_in_hand):
		grabbable.activated_in_hand.connect(_on_activated_in_hand)

	_init_blip_visuals()


func _process(delta: float) -> void:
	if not is_inside_tree():
		return
	_bind_managers_if_needed()

	var origin_ref: Node3D = null
	if grabbable != null and grabbable.current_holder != null and is_instance_valid(grabbable.current_holder):
		origin_ref = grabbable.current_holder
	elif get_parent() is Node3D:
		origin_ref = get_parent() as Node3D

	if scanner != null and origin_ref != null:
		scanner.origin_node = origin_ref

	var stowed := (grabbable != null and grabbable.is_stowed)
	if screen_light != null:
		screen_light.visible = not stowed

	_update_task_navigation(origin_ref, delta)
	if not stowed:
		_update_sonar_visuals()


func get_current_task_title() -> String:
	return _current_task_title


func get_current_target_node() -> Node3D:
	if _current_target_node != null and is_instance_valid(_current_target_node) and _current_target_node.is_inside_tree():
		return _current_target_node
	return null


func get_current_target_distance() -> float:
	return _current_distance


func get_current_bearing_degrees() -> float:
	return _current_bearing_deg


func get_direction_hint() -> String:
	return _current_dir_hint


func _on_activated_in_hand(_holder: Node3D) -> void:
	if scanner != null:
		scanner.cycle_filter()
		scanner.trigger_manual_ping()
	_update_sonar_visuals()


func _bind_managers_if_needed() -> void:
	if _quest_manager == null or not is_instance_valid(_quest_manager):
		_quest_manager = null
		for n in get_tree().get_nodes_in_group(&"quest_managers"):
			_quest_manager = n as SectorQuestManager
			break
	if _director == null or not is_instance_valid(_director):
		_director = null
		for n in get_tree().get_nodes_in_group(&"sector_directors"):
			_director = n as EndlessSectorDirector3D
			break


func _init_blip_visuals() -> void:
	_cat_materials = {
		"boss": _make_emissive_mat(Color(1.0, 0.25, 0.78)),
		"enemy": _make_emissive_mat(Color(1.0, 0.30, 0.22)),
		"hazard": _make_emissive_mat(Color(1.0, 0.78, 0.16)),
		"waypoint": _make_emissive_mat(Color(0.28, 1.0, 0.56)),
		"loot": _make_emissive_mat(Color(0.32, 0.92, 1.0)),
	}
	_quest_blip_mat = _make_emissive_mat(Color(1.0, 0.88, 0.22))
	_arrow_mat = _make_emissive_mat(Color(1.0, 0.88, 0.22))

	if quest_arrow_pivot != null:
		for child in quest_arrow_pivot.get_children():
			if child is MeshInstance3D:
				(child as MeshInstance3D).material_override = _arrow_mat

	if blips_container == null:
		return

	var sphere := SphereMesh.new()
	sphere.radius = 0.0032
	sphere.height = 0.0064
	sphere.radial_segments = 8
	sphere.rings = 4

	for i in range(max_blip_nodes):
		var m := MeshInstance3D.new()
		m.name = "Blip_%d" % i
		m.mesh = sphere
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		blips_container.add_child(m)
		_blip_meshes.append(m)

	var q_sphere := SphereMesh.new()
	q_sphere.radius = 0.0048
	q_sphere.height = 0.0096
	q_sphere.radial_segments = 10
	q_sphere.rings = 6

	_quest_blip_mesh = MeshInstance3D.new()
	_quest_blip_mesh.name = "QuestTargetBlip"
	_quest_blip_mesh.mesh = q_sphere
	_quest_blip_mesh.material_override = _quest_blip_mat
	_quest_blip_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_quest_blip_mesh.visible = false
	blips_container.add_child(_quest_blip_mesh)


func _make_emissive_mat(col: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	return mat


func _update_task_navigation(origin_ref: Node3D, _delta: float) -> void:
	var info := _resolve_quest_objective()
	_current_task_title = str(info.get("title", "TASK: SEM MISSÃO"))
	_current_target_label = str(info.get("label", "Sem Sinal"))
	var target: Node3D = info.get("target", null) as Node3D
	_current_target_node = target
	var accent: Color = info.get("color", Color(0.32, 0.96, 0.85)) as Color

	if _arrow_mat != null:
		_arrow_mat.albedo_color = accent
	if _quest_blip_mat != null:
		_quest_blip_mat.albedo_color = accent

	var target_valid := target != null and is_instance_valid(target) and target.is_inside_tree() and not target.is_queued_for_deletion()
	var vert_cue := ""

	if target_valid and origin_ref != null and is_instance_valid(origin_ref):
		var ref_pos := origin_ref.global_position
		var raw_fwd := -origin_ref.global_basis.z
		var fwd_flat := Vector3(raw_fwd.x, 0.0, raw_fwd.z)
		if fwd_flat.length_squared() < 0.001:
			var raw_up := origin_ref.global_basis.y
			fwd_flat = Vector3(-raw_up.x, 0.0, -raw_up.z)
		if fwd_flat.length_squared() < 0.001:
			fwd_flat = Vector3(0.0, 0.0, -1.0)
		fwd_flat = fwd_flat.normalized()
		var right_flat := Vector3(-fwd_flat.z, 0.0, fwd_flat.x)

		var world_delta := target.global_position - ref_pos
		_current_distance = world_delta.length()
		var rel_x := world_delta.dot(right_flat)
		var rel_fwd := world_delta.dot(fwd_flat)

		_current_bearing_deg = rad_to_deg(atan2(rel_x, rel_fwd))
		if quest_arrow_pivot != null:
			quest_arrow_pivot.visible = true
			quest_arrow_pivot.rotation.y = atan2(-rel_x, rel_fwd)

		if _current_distance < 3.5:
			_current_dir_hint = "AQUI!"
		elif absf(_current_bearing_deg) <= 35.0:
			_current_dir_hint = "FRENTE"
		elif absf(_current_bearing_deg) >= 145.0:
			_current_dir_hint = "ATRÁS"
		elif _current_bearing_deg > 35.0:
			_current_dir_hint = "DIREITA"
		else:
			_current_dir_hint = "ESQUERDA"

		if world_delta.y > 3.5:
			vert_cue = " ▲"
		elif world_delta.y < -3.5:
			vert_cue = " ▼"

		if _quest_blip_mesh != null:
			var eff_range := scanner.get_effective_range() if scanner != null else 120.0
			var horiz_vec := Vector2(rel_x, -rel_fwd)
			var norm_r := clampf(horiz_vec.length() / maxf(1.0, eff_range), 0.12, 0.92)
			var dir2 := horiz_vec.normalized() if horiz_vec.length_squared() > 0.0001 else Vector2(0.0, -1.0)
			_quest_blip_mesh.position = Vector3(dir2.x * norm_r * disc_radius, 0.006, dir2.y * norm_r * disc_radius)
			var pulse := 1.0 + 0.35 * sin(Time.get_ticks_msec() * 0.009)
			_quest_blip_mesh.scale = Vector3.ONE * pulse
			_quest_blip_mesh.visible = true
	else:
		_current_distance = 0.0
		_current_bearing_deg = 0.0
		_current_dir_hint = "BUSCANDO..."
		if quest_arrow_pivot != null:
			quest_arrow_pivot.visible = false
		if _quest_blip_mesh != null:
			_quest_blip_mesh.visible = false

	if task_header_label != null:
		task_header_label.text = _current_task_title
		task_header_label.modulate = accent

	if task_dir_label != null:
		if target_valid:
			task_dir_label.text = "▶ %s\n%dm [%s%s]" % [_current_target_label, int(round(_current_distance)), _current_dir_hint, vert_cue]
		else:
			task_dir_label.text = "▶ %s (%s)" % [_current_target_label, _current_dir_hint]


func _resolve_quest_objective() -> Dictionary:
	if _quest_manager == null:
		return {
			"title": "TASK: RASTREADOR LIVRE",
			"target": _find_station_npc_or_beacon(),
			"label": "Estação Inicial",
			"color": Color(0.32, 0.96, 0.85),
		}

	match _quest_manager.current_state:
		SectorQuestManager.QuestState.AVAILABLE:
			return {
				"title": "TASK: ACEITAR QUEST",
				"target": _find_station_npc_or_beacon(),
				"label": "Cap. Barbatana (Estação)",
				"color": Color(1.0, 0.85, 0.22),
			}
		SectorQuestManager.QuestState.ACTIVE_HUNT:
			return {
				"title": "TASK: CAÇAR %s" % _quest_manager.current_boss_name.to_upper(),
				"target": _find_active_boss_or_anchor(),
				"label": _quest_manager.current_boss_name,
				"color": Color(1.0, 0.28, 0.72),
			}
		SectorQuestManager.QuestState.TROPHY_DROPPED:
			return {
				"title": "TASK: PEGAR NÚCLEO DO BOSS",
				"target": _find_boss_trophy_or_anchor(),
				"label": "Núcleo do Boss",
				"color": Color(0.98, 0.38, 0.95),
			}
		SectorQuestManager.QuestState.READY_TO_TURN_IN:
			return {
				"title": "TASK: ENTREGAR NÚCLEO AO NPC",
				"target": _find_station_npc_or_beacon(),
				"label": "Cap. Barbatana (Estação)",
				"color": Color(0.28, 0.96, 0.88),
			}
		SectorQuestManager.QuestState.COMPLETED:
			return {
				"title": "TASK: PARTIR ESTAÇÃO %02d" % (_quest_manager.current_sector + 1),
				"target": _find_station_npc_or_beacon(),
				"label": "Cap. Barbatana (Partida)",
				"color": Color(0.30, 0.98, 0.48),
			}
		_:
			return {
				"title": "TASK: EXPLORAR SETOR",
				"target": _find_station_npc_or_beacon(),
				"label": "Estação",
				"color": Color(0.32, 0.96, 0.85),
			}


func _find_station_npc_or_beacon() -> Node3D:
	for n in get_tree().get_nodes_in_group(&"station_quest_npcs"):
		if n is Node3D and is_instance_valid(n) and n.is_inside_tree() and not n.is_queued_for_deletion():
			return n as Node3D
	for b in get_tree().get_nodes_in_group(&"sonar_beacons"):
		if b is SonarBeacon3D and is_instance_valid(b) and b.is_inside_tree() and not b.is_queued_for_deletion():
			if b.name == "BunkerBeacon":
				return b as Node3D
	return null


func _find_active_boss_or_anchor() -> Node3D:
	if _director != null and is_instance_valid(_director._active_boss):
		var ab := _director._active_boss as Node3D
		if ab != null and ab.is_inside_tree() and not ab.is_queued_for_deletion():
			return ab
	for c in get_tree().get_nodes_in_group(&"boss_creatures"):
		if c is Node3D and is_instance_valid(c) and c.is_inside_tree() and not c.is_queued_for_deletion():
			if (c as Node3D).visible:
				return c as Node3D
	return _find_boss_arena_anchor()


func _find_boss_trophy_or_anchor() -> Node3D:
	if _director != null and is_instance_valid(_director._active_trophy):
		var at := _director._active_trophy as Node3D
		if at != null and at.is_inside_tree() and not at.is_queued_for_deletion():
			return at
	for body in get_tree().get_nodes_in_group(&"grabbable_bodies"):
		if not (body is Node3D) or not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion():
			continue
		var grab := body.get_node_or_null("Grabbable3D") as Grabbable3D
		if grab != null and grab.has_tag(&"boss_trophy"):
			return body as Node3D
	return _find_boss_arena_anchor()


func _find_boss_arena_anchor() -> Node3D:
	var root := get_tree().current_scene
	if root == null:
		root = get_tree().root
	var anchor := root.find_child("BossSpawnAnchor", true, false) as Node3D
	if anchor != null and is_instance_valid(anchor) and anchor.is_inside_tree() and not anchor.is_queued_for_deletion():
		return anchor
	for b in get_tree().get_nodes_in_group(&"sonar_beacons"):
		if b is SonarBeacon3D and is_instance_valid(b) and b.is_inside_tree() and not b.is_queued_for_deletion():
			if b.name == "NextGateBeacon":
				return b as Node3D
	return null


func _update_sonar_visuals() -> void:
	if scanner == null:
		return

	if sweep_pivot != null:
		sweep_pivot.rotation.y = -scanner.sweep_angle_rad

	if sonar_stats_label != null:
		var counts := scanner.last_counts
		var inim := int(counts.get("enemy", 0)) + int(counts.get("boss", 0))
		var loot := int(counts.get("loot", 0))
		var mina := int(counts.get("hazard", 0))
		sonar_stats_label.text = "[LMB] %s | %dm\nInim:%d  Loot:%d  Mina:%d" % [
			scanner.get_filter_label(),
			int(scanner.get_effective_range()),
			inim,
			loot,
			mina,
		]

	if _blip_meshes.is_empty():
		return

	var used := 0
	for blip in scanner.last_blips:
		if used >= _blip_meshes.size():
			break
		var cat := str(blip.get("category", "loot"))
		var np: Vector2 = blip.get("norm_pos", Vector2.ZERO)
		var mesh_inst := _blip_meshes[used]
		mesh_inst.position = Vector3(np.x * disc_radius * 0.9, 0.004, np.y * disc_radius * 0.9)
		mesh_inst.material_override = _cat_materials.get(cat, _cat_materials["loot"])
		mesh_inst.scale = Vector3.ONE * (1.35 if cat == "boss" else (1.1 if cat == "enemy" else 0.9))
		mesh_inst.visible = true
		used += 1

	for i in range(used, _blip_meshes.size()):
		_blip_meshes[i].visible = false
