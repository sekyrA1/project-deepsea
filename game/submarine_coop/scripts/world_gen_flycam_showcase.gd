class_name WorldGenFlycamShowcase
extends Node3D
## Cena interativa de showcase/inspecao da geracao procedural Noise + Voronoi (Low-Poly Suspense Arcade).
## Permite voar rapidamente pelo mapa, teleportar para qualquer bioma ou modificador de relevo,
## alternar neblina real vs visao limpa, wireframe e trocar seeds ao vivo.

const BiomeDef := preload("res://addons/endless_sector_3d/abyssal_biome_definition.gd")
const BiomeCatalog := preload("res://addons/endless_sector_3d/abyssal_biome_catalog.gd")
const TerrainSampler := preload("res://addons/endless_sector_3d/abyssal_terrain_sampler.gd")
const TerrainChunk := preload("res://addons/endless_sector_3d/abyssal_terrain_chunk_3d.gd")

@export var director: EndlessSectorDirector3D
@export var world_environment: WorldEnvironment
@export var directional_light: DirectionalLight3D
@export var base_fly_speed: float = 55.0
@export var turbo_multiplier: float = 2.6
@export var ultra_turbo_multiplier: float = 5.5
@export var mouse_sensitivity: float = 0.0024

var _cam: Camera3D = null
var _headlamp: SpotLight3D = null
var _yaw: float = 0.0
var _pitch: float = -0.22
var _suspense_fog_preview: bool = false
var _wireframe_on: bool = false
var _headlamp_on: bool = true
var _mouse_captured: bool = true

var _biome_bookmarks: Dictionary = {} # StringName -> Vector3
var _archetype_bookmarks: Dictionary = {} # int -> Vector3

var _hud_layer: CanvasLayer = null
var _telemetry_label: Label = null
var _status_toast_label: Label = null
var _toast_timer: float = 0.0


