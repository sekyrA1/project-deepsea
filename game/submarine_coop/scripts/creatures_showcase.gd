class_name CreaturesShowcase
extends Node3D
## Galeria interativa para demonstrar todas as criaturas disponiveis do jogo (Classicas, Biomas, Planta Carnivora e Boss Kraken).
## Permite voar livremente ou navegar por foco entre cada pedestal, testar hit/particulas e alternar wireframe/farol.

const CarnivorousPlant := preload("res://addons/endless_sector_3d/carnivorous_plant_3d.gd")

@export var base_fly_speed: float = 18.0
@export var turbo_multiplier: float = 2.4
@export var mouse_sensitivity: float = 0.0024

var _cam: Camera3D = null
var _headlamp: SpotLight3D = null
var _gallery_root: Node3D = null
var _yaw: float = 0.0
var _pitch: float = -0.18
var _mouse_captured: bool = true
var _wireframe_on: bool = false
var _headlamp_on: bool = true
var _ai_frozen: bool = true

var _entries: Array[Dictionary] = [] # {name, biome, role, node, focus_pos, look_at, accent}
var _selected_idx: int = 0

var _hud_layer: CanvasLayer = null
var _info_label: Label = null
var _toast_label: Label = null
var _toast_timer: float = 0.0


func _ready() -> void:
	_cam = get_node_or_null("FlyCam") as Camera3D
	if _cam != null:
		_headlamp = _cam.get_node_or_null("Headlamp") as SpotLight3D
		_cam.current = true

	_gallery_root = get_node_or_null("GalleryRoot") as Node3D
	if _gallery_root == null:
		_gallery_root = Node3D.new()
		_gallery_root.name = "GalleryRoot"
		add_child(_gallery_root)

	_build_gallery_floor()
	_populate_all_creatures()
	_build_hud()

	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_mouse_captured = true

	_focus_entry(0)


func _build_gallery_floor() -> void:
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "GalleryFloor"
	var box := BoxMesh.new()
	box.size = Vector3(84.0, 0.6, 56.0)
	floor_mesh.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.055, 0.07, 0.09, 1.0)
	mat.roughness = 0.88
	mat.metallic = 0.15
	floor_mesh.material_override = mat
	floor_mesh.position = Vector3(0.0, -0.3, -10.0)
	_gallery_root.add_child(floor_mesh)


