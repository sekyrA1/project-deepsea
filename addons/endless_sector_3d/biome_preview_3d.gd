@tool
class_name BiomePreview3D
extends Node3D
## Ferramenta visual @tool leve e progressiva para testar qualquer AbyssalBiomeDefinition (.tres) ao vivo!
## - No Editor: usa debounce (0.12s) + 1 chunk/frame + modo puramente visual (zero travamento, zero erros!).
## - Em Play (F6): permite trocar entre todos os biomas do biome_registry.tres com [<- / ->] ou [Tab]
##   e voar livremente com WASD + botao direito do mouse!

const TerrainSampler := preload("res://addons/endless_sector_3d/abyssal_terrain_sampler.gd")
const TerrainChunk := preload("res://addons/endless_sector_3d/abyssal_terrain_chunk_3d.gd")
const DEFAULT_REGISTRY_PATH: String = "res://game/submarine_coop/data/biomes/biome_registry.tres"

@export var biome_registry: AbyssalBiomeRegistry = null

@export var biome_definition: AbyssalBiomeDefinition = null:
	set(v):
		if biome_definition == v:
			return
		biome_definition = v
		_schedule_rebuild()

@export var preview_seed: int = 4242:
	set(v):
		if preview_seed == v:
			return
		preview_seed = v
		_schedule_rebuild()

@export_range(0, 2, 1) var grid_radius: int = 1:
	set(v):
		if grid_radius == v:
			return
		grid_radius = v
		_schedule_rebuild()

@export var spawn_entities_at_runtime: bool = true
@export var disable_enemies: bool = true:
	set(v):
		disable_enemies = v
		if not Engine.is_editor_hint():
			_schedule_rebuild()

@export var disable_hazards: bool = false:
	set(v):
		disable_hazards = v
		if not Engine.is_editor_hint():
			_schedule_rebuild()

@export var world_environment: WorldEnvironment = null
@export var directional_light: DirectionalLight3D = null

@export var rebuild_now: bool = false:
	set(v):
		rebuild_now = false
		if v and is_inside_tree():
			rebuild_preview(false)

var _chunks_root: Node3D = null
var _sampler: TerrainSampler = null
var _volumetric_rays: BiomeVolumetricRays3D = null
var _pending_cells: Array[Vector2i] = []
var _chunks_with_spawns: Array[TerrainChunk] = []
var _debounce_remaining: float = -1.0

# Controles em runtime (Play / F6)
var _registry_biomes: Array[AbyssalBiomeDefinition] = []
var _active_biome_index: int = 0
var _hud_label: Label = null
var _fly_cam: Camera3D = null
var _cam_yaw: float = 0.0
var _cam_pitch: float = -0.55
var _mouse_look: bool = false


func _ready() -> void:
	if not Engine.is_editor_hint():
		_setup_runtime_controls()
	rebuild_preview(false)


func _schedule_rebuild() -> void:
	if not is_inside_tree():
		return
	_pending_cells.clear()
	_chunks_with_spawns.clear()
	_debounce_remaining = 0.12 if Engine.is_editor_hint() else 0.02


func _process(delta: float) -> void:
	if _debounce_remaining >= 0.0:
		_debounce_remaining -= delta
		if _debounce_remaining < 0.0:
			rebuild_preview(false)

	# Constroi no maximo 1 chunk por frame (zero congelamento no Editor ou em Play!)
	if not _pending_cells.is_empty() and _chunks_root != null and is_instance_valid(_chunks_root) and _sampler != null:
		var cell: Vector2i = _pending_cells.pop_front()
		_build_single_preview_chunk(cell, not Engine.is_editor_hint())

	# Em runtime, drena entidades diferidas suavemente (3 por frame)
	if not Engine.is_editor_hint() and not _chunks_with_spawns.is_empty():
		var budget: int = 3
		var idx: int = 0
		while idx < _chunks_with_spawns.size() and budget > 0:
			var ch: TerrainChunk = _chunks_with_spawns[idx]
			if ch == null or not is_instance_valid(ch) or not ch.has_pending_spawns():
				_chunks_with_spawns.remove_at(idx)
				continue
			budget -= ch.process_deferred_spawns(budget, 0)
			if not ch.has_pending_spawns():
				_chunks_with_spawns.remove_at(idx)
			else:
				idx += 1

	if not Engine.is_editor_hint():
		_tick_fly_camera(delta)