func _ready() -> void:
	_cam = get_node_or_null("FlyCam") as Camera3D
	if _cam != null:
		_headlamp = _cam.get_node_or_null("Headlamp") as SpotLight3D
		_cam.current = true
		_cam.global_position = Vector3(0.0, 22.0, 28.0)
		_yaw = 0.0
		_pitch = -0.22
		_apply_cam_rotation()

	if director == null:
		director = get_node_or_null("EndlessSectorDirector3D") as EndlessSectorDirector3D
	if world_environment == null:
		world_environment = get_node_or_null("WorldEnvironment") as WorldEnvironment
	if directional_light == null:
		directional_light = get_node_or_null("DeepOceanSun") as DirectionalLight3D

	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_mouse_captured = true

	_build_hud()
	call_deferred(&"_scan_world_bookmarks")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _mouse_captured:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - mm.relative.y * mouse_sensitivity, -1.48, 1.48)
		_apply_cam_rotation()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT and not _mouse_captured:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				_mouse_captured = true
			elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				base_fly_speed = clampf(base_fly_speed * 1.2, 15.0, 450.0)
				_show_toast("Velocidade base: %d m/s" % int(base_fly_speed))
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				base_fly_speed = clampf(base_fly_speed / 1.2, 15.0, 450.0)
				_show_toast("Velocidade base: %d m/s" % int(base_fly_speed))
		return

	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		match ke.keycode:
			KEY_ESCAPE:
				_mouse_captured = not _mouse_captured
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _mouse_captured else Input.MOUSE_MODE_VISIBLE
			KEY_F:
				_suspense_fog_preview = not _suspense_fog_preview
				_apply_showcase_environment_mode()
				_show_toast("Pós-processamento / Fog: %s" % ("LIGADO (Preview Suspense)" if _suspense_fog_preview else "DESLIGADO (Limpo)"))
			KEY_G:
				_wireframe_on = not _wireframe_on
				get_viewport().debug_draw = Viewport.DEBUG_DRAW_WIREFRAME if _wireframe_on else Viewport.DEBUG_DRAW_DISABLED
				_show_toast("Wireframe: %s" % ("LIGADO" if _wireframe_on else "DESLIGADO"))
			KEY_L:
				_headlamp_on = not _headlamp_on
				if _headlamp != null:
					_headlamp.visible = _headlamp_on
				_show_toast("Farol da Câmera: %s" % ("ON" if _headlamp_on else "OFF"))
			KEY_B:
				if director != null:
					director.set_ocean_surface_visible(not director.show_ocean_surface)
					_show_toast("Superfície do Oceano: %s" % ("VISÍVEL" if director.show_ocean_surface else "OCULTA"))
			KEY_R:
				_reroll_seed()
			KEY_1:
				_teleport_to_biome(BiomeCatalog.ID_RUST_KELP, "1: Floresta de Algas & Corais")
			KEY_2:
				_teleport_to_biome(BiomeCatalog.ID_FOG_ARCHIPELAGO, "2: Arquipélago Nebuloso (Ilhas Reais!)")
			KEY_3:
				_teleport_to_biome(BiomeCatalog.ID_HULL_GRAVEYARD, "3: Cânion dos Cascos")
			KEY_4:
				_teleport_to_biome(BiomeCatalog.ID_GLACIAL_SHELF, "4: Plataforma Glacial (Icebergs!)")
			KEY_5:
				_teleport_to_biome(BiomeCatalog.ID_BIOLUM_CAVERNS, "5: Cavernas Bioluminescentes")
			KEY_6:
				_teleport_to_biome(BiomeCatalog.ID_BIOTOXIC_MIRE, "6: Pântano Biotóxico (Ácido)")
			KEY_7:
				_teleport_to_biome(BiomeCatalog.ID_FUNGAL_GARDEN, "7: Jardim de Fungos Abissais")
			KEY_8:
				_teleport_to_biome(BiomeCatalog.ID_ELECTRO_RIFT, "8: Fenda Eletromagnética")
			KEY_9:
				_teleport_to_biome(BiomeCatalog.ID_THERMAL_ABYSS, "9: Fenda de Lava & Magma")
			KEY_0:
				_teleport_to_biome(BiomeCatalog.ID_BONE_PEAKS, "0: Cordilheira dos Picos")
			KEY_MINUS:
				_teleport_to_biome(BiomeCatalog.ID_VOID_MONOLITHS, "-: Monólitos do Vazio")
			KEY_F1:
				_teleport_to_archetype(BiomeDef.TerrainArchetype.FLAT)
			KEY_F2:
				_teleport_to_archetype(BiomeDef.TerrainArchetype.CANYON)
			KEY_F3:
				_teleport_to_archetype(BiomeDef.TerrainArchetype.CAVERN)
			KEY_F4:
				_teleport_to_archetype(BiomeDef.TerrainArchetype.CORAL_REEF)
			KEY_F5:
				_teleport_to_archetype(BiomeDef.TerrainArchetype.ROCK_SPIRES)
			KEY_F6:
				_teleport_to_archetype(BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND)
			KEY_F7:
				_teleport_to_archetype(BiomeDef.TerrainArchetype.SURFACE_ARCHIPELAGO)
			KEY_F8:
				_teleport_to_archetype(BiomeDef.TerrainArchetype.VOID_MONOLITHS)
			KEY_HOME:
				_teleport_to_pos(Vector3(0.0, 22.0, 28.0), "Bunker Inicial (0, 0, 0)")
			KEY_X:
				var ex_x: float = 110.0
				var ex_z: float = -220.0
				var ex_y: float = director.terrain_sampler.sample_floor_y(ex_x, ex_z) if (director != null and director.terrain_sampler != null) else -14.0
				_teleport_to_pos(Vector3(ex_x - 8.0, ex_y + 7.0, ex_z + 10.0), "Santuário da Excalibur Abissal!")


func _process(delta: float) -> void:
	_step_flycam_movement(delta)
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _status_toast_label != null:
			_status_toast_label.visible = _toast_timer > 0.0
	_update_hud()


func _step_flycam_movement(delta: float) -> void:
	if _cam == null:
		return
	var move_dir := Vector3.ZERO
	var basis: Basis = _cam.global_transform.basis
	if Input.is_key_pressed(KEY_W):
		move_dir -= basis.z
	if Input.is_key_pressed(KEY_S):
		move_dir += basis.z
	if Input.is_key_pressed(KEY_A):
		move_dir -= basis.x
	if Input.is_key_pressed(KEY_D):
		move_dir += basis.x
	if Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_E):
		move_dir += Vector3.UP
	if Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_Q):
		move_dir += Vector3.DOWN

	if not move_dir.is_zero_approx():
		var mult: float = 1.0
		if Input.is_key_pressed(KEY_ALT):
			mult = ultra_turbo_multiplier
		elif Input.is_key_pressed(KEY_SHIFT):
			mult = turbo_multiplier
		_cam.global_position += move_dir.normalized() * (base_fly_speed * mult * delta)


func _apply_cam_rotation() -> void:
	if _cam == null:
		return
	_cam.rotation = Vector3(_pitch, _yaw, 0.0)


func _apply_showcase_environment_mode() -> void:
	if director != null:
		director.enable_atmosphere_override = _suspense_fog_preview
	if world_environment != null and world_environment.environment != null:
		var env: Environment = world_environment.environment
		if _suspense_fog_preview:
			env.fog_enabled = true
			env.volumetric_fog_enabled = true
			env.glow_enabled = true
			env.ssao_enabled = true
			if director != null:
				director.force_stream_update(true, false)
		else:
			env.fog_enabled = false
			env.volumetric_fog_enabled = false
			env.glow_enabled = false
			env.ssao_enabled = false
			env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
			env.background_color = Color(0.035, 0.065, 0.085, 1.0)
			env.ambient_light_color = Color(0.42, 0.56, 0.62, 1.0)
			env.ambient_light_energy = 0.72
	if directional_light != null and not _suspense_fog_preview:
		directional_light.light_color = Color(0.86, 0.92, 0.96, 1.0)
		directional_light.light_energy = 0.95