func _get_catalog_specs() -> Array[Dictionary]:
	return [
		# Linha da Frente: 3 Classicas + Planta Carnivora + 2 Primeiros Biomas
		{
			"scene": "res://game/submarine_coop/creatures/creature_puffer_chomp.tscn",
			"title": "Baiacu-Mordedor",
			"biome": "Floresta de Algas & Corais",
			"ability": "Perseguidor mordedor rapido (35 HP)",
			"accent": Color(1.0, 0.58, 0.18, 1.0),
			"pos": Vector3(-20.0, 2.2, 6.0),
			"scale": 1.35,
		},
		{
			"scene": "res://game/submarine_coop/creatures/creature_slime_squid.tscn",
			"title": "Lula Gosmenta",
			"biome": "Algas / Pantano Biotoxico",
			"ability": "Desarma jogador; fraca ao Jato d'Agua (45 HP)",
			"accent": Color(0.35, 0.92, 0.58, 1.0),
			"pos": Vector3(-12.0, 2.2, 6.0),
			"scale": 1.35,
		},
		{
			"scene": "res://game/submarine_coop/creatures/creature_boxer_crab.tscn",
			"title": "Siri-Boxeador",
			"biome": "Arquipelago Nebuloso",
			"ability": "Soco pesado com alto knockback (65 HP)",
			"accent": Color(0.95, 0.42, 0.24, 1.0),
			"pos": Vector3(-4.0, 2.2, 6.0),
			"scale": 1.35,
		},
		{
			"scene": "res://game/submarine_coop/creatures/creature_rust_barnacle_crawler.tscn",
			"title": "Rastejador de Sucata",
			"biome": "Canion dos Cascos",
			"ability": "Carapaca blindada, alto dano no casco (75 HP)",
			"accent": Color(1.0, 0.65, 0.16, 1.0),
			"pos": Vector3(4.0, 2.2, 6.0),
			"scale": 1.0,
		},
		{
			"scene": "res://game/submarine_coop/creatures/creature_frost_jelly.tscn",
			"title": "Medusa Criogenica",
			"biome": "Plataforma Glacial",
			"ability": "Drena -8 O2 no contato com pulso gelado (52 HP)",
			"accent": Color(0.55, 0.94, 1.0, 1.0),
			"pos": Vector3(12.0, 2.4, 6.0),
			"scale": 1.0,
		},
		{
			"scene": "res://game/submarine_coop/creatures/creature_crystal_angler.tscn",
			"title": "Peixe-Lanterna Cristalino",
			"biome": "Cavernas Bioluminescentes",
			"ability": "Emboscada com arrancada veloz + isca (62 HP)",
			"accent": Color(0.16, 0.96, 1.0, 1.0),
			"pos": Vector3(20.0, 2.3, 6.0),
			"scale": 1.0,
		},
		# Segunda Linha: Biomas Avancados / Irreais + Planta Carnivora
		{
			"scene": "res://game/submarine_coop/creatures/creature_acid_leech.tscn",
			"title": "Sanguessuga Biotoxica",
			"biome": "Pantano Biotoxico",
			"ability": "Desarma alvo, explosao acida, fraca a agua (58 HP)",
			"accent": Color(0.52, 1.0, 0.14, 1.0),
			"pos": Vector3(-20.0, 2.2, -6.0),
			"scale": 1.0,
		},
		{
			"scene": "res://game/submarine_coop/creatures/creature_spore_drifter.tscn",
			"title": "Planador de Esporos",
			"biome": "Jardim de Fungos Abissais",
			"ability": "Solta nuvem de esporos que repele em area (68 HP)",
			"accent": Color(1.0, 0.42, 0.78, 1.0),
			"pos": Vector3(-12.0, 2.4, -6.0),
			"scale": 1.0,
		},
		{
			"scene": "res://game/submarine_coop/creatures/creature_volt_eel.tscn",
			"title": "Enguia Voltaica",
			"biome": "Fenda Eletromagnetica",
			"ability": "Dash eletrico ultra-rapido + choque que desarma (72 HP)",
			"accent": Color(0.40, 0.68, 1.0, 1.0),
			"pos": Vector3(-4.0, 2.2, -6.0),
			"scale": 1.0,
		},
		{
			"scene": "res://game/submarine_coop/creatures/creature_magma_serpent.tscn",
			"title": "Serpente de Magma",
			"biome": "Fenda de Lava & Magma",
			"ability": "Tanque vulcanico, alto dano no casco (95 HP)",
			"accent": Color(1.0, 0.36, 0.05, 1.0),
			"pos": Vector3(4.0, 2.3, -6.0),
			"scale": 1.0,
		},
		{
			"scene": "res://game/submarine_coop/creatures/creature_bone_stalker.tscn",
			"title": "Predador Osseo",
			"biome": "Cordilheira dos Picos",
			"ability": "Cacador esqueletico de longo alcance 28m (88 HP)",
			"accent": Color(0.88, 0.26, 1.0, 1.0),
			"pos": Vector3(12.0, 2.3, -6.0),
			"scale": 1.0,
		},
		{
			"scene": "res://game/submarine_coop/creatures/creature_void_watcher.tscn",
			"title": "Vigia do Vazio",
			"biome": "Monolitos do Vazio",
			"ability": "Teleporte curto (Void Blink) + 2x loot raro (110 HP)",
			"accent": Color(1.0, 0.84, 0.36, 1.0),
			"pos": Vector3(20.0, 2.5, -6.0),
			"scale": 1.0,
		},
		# Fundo Central: Planta Carnivora + BOSS Kraken
		{
			"is_plant": true,
			"title": "Planta Carnivora Abissal",
			"biome": "Algas / Biotoxico / Fungos / Cavernas",
			"ability": "Bote de emboscada com bulbo-isca (45 HP)",
			"accent": Color(0.45, 1.0, 0.28, 1.0),
			"pos": Vector3(-8.0, 0.8, -18.0),
			"scale": 1.25,
		},
		{
			"scene": "res://game/submarine_coop/creatures/creature_boss_kraken.tscn",
			"title": "BOSS Kraken Abissal",
			"biome": "Chefe de Setor / Profundezas",
			"ability": "Colosso de ataque pesado ao submarino (180 HP)",
			"accent": Color(1.0, 0.35, 0.14, 1.0),
			"pos": Vector3(6.0, 4.2, -19.0),
			"scale": 1.0,
			"pedestal_radius": 3.2,
		},
	]