func rebuild_preview(build_immediate: bool = false) -> void:
	_debounce_remaining = -1.0
	_pending_cells.clear()
	_chunks_with_spawns.clear()

	if _chunks_root != null and is_instance_valid(_chunks_root):
		var old_root: Node3D = _chunks_root
		_chunks_root = null
		if old_root.get_parent() != null:
			old_root.get_parent().remove_child(old_root)
		old_root.queue_free()

	_chunks_root = Node3D.new()
	_chunks_root.name = "PreviewChunks"
	add_child(_chunks_root)

	if biome_definition == null:
		return

	var single_list: Array[AbyssalBiomeDefinition] = [biome_definition]
	_sampler = TerrainSampler.new(preview_seed, single_list, null)
	_sampler._stamps.clear()
	_apply_preview_atmosphere(biome_definition)
	_update_hud_text()

	# Ordena do centro (0,0) para fora para resposta visual imediata
	var cells: Array[Vector2i] = []
	for dx: int in range(-grid_radius, grid_radius + 1):
		for dz: int in range(-grid_radius, grid_radius + 1):
			cells.append(Vector2i(dx, dz))
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.length_squared() < b.length_squared()
	)

	if build_immediate:
		for c in cells:
			_build_single_preview_chunk(c, false)
	else:
		# Constroi o chunk central imediatamente e enfileira o anel externo (1 por frame)
		if not cells.is_empty():
			var first_cell: Vector2i = cells.pop_front()
			_build_single_preview_chunk(first_cell, not Engine.is_editor_hint())
		_pending_cells = cells


func _build_single_preview_chunk(cell: Vector2i, defer_ents: bool) -> void:
	if _chunks_root == null or not is_instance_valid(_chunks_root) or _sampler == null:
		return
	var chunk := TerrainChunk.new()
	chunk.name = "PreviewChunk_%d_%d" % [cell.x, cell.y]
	_chunks_root.add_child(chunk)
	var cell_seed: int = preview_seed ^ (cell.x * 73856093) ^ (cell.y * 19349663)
	var visual_only: bool = Engine.is_editor_hint() or not spawn_entities_at_runtime
	chunk.build_chunk(
		cell,
		0,
		_sampler,
		cell_seed,
		{},
		true,
		false,
		disable_enemies,
		disable_hazards,
		defer_ents,
		visual_only
	)
	if not visual_only and chunk.has_pending_spawns():
		_chunks_with_spawns.append(chunk)


func _apply_preview_atmosphere(b: AbyssalBiomeDefinition) -> void:
	if world_environment != null and world_environment.environment != null:
		var env: Environment = world_environment.environment
		env.background_color = b.background_color
		env.ambient_light_color = b.ambient_light_color
		env.ambient_light_energy = maxf(0.32, b.ambient_light_energy * 2.0)
		env.fog_light_color = b.fog_light_color
		env.fog_density = b.fog_density * 0.45
		env.volumetric_fog_enabled = b.use_volumetric_fog
		env.volumetric_fog_density = (b.volumetric_fog_density * 0.72) if b.use_volumetric_fog else 0.0
		env.volumetric_fog_albedo = b.volumetric_fog_albedo
		env.volumetric_fog_emission = b.volumetric_fog_emission
		env.volumetric_fog_anisotropy = b.volumetric_fog_anisotropy
		env.volumetric_fog_length = b.volumetric_fog_length
		env.volumetric_fog_detail_spread = b.volumetric_fog_detail_spread
		env.volumetric_fog_ambient_inject = b.volumetric_fog_ambient_inject
		env.volumetric_fog_sky_affect = b.volumetric_fog_sky_affect
	if directional_light != null:
		directional_light.light_color = b.directional_light_color
		directional_light.light_energy = maxf(0.38, b.directional_light_energy * 2.5)

	if _volumetric_rays == null or not is_instance_valid(_volumetric_rays):
		_volumetric_rays = BiomeVolumetricRays3D.new()
		_volumetric_rays.name = "PreviewVolumetricRays"
		add_child(_volumetric_rays)
	_volumetric_rays.apply_biome_rays(
		Vector3(0.0, b.target_seabed_depth + 18.0, 0.0),
		b.use_low_cost_god_rays,
		b.god_ray_color,
		b.god_ray_intensity,
		b.god_ray_count,
		1.0
	)