func _scan_world_bookmarks() -> void:
	_biome_bookmarks.clear()
	_archetype_bookmarks.clear()
	if director == null or director.terrain_sampler == null:
		return
	var sampler: TerrainSampler = director.terrain_sampler
	var best_biome_dist: Dictionary = {}
	var best_arch_dist: Dictionary = {}

	for gx: int in range(-22, 23):
		for gz: int in range(-22, 23):
			var wx: float = float(gx) * 240.0
			var wz: float = float(gz) * 240.0
			var d_orig: float = Vector2(wx, wz).length()
			if d_orig < 180.0:
				continue
			var s: Dictionary = sampler.sample_point(wx, wz)
			var b: BiomeDef = s.get("primary_biome", null) as BiomeDef
			var arch: int = int(s["archetype"])
			var fy: float = float(s["floor_y"])
			var cy: float = float(s["ceiling_y"])
			var cm: float = float(s["ceiling_mask"])

			var target_pt := Vector3(wx, fy + 26.0, wz)
			if arch == BiomeDef.TerrainArchetype.CAVERN and cm > 0.45:
				target_pt = Vector3(wx, fy + (cy - fy) * 0.48, wz)
			elif arch == BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND or arch == BiomeDef.TerrainArchetype.SURFACE_ARCHIPELAGO:
				var sm_c: Vector2 = s["seamount_center"] as Vector2
				var sm_y: float = sampler.sample_floor_y(sm_c.x, sm_c.y)
				var lift_y: float = 28.0 if arch == BiomeDef.TerrainArchetype.SURFACE_ARCHIPELAGO else 22.0
				target_pt = Vector3(sm_c.x - 55.0, maxf(TerrainSampler.SEA_LEVEL_Y + 18.0, sm_y + lift_y) if arch == BiomeDef.TerrainArchetype.SURFACE_ARCHIPELAGO else sm_y + lift_y, sm_c.y + 55.0)
			elif b != null and b.biome_id == BiomeCatalog.ID_GLACIAL_SHELF:
				target_pt = Vector3(wx, TerrainSampler.SEA_LEVEL_Y - 24.0, wz)
			if b != null:
				var prev_bd: float = float(best_biome_dist.get(b.biome_id, 1e18))
				if d_orig < prev_bd:
					best_biome_dist[b.biome_id] = d_orig
					_biome_bookmarks[b.biome_id] = target_pt

			var prev_ad: float = float(best_arch_dist.get(arch, 1e18))
			if d_orig < prev_ad:
				best_arch_dist[arch] = d_orig
				_archetype_bookmarks[arch] = target_pt


func _teleport_to_biome(biome_id: StringName, label: String) -> void:
	if _biome_bookmarks.is_empty():
		_scan_world_bookmarks()
	if not _biome_bookmarks.has(biome_id):
		_show_toast("Bioma não encontrado no raio de varredura")
		return
	_teleport_to_pos(_biome_bookmarks[biome_id] as Vector3, "Bioma: " + label)


func _teleport_to_archetype(arch: int) -> void:
	if _archetype_bookmarks.is_empty():
		_scan_world_bookmarks()
	if not _archetype_bookmarks.has(arch):
		_show_toast("Modificador não encontrado no raio atual")
		return
	_teleport_to_pos(_archetype_bookmarks[arch] as Vector3, "Relevo: " + TerrainSampler.archetype_display_name(arch))


func _teleport_to_pos(pos: Vector3, label: String) -> void:
	if _cam == null:
		return
	_cam.global_position = pos
	if director != null:
		director.force_stream_update(true, false)
	_show_toast("Teleportado -> " + label)


func _reroll_seed() -> void:
	if director == null:
		return
	var new_seed: int = randi_range(1000, 999999)
	director.generate_current_sector(new_seed)
	_scan_world_bookmarks()
	_show_toast("Nova World Seed: %d" % new_seed)