func _populate_all_creatures() -> void:
	var specs: Array[Dictionary] = _get_catalog_specs()
	for i: int in range(specs.size()):
		var spec: Dictionary = specs[i]
		var pos: Vector3 = spec["pos"] as Vector3
		var accent: Color = spec["accent"] as Color
		var ped_r: float = float(spec.get("pedestal_radius", 1.75))

		# Pedestal low-poly
		var ped := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = ped_r
		cyl.bottom_radius = ped_r * 1.15
		cyl.height = 0.8
		cyl.radial_segments = 8
		ped.mesh = cyl
		var p_mat := StandardMaterial3D.new()
		p_mat.albedo_color = Color(0.10, 0.12, 0.15, 1.0)
		p_mat.roughness = 0.72
		ped.material_override = p_mat
		ped.position = Vector3(pos.x, 0.4, pos.z)
		_gallery_root.add_child(ped)

		# Anel luminoso do bioma
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = ped_r * 0.92
		tm.outer_radius = ped_r * 1.02
		tm.rings = 16
		tm.ring_segments = 6
		ring.mesh = tm
		var r_mat := StandardMaterial3D.new()
		r_mat.albedo_color = accent
		r_mat.emission_enabled = true
		r_mat.emission = accent
		r_mat.emission_energy_multiplier = 2.0
		ring.material_override = r_mat
		ring.position = Vector3(pos.x, 0.82, pos.z)
		_gallery_root.add_child(ring)

		# Luz de destaque
		var spot := OmniLight3D.new()
		spot.light_color = accent
		spot.light_energy = 2.2
		spot.omni_range = 8.5
		spot.position = pos + Vector3(0.0, 2.2, 2.0)
		_gallery_root.add_child(spot)

		# Placa 3D
		var plaque := Label3D.new()
		plaque.text = "%d. %s\n[%s]" % [i + 1, String(spec["title"]), String(spec["biome"])]
		plaque.font_size = 38
		plaque.pixel_size = 0.0085
		plaque.modulate = accent.lerp(Color.WHITE, 0.45)
		plaque.outline_size = 8
		plaque.position = Vector3(pos.x, 1.25, pos.z + ped_r + 0.65)
		_gallery_root.add_child(plaque)

		# Instancia criatura ou planta
		var spawned: Node3D = null
		if bool(spec.get("is_plant", false)):
			var plant := CarnivorousPlant.new()
			plant.name = "ShowcasePlant"
			plant.biome_accent_color = accent
			_gallery_root.add_child(plant)
			plant.position = pos
			plant.scale = Vector3.ONE * float(spec.get("scale", 1.0))
			spawned = plant
		else:
			var scene_path: String = String(spec["scene"])
			var ps: PackedScene = load(scene_path) as PackedScene
			if ps != null:
				var inst: Node3D = ps.instantiate() as Node3D
				if inst != null:
					_gallery_root.add_child(inst)
					inst.position = pos
					var sc_val: float = float(spec.get("scale", 1.0))
					if not is_equal_approx(sc_val, 1.0):
						var vr: Node3D = inst.get_node_or_null("VisualRoot") as Node3D
						if vr != null:
							vr.scale = Vector3.ONE * sc_val
					if inst is RigidBody3D:
						var rb := inst as RigidBody3D
						rb.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
						rb.freeze = _ai_frozen
					if inst is SeaCreature3D:
						(inst as SeaCreature3D).set_physics_process(not _ai_frozen)
					spawned = inst

		_entries.append({
			"title": String(spec["title"]),
			"biome": String(spec["biome"]),
			"ability": String(spec["ability"]),
			"accent": accent,
			"node": spawned,
			"pos": pos,
			"ped_r": ped_r,
		})


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _mouse_captured:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - mm.relative.y * mouse_sensitivity, -1.48, 1.48)
		_apply_cam_rotation()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not _mouse_captured:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			_mouse_captured = true
		return

	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		match ke.keycode:
			KEY_ESCAPE:
				_mouse_captured = not _mouse_captured
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _mouse_captured else Input.MOUSE_MODE_VISIBLE
			KEY_RIGHT, KEY_TAB:
				_focus_entry((_selected_idx + 1) % maxi(1, _entries.size()))
			KEY_LEFT:
				_focus_entry(posmod(_selected_idx - 1, maxi(1, _entries.size())))
			KEY_H:
				_trigger_showcase_hit()
			KEY_T:
				_toggle_ai_freeze()
			KEY_G:
				_wireframe_on = not _wireframe_on
				get_viewport().debug_draw = Viewport.DEBUG_DRAW_WIREFRAME if _wireframe_on else Viewport.DEBUG_DRAW_DISABLED
				_show_toast("Wireframe: %s" % ("ON" if _wireframe_on else "OFF"))
			KEY_L:
				_headlamp_on = not _headlamp_on
				if _headlamp != null:
					_headlamp.visible = _headlamp_on
				_show_toast("Farol: %s" % ("ON" if _headlamp_on else "OFF"))
			KEY_HOME:
				_overview_camera()