func _setup_runtime_controls() -> void:
	if biome_registry == null and ResourceLoader.exists(DEFAULT_REGISTRY_PATH):
		biome_registry = load(DEFAULT_REGISTRY_PATH) as AbyssalBiomeRegistry
	if biome_registry != null:
		_registry_biomes = biome_registry.get_active_biomes()
		for i: int in range(_registry_biomes.size()):
			if biome_definition != null and _registry_biomes[i].biome_id == biome_definition.biome_id:
				_active_biome_index = i
				break

	var parent_n: Node = get_parent()
	if parent_n != null:
		_fly_cam = parent_n.find_child("PreviewCamera3D", true, false) as Camera3D
		if _fly_cam != null:
			_cam_yaw = _fly_cam.rotation.y
			_cam_pitch = _fly_cam.rotation.x

	var layer := CanvasLayer.new()
	layer.name = "BiomePreviewHUD"
	add_child(layer)
	_hud_label = Label.new()
	_hud_label.position = Vector2(18, 16)
	_hud_label.add_theme_font_size_override(&"font_size", 18)
	layer.add_child(_hud_label)
	_update_hud_text()


func _update_hud_text() -> void:
	if _hud_label == null or biome_definition == null:
		return
	var mods_n: int = biome_definition.terrain_modifiers.size()
	var surf_n: int = biome_definition.surface_rules.size()
	var props_n: int = biome_definition.prop_layers.size()
	var sp_n: int = biome_definition.feature_spawners.size()
	var vfog_str: String = "ON (%.3f)" % biome_definition.volumetric_fog_density if biome_definition.use_volumetric_fog else "OFF (Low-Cost)"
	var rays_str: String = "ON (%d)" % biome_definition.god_ray_count if biome_definition.use_low_cost_god_rays else "OFF"
	_hud_label.text = "[%d/%d] %s (%s)\nMods:%d  Surface:%d  Props:%d  Spawners:%d  |  VFog: %s  |  GodRays: %s\n[<- / -> ou Tab] Trocar Bioma  |  [WASD + Botao Dir. Mouse] Voar" % [
		_active_biome_index + 1,
		maxi(1, _registry_biomes.size()),
		biome_definition.display_name,
		String(biome_definition.biome_id),
		mods_n, surf_n, props_n, sp_n,
		vfog_str, rays_str
	]


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_mouse_look = mb.pressed
	elif event is InputEventMouseMotion and _mouse_look and _fly_cam != null:
		var mm := event as InputEventMouseMotion
		_cam_yaw -= mm.relative.x * 0.004
		_cam_pitch = clampf(_cam_pitch - mm.relative.y * 0.004, -1.45, 1.45)
		_fly_cam.rotation = Vector3(_cam_pitch, _cam_yaw, 0.0)
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and not _registry_biomes.is_empty():
			if k.keycode == KEY_RIGHT or k.keycode == KEY_TAB:
				_active_biome_index = (_active_biome_index + 1) % _registry_biomes.size()
				biome_definition = _registry_biomes[_active_biome_index]
			elif k.keycode == KEY_LEFT:
				_active_biome_index = posmod(_active_biome_index - 1, _registry_biomes.size())
				biome_definition = _registry_biomes[_active_biome_index]


func _tick_fly_camera(delta: float) -> void:
	if _fly_cam == null or not is_instance_valid(_fly_cam):
		return
	var dir := Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		dir -= _fly_cam.global_basis.z
	if Input.is_key_pressed(KEY_S):
		dir += _fly_cam.global_basis.z
	if Input.is_key_pressed(KEY_A):
		dir -= _fly_cam.global_basis.x
	if Input.is_key_pressed(KEY_D):
		dir += _fly_cam.global_basis.x
	if Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_SPACE):
		dir += Vector3.UP
	if Input.is_key_pressed(KEY_Q):
		dir -= Vector3.UP
	if dir.length_squared() > 0.001:
		var speed: float = 110.0 if Input.is_key_pressed(KEY_SHIFT) else 48.0
		_fly_cam.global_position += dir.normalized() * speed * delta