func _show_toast(msg: String) -> void:
	_toast_timer = 2.6
	if _status_toast_label != null:
		_status_toast_label.text = msg
		_status_toast_label.visible = true


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "ShowcaseHUD"
	_hud_layer.layer = 5
	add_child(_hud_layer)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.offset_left = 14.0
	panel.offset_top = 14.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.06, 0.08, 0.82)
	style.border_color = Color(0.74, 0.52, 0.22, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override(&"panel", style)
	_hud_layer.add_child(panel)

	_telemetry_label = Label.new()
	_telemetry_label.add_theme_font_size_override(&"font_size", 13)
	_telemetry_label.add_theme_color_override(&"font_color", Color(0.90, 0.95, 0.96, 1.0))
	panel.add_child(_telemetry_label)

	_status_toast_label = Label.new()
	_status_toast_label.anchor_left = 0.5
	_status_toast_label.anchor_right = 0.5
	_status_toast_label.anchor_top = 0.0
	_status_toast_label.offset_left = -240.0
	_status_toast_label.offset_right = 240.0
	_status_toast_label.offset_top = 18.0
	_status_toast_label.offset_bottom = 52.0
	_status_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_toast_label.add_theme_font_size_override(&"font_size", 16)
	_status_toast_label.add_theme_color_override(&"font_color", Color(1.0, 0.80, 0.34, 1.0))
	_status_toast_label.visible = false
	_hud_layer.add_child(_status_toast_label)


func _update_hud() -> void:
	if _telemetry_label == null or _cam == null:
		return
	var p: Vector3 = _cam.global_position
	var seed_val: int = director.active_world_seed if director != null else 0
	var biome_str: String = "-"
	var sec_str: String = "-"
	var arch_str: String = "-"
	var floor_y: float = 0.0
	var ceil_str: String = "LIVRE"
	var tier: int = 1
	var blend_pct: int = 0

	if director != null and director.terrain_sampler != null:
		var s: Dictionary = director.terrain_sampler.sample_point(p.x, p.z)
		var b0: BiomeDef = s.get("primary_biome", null) as BiomeDef
		var b1: BiomeDef = s.get("secondary_biome", null) as BiomeDef
		biome_str = b0.display_name if b0 != null else "-"
		sec_str = b1.display_name if b1 != null else "-"
		blend_pct = roundi(float(s.get("biome_blend", 0.0)) * 100.0)
		arch_str = TerrainSampler.archetype_display_name(int(s.get("archetype", 0)))
		floor_y = float(s.get("floor_y", 0.0))
		tier = int(s.get("difficulty_tier", 1))
		var cm: float = float(s.get("ceiling_mask", 0.0))
		if cm >= TerrainChunk.CEILING_ACTIVE_THRESHOLD:
			ceil_str = "%.1fm (mask %.0f%%)" % [float(s.get("ceiling_y", 0.0)), cm * 100.0]

	var lod0_n: int = 0
	var lod1_n: int = 0
	var chunks_root: Node = get_node_or_null("ChunksContainer")
	if chunks_root != null:
		for ch in chunks_root.get_children():
			if ch is TerrainChunk:
				if (ch as TerrainChunk).current_lod == 0:
					lod0_n += 1
				else:
					lod1_n += 1

	var cur_mult: float = ultra_turbo_multiplier if Input.is_key_pressed(KEY_ALT) else (turbo_multiplier if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	_telemetry_label.text = (
		"SHOWCASE MUNDO PROCEDURAL (NOISE + VORONOI · LOW-POLY)\n"
		+ "Seed: %d  |  FPS: %d  |  Chunks: LOD0=%d  LOD1=%d\n" % [seed_val, Engine.get_frames_per_second(), lod0_n, lod1_n]
		+ "Pos: (%.0f, %.0f, %.0f)  |  Mar: +%.0fm  |  Chão: %.1fm  |  Teto: %s\n" % [p.x, p.y, p.z, TerrainSampler.SEA_LEVEL_Y, floor_y, ceil_str]
		+ "Bioma: %s (Tier %d)  |  Vizinho: %s (%d%%)\n" % [biome_str, tier, sec_str, blend_pct]
		+ "Modificador: %s  |  Vel: %d m/s  |  Pós-Proc: %s\n" % [
			arch_str,
			int(base_fly_speed * cur_mult),
			"SUSPENSE (ON)" if _suspense_fog_preview else "OFF (LIMPO)",
		]
		+ "------------------------------------------------------------\n"
		+ "[WASD] Voar  [Espaço/E] Subir  [Ctrl/Q] Descer  [Shift] Turbo  [Alt] Ultra  [Scroll] Vel.\n"
		+ "[F] Fog/Pós  [G] Wireframe  [B] Superfície Mar  [L] Farol  [R] Seed  [X] Excalibur  [Home] Bunker\n"
		+ "[1-9,0,-] 11 Biomas: 1:Algas 2:Ilhas 3:Cascos 4:Glacial 5:Cristal 6:Biotóxico 7:Fungos 8:Eletro 9:Lava 0:Picos -:Vazio\n"
		+ "[F1-F8] Relevos: F1:Flat F2:Cânion F3:Caverna F4:Coral F5:Montanhas F6:Seamount F7:Ilhas F8:Monólitos"
	)