func _focus_entry(idx: int) -> void:
	if _entries.is_empty() or _cam == null:
		return
	_selected_idx = clampi(idx, 0, _entries.size() - 1)
	var e: Dictionary = _entries[_selected_idx]
	var target: Vector3 = e["pos"] as Vector3
	var dist: float = float(e.get("ped_r", 1.75)) * 2.4 + 1.8
	_cam.global_position = target + Vector3(0.0, 1.35, dist)
	var dir: Vector3 = (target - _cam.global_position).normalized()
	_yaw = atan2(-dir.x, -dir.z)
	_pitch = asin(clampf(dir.y, -0.98, 0.98))
	_apply_cam_rotation()
	_update_hud_text()


func _overview_camera() -> void:
	if _cam == null:
		return
	_cam.global_position = Vector3(0.0, 14.0, 26.0)
	_yaw = 0.0
	_pitch = -0.34
	_apply_cam_rotation()
	_show_toast("Visão Geral da Galeria (14 criaturas)")


func _trigger_showcase_hit() -> void:
	if _entries.is_empty():
		return
	var e: Dictionary = _entries[_selected_idx]
	var n: Node3D = e.get("node", null) as Node3D
	if n != null and is_instance_valid(n):
		if n.has_method(&"apply_weapon_hit"):
			n.call(&"apply_weapon_hit", {"weapon_id": &"showcase", "damage": 0.0, "cleans_surfaces": false})
		_show_toast("Hit testado em: %s" % String(e["title"]))


func _toggle_ai_freeze() -> void:
	_ai_frozen = not _ai_frozen
	for e in _entries:
		var n: Node3D = e.get("node", null) as Node3D
		if n == null or not is_instance_valid(n):
			continue
		if n is RigidBody3D:
			(n as RigidBody3D).freeze = _ai_frozen
		if n is SeaCreature3D:
			(n as SeaCreature3D).set_physics_process(not _ai_frozen)
	_show_toast("IA das Criaturas: %s" % ("CONGELADA (Galeria)" if _ai_frozen else "AO VIVO!"))


func _process(delta: float) -> void:
	if _cam != null:
		var move := Vector3.ZERO
		if Input.is_key_pressed(KEY_W):
			move -= _cam.global_basis.z
		if Input.is_key_pressed(KEY_S):
			move += _cam.global_basis.z
		if Input.is_key_pressed(KEY_A):
			move -= _cam.global_basis.x
		if Input.is_key_pressed(KEY_D):
			move += _cam.global_basis.x
		if Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_E):
			move += Vector3.UP
		if Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_Q):
			move -= Vector3.UP
		if move.length_squared() > 0.001:
			var mult: float = turbo_multiplier if Input.is_key_pressed(KEY_SHIFT) else 1.0
			_cam.global_position += move.normalized() * base_fly_speed * mult * delta

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_label != null:
			_toast_label.visible = false


func _apply_cam_rotation() -> void:
	if _cam == null:
		return
	var b := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)
	_cam.global_basis = b.orthonormalized()


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "ShowcaseHUD"
	add_child(_hud_layer)

	var panel := PanelContainer.new()
	panel.position = Vector2(14, 14)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.05, 0.07, 0.84)
	style.border_color = Color(0.28, 0.72, 0.82, 0.75)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	_hud_layer.add_child(panel)

	_info_label = Label.new()
	_info_label.add_theme_font_size_override("font_size", 14)
	panel.add_child(_info_label)

	_toast_label = Label.new()
	_toast_label.position = Vector2(14, 145)
	_toast_label.add_theme_font_size_override("font_size", 15)
	_toast_label.modulate = Color(1.0, 0.86, 0.38, 1.0)
	_toast_label.visible = false
	_hud_layer.add_child(_toast_label)
	_update_hud_text()


func _update_hud_text() -> void:
	if _info_label == null or _entries.is_empty():
		return
	var e: Dictionary = _entries[_selected_idx]
	_info_label.text = (
		"GALERIA DE CRIATURAS (%d/%d) — %s\n" % [_selected_idx + 1, _entries.size(), String(e["title"])]
		+ "Bioma: %s | %s\n" % [String(e["biome"]), String(e["ability"])]
		+ "-------------------------------------------------------------\n"
		+ "[Setas Esq/Dir ou Tab] Próxima Criatura  |  [Home] Visão Geral\n"
		+ "[WASD + Espaço/Ctrl] Voar  |  [H] Testar Hit  |  [T] IA: %s  |  [G] Wireframe  |  [L] Farol" % ("Congelada" if _ai_frozen else "Ao Vivo")
	)


func _show_toast(msg: String) -> void:
	if _toast_label == null:
		return
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_timer = 2.6
