class_name EndlessSectorDirector3D
extends Node
## Diretor de mundo infinito 3D baseado em streaming de chunks, 4+ biomas ciclicos e ilhas/estacoes de quest.
## Substitui o limite finito de rota por streaming espacial 3D continuo em qualquer direcao e profundidade,
## mantendo a Doca Inicial (Bunker) e ilhas de missao ativas protegidas contra reciclagem.

signal sector_generated(sector_index: int, total_length: float)
signal boss_spawned(boss_node: Node)
signal boss_defeated(sector_index: int)
signal next_island_entered(next_sector: int)
signal biome_changed(biome_id: StringName, biome_name: String, difficulty_tier: int)
signal quest_island_spawned(island: QuestIsland, quest_index: int)
signal chunk_streamed(cell: Vector3i, biome_id: StringName)
signal chunk_recycled(cell: Vector3i)

const BiomeDef := preload("res://addons/endless_sector_3d/abyssal_biome_definition.gd")
const BiomeCatalog := preload("res://addons/endless_sector_3d/abyssal_biome_catalog.gd")
const QuestIsland := preload("res://addons/endless_sector_3d/procedural_quest_island_3d.gd")
const TerrainSampler := preload("res://addons/endless_sector_3d/abyssal_terrain_sampler.gd")
const TerrainChunk := preload("res://addons/endless_sector_3d/abyssal_terrain_chunk_3d.gd")
const OCEAN_SURFACE_SHADER: Shader = preload("res://assets/shaders/abyssal_ocean_surface.gdshader")

const CHUNK_SIZE_XZ: float = 110.0
const CHUNK_SIZE_Y: float = 64.0
const BUNKER_LENGTH_Z: float = 90.0
const BUNKER_ANCHOR_CELL: Vector3i = Vector3i(0, 0, 0)
const SCENE_BOSS_KRAKEN_PATH: String = "res://game/submarine_coop/creatures/creature_boss_kraken.tscn"
const SCENE_BOSS_CORE_PATH: String = "res://game/submarine_coop/items/item_boss_core.tscn"
const DEFAULT_BIOME_REGISTRY_PATH: String = "res://game/submarine_coop/data/biomes/biome_registry.tres"

@export var biome_registry: AbyssalBiomeRegistry = null
@export var bunker_chunk_scene: PackedScene
@export var route_chunk_scenes: Array[PackedScene] = []
@export var boss_chunk_scene: PackedScene
@export var boss_creature_scene: PackedScene
@export var boss_trophy_scene: PackedScene
@export var loot_pool: Array[PackedScene] = []
@export var enemy_pool: Array[PackedScene] = []
@export var hazard_pool: Array[PackedScene] = []
@export var nest_pool: Array[PackedScene] = []
@export var tool_loot_pool: Array[PackedScene] = []

@export var chunks_parent: Node3D
@export var submarine: Node3D
@export var thruster: CraftThruster3D
@export var economy_manager: SectorEconomyManager
@export var quest_manager: SectorQuestManager
@export var session_manager: CoopSessionManager
@export var world_environment: WorldEnvironment
@export var directional_light: DirectionalLight3D

@export var require_quest_turn_in_for_next_station: bool = true
@export var disable_enemies: bool = false
@export var disable_hazards: bool = false
@export var base_route_chunks_count: int = 2
@export var max_route_chunks_count: int = 4
@export var world_seed_base: int = 4242
@export var near_lod_radius: int = 1
@export var far_lod_radius: int = 3
@export var recycle_radius: int = 4
@export var max_chunks_per_frame: int = 1
@export var frame_build_budget_ms: float = 3.5
@export var max_entities_per_frame: int = 3
@export var lod0_hysteresis_margin: int = 1
@export var atmosphere_sample_interval_sec: float = 0.25
@export var stream_radius_xz: int = 1
@export var stream_radius_y: int = 1
@export var recycle_radius_xz: int = 2
@export var recycle_radius_y: int = 2
@export var stream_interval_sec: float = 0.22
@export var atmosphere_transition_speed: float = 2.4
@export var enable_atmosphere_override: bool = true
@export var show_ocean_surface: bool = true

var active_world_seed: int = 4242
var current_biome_id: StringName = BiomeCatalog.ID_RUST_KELP
var current_biome_name: String = "Fenda de Algas Enferrujadas"
var current_archetype: int = BiomeDef.TerrainArchetype.FLAT
var current_difficulty_tier: int = 1
var terrain_sampler: TerrainSampler = null

var _biomes: Array[BiomeDef] = []
var _streamed_chunks: Dictionary = {} # Vector2i -> AbyssalTerrainChunk3D
var _pending_chunk_queue: Array[Dictionary] = [] # [{cell: Vector2i, lod: int, force_rebuild: bool}]
var _pending_chunk_keys: Dictionary = {} # Vector2i -> int (target lod)
var _visited_loot_cells: Dictionary = {} # Vector2i -> bool
var _quest_islands: Dictionary = {} # int (quest_index) -> ProceduralQuestIsland3D
var _scene_cache: Dictionary = {} # String -> PackedScene
var _active_chunks: Array[Node] = []
var _active_dynamic_nodes: Array[Node] = []
var _active_boss: Node = null
var _active_trophy: Node = null
var _bunker_chunk: Node3D = null
var _departure_barrier: Node = null
var _next_gate_beacon: SonarBeacon3D = null
var _current_route_picks: PackedInt32Array = PackedInt32Array()
var _current_sector_seed: int = 0
var _is_boss_defeated_in_sector: bool = false
var _transition_lock: bool = false

var _last_sub_cell_xz: Vector2i = Vector2i(999999, 999999)
var _chunks_with_pending_spawns: Array[TerrainChunk] = []
var _atmo_sample_accum: float = 999.0
var _cached_atmo_sample: Dictionary = {}
var _cached_atmo_pos: Vector3 = Vector3(999999.0, 0.0, 999999.0)
var _stream_timer: float = 0.0
var _creature_sync_timer: float = 0.0
var _env_effect_time: float = 0.0
var _env_duplicated: bool = false
var _fallback_chunks_root: Node3D = null
var _ocean_surface_mesh: MeshInstance3D = null
var _volumetric_rays: BiomeVolumetricRays3D = null


func _ready() -> void:
	add_to_group(&"sector_directors")
	_load_biomes_from_registry()
	active_world_seed = world_seed_base if world_seed_base != 0 else 4242
	terrain_sampler = TerrainSampler.new(active_world_seed, _biomes, biome_registry)

	if economy_manager == null:
		for n in get_tree().get_nodes_in_group(&"economy_managers"):
			economy_manager = n as SectorEconomyManager
			break
	if quest_manager == null:
		for n in get_tree().get_nodes_in_group(&"quest_managers"):
			quest_manager = n as SectorQuestManager
			break
	if session_manager == null:
		for n in get_tree().get_nodes_in_group(&"session_managers"):
			session_manager = n as CoopSessionManager
			break

	if quest_manager != null:
		if not quest_manager.quest_updated.is_connected(_on_quest_updated):
			quest_manager.quest_updated.connect(_on_quest_updated)
		if not quest_manager.quest_accepted.is_connected(_on_quest_accepted):
			quest_manager.quest_accepted.connect(_on_quest_accepted)

	if session_manager != null:
		if not session_manager.session_started.is_connected(_on_session_started):
			session_manager.session_started.connect(_on_session_started)
		if not session_manager.peer_joined.is_connected(_on_peer_joined):
			session_manager.peer_joined.connect(_on_peer_joined)

	_resolve_environment_nodes()
	_ensure_ocean_surface()

	if _is_authoritative():
		call_deferred(&"generate_current_sector")


func _load_biomes_from_registry() -> void:
	if biome_registry == null and ResourceLoader.exists(DEFAULT_BIOME_REGISTRY_PATH):
		biome_registry = load(DEFAULT_BIOME_REGISTRY_PATH) as AbyssalBiomeRegistry
	if biome_registry != null:
		var reg_biomes: Array[BiomeDef] = biome_registry.get_active_biomes()
		if not reg_biomes.is_empty():
			_biomes = reg_biomes
			return
	_biomes = BiomeCatalog.create_default_biomes()


func _ensure_ocean_surface() -> void:
	if not show_ocean_surface:
		return
	if _ocean_surface_mesh != null and is_instance_valid(_ocean_surface_mesh):
		return
	var plane := PlaneMesh.new()
	plane.size = Vector2(1800.0, 1800.0)
	plane.subdivide_width = 64
	plane.subdivide_depth = 64
	var mat := ShaderMaterial.new()
	mat.shader = OCEAN_SURFACE_SHADER
	_ocean_surface_mesh = MeshInstance3D.new()
	_ocean_surface_mesh.name = "OceanSurfacePlane"
	_ocean_surface_mesh.mesh = plane
	_ocean_surface_mesh.material_override = mat
	_ocean_surface_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ocean_surface_mesh.position = Vector3(0.0, TerrainSampler.SEA_LEVEL_Y, 0.0)
	var parent_target: Node = get_parent() if get_parent() is Node3D else self
	parent_target.add_child.call_deferred(_ocean_surface_mesh)


func _ensure_volumetric_rays() -> void:
	if _volumetric_rays != null and is_instance_valid(_volumetric_rays):
		return
	if not is_inside_tree():
		return
	_volumetric_rays = BiomeVolumetricRays3D.new()
	_volumetric_rays.name = "BiomeVolumetricRays"
	var parent_target: Node = get_parent() if get_parent() is Node3D else self
	parent_target.add_child(_volumetric_rays)


func set_ocean_surface_visible(vis: bool) -> void:
	show_ocean_surface = vis
	if _ocean_surface_mesh != null and is_instance_valid(_ocean_surface_mesh):
		_ocean_surface_mesh.visible = vis


func _update_ocean_surface_position() -> void:
	if _ocean_surface_mesh == null or not is_instance_valid(_ocean_surface_mesh):
		return
	_ocean_surface_mesh.visible = show_ocean_surface
	if not show_ocean_surface:
		return
	var ref_pos: Vector3 = _get_reference_position()
	var snap: float = 1800.0 / 64.0
	var sx: float = floorf(ref_pos.x / snap) * snap
	var sz: float = floorf(ref_pos.z / snap) * snap
	_ocean_surface_mesh.global_position = Vector3(sx, TerrainSampler.SEA_LEVEL_Y, sz)


func _process(delta: float) -> void:
	_env_effect_time += delta
	_update_ocean_surface_position()
	_update_atmosphere(delta, false)

	if _streamed_chunks.is_empty() and _pending_chunk_queue.is_empty():
		return

	_stream_timer += delta
	var cur_cell_xz: Vector2i = world_pos_to_cell_xz(_get_reference_position())
	if cur_cell_xz != _last_sub_cell_xz or _stream_timer >= stream_interval_sec:
		_stream_timer = 0.0
		_update_streaming(false)

	var frame_deadline_usec: int = Time.get_ticks_usec() + int(maxf(0.5, frame_build_budget_ms) * 1000.0)
	_process_chunk_build_queue(max_chunks_per_frame, frame_deadline_usec, true)
	_process_deferred_entity_spawns(max_entities_per_frame, frame_deadline_usec)

	if _is_authoritative() and _has_network_peers() and not multiplayer.get_peers().is_empty():
		_creature_sync_timer += delta
		if _creature_sync_timer >= 0.16:
			_creature_sync_timer = 0.0
			_broadcast_creature_transforms()


func _on_session_started(is_multiplayer: bool, is_host: bool) -> void:
	if is_multiplayer and not is_host:
		return
	if _streamed_chunks.is_empty():
		generate_current_sector()


func _on_peer_joined(peer_id: int) -> void:
	if not _is_authoritative() or not _has_network_peers():
		return
	var sec: int = economy_manager.sector_index if economy_manager != null else 1
	_rpc_sync_world_seed.rpc_id(
		peer_id,
		active_world_seed,
		sec,
		String(current_biome_id),
		current_difficulty_tier,
		_serialize_active_islands()
	)


func sync_world_seed(new_seed: int = -1) -> void:
	if not _is_authoritative():
		return
	if new_seed > 0:
		active_world_seed = new_seed
	if quest_manager != null:
		quest_manager.set_world_seed(active_world_seed)
	if _has_network_peers() and not multiplayer.get_peers().is_empty():
		var sec: int = economy_manager.sector_index if economy_manager != null else 1
		_rpc_sync_world_seed.rpc(
			active_world_seed,
			sec,
			String(current_biome_id),
			current_difficulty_tier,
			_serialize_active_islands()
		)


func generate_current_sector(world_seed_override: int = 0) -> void:
	if not _is_authoritative():
		return

	if world_seed_override != 0:
		active_world_seed = world_seed_override
	elif active_world_seed == 0:
		active_world_seed = world_seed_base if world_seed_base != 0 else 4242

	var sector_idx: int = economy_manager.sector_index if economy_manager != null else 1
	_current_sector_seed = active_world_seed + sector_idx * 9973

	_build_initial_world(sector_idx, active_world_seed, true)

	if quest_manager != null:
		quest_manager.set_world_seed(active_world_seed)
		quest_manager.reset_for_sector(sector_idx, "")
		if quest_manager.current_state == SectorQuestManager.QuestState.ACTIVE_HUNT:
			spawn_quest_island_for_active_quest()

	if _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_sync_world_seed.rpc(
			active_world_seed,
			sector_idx,
			String(current_biome_id),
			current_difficulty_tier,
			_serialize_active_islands()
		)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_world_seed(
	seed_val: int,
	sector_idx: int,
	biome_id_str: String,
	tier_val: int,
	island_descriptors: Array
) -> void:
	if multiplayer.is_server():
		return
	active_world_seed = seed_val if seed_val != 0 else world_seed_base
	_current_sector_seed = active_world_seed + sector_idx * 9973
	if not biome_id_str.is_empty():
		current_biome_id = StringName(biome_id_str)
	current_difficulty_tier = maxi(1, tier_val)

	if quest_manager != null:
		quest_manager.set_world_seed(active_world_seed)

	_build_initial_world(sector_idx, active_world_seed, false)
	_apply_island_descriptors(island_descriptors)
	_update_atmosphere(1.0, true)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_sector_layout(sector_idx: int, _picks: PackedInt32Array, sector_seed: int = 0) -> void:
	if multiplayer.is_server():
		return
	var resolved_seed: int = sector_seed if sector_seed != 0 else (world_seed_base + sector_idx * 9973)
	active_world_seed = resolved_seed
	_build_initial_world(sector_idx, resolved_seed, false)


func _build_initial_world(sector_idx: int, seed_val: int, is_authority: bool) -> void:
	_clear_sector()
	active_world_seed = seed_val
	_is_boss_defeated_in_sector = false
	_transition_lock = false
	_last_sub_cell_xz = Vector2i(999999, 999999)

	if terrain_sampler == null:
		terrain_sampler = TerrainSampler.new(active_world_seed, _biomes, biome_registry)
	else:
		terrain_sampler.configure(active_world_seed, _biomes, biome_registry)

	var parent_target: Node3D = _get_chunks_parent()

	# 1. Ancora fixa: Doca Inicial do Bunker em (0, 0, 0)
	if bunker_chunk_scene != null:
		var bunker := bunker_chunk_scene.instantiate() as Node3D
		if bunker != null:
			bunker.name = "ChunkBunkerStart"
			parent_target.add_child(bunker)
			bunker.global_position = Vector3.ZERO
			_bunker_chunk = bunker
			_active_chunks.append(bunker)
			if bunker is ModularRouteChunk3D:
				(bunker as ModularRouteChunk3D).grid_cell = BUNKER_ANCHOR_CELL
				(bunker as ModularRouteChunk3D).is_protected_anchor = true
			_departure_barrier = bunker.find_child("DepartureBarrier", true, false)
			_configure_station_decorators(bunker, sector_idx, active_world_seed)
			if not is_authority:
				_freeze_chunk_static_grabbables(bunker)

	# 2. Streaming inicial 2-aneis (LOD0 imediato ao redor do submarino; LOD1 enfileirado por frame)
	force_stream_update(true)
	_apply_departure_barrier_state()

	for sync_node in get_tree().get_nodes_in_group(&"coop_item_syncs"):
		if sync_node.has_method(&"clear_removed_static_ids"):
			sync_node.call(&"clear_removed_static_ids")
		if sync_node.has_method(&"scan_scene_grabbables"):
			sync_node.call_deferred(&"scan_scene_grabbables")

	sector_generated.emit(sector_idx, CHUNK_SIZE_XZ * 3.0)


func force_stream_update(snap_atmosphere: bool = false, build_all_immediate: bool = false) -> void:
	_update_streaming(true)
	if build_all_immediate:
		_process_chunk_build_queue(9999, 0, false)
		_process_deferred_entity_spawns(99999, 0)
	else:
		# Garante terreno+colisao LOD0 no boot/teleporte, diferindo entidades pesadas para os proximos frames
		_build_all_pending_lod0_now(true)
	_update_atmosphere(1.0, snap_atmosphere)


func _update_streaming(force_check: bool) -> void:
	var sub_pos: Vector3 = _get_reference_position()
	var sub_cell: Vector2i = world_pos_to_cell_xz(sub_pos)
	if not force_check and sub_cell == _last_sub_cell_xz and not _streamed_chunks.is_empty():
		return
	_last_sub_cell_xz = sub_cell

	var near_r: int = maxi(1, near_lod_radius)
	var keep_lod0_r: int = near_r + maxi(0, lod0_hysteresis_margin)
	var far_r: int = maxi(near_r + 1, far_lod_radius)
	var rec_r: int = maxi(far_r + 1, recycle_radius)

	# 1. Enfileira grade 2D (X, Z) com 2 aneis de LOD + histerese (evita destruir/recriar LOD0 na borda!)
	for dx: int in range(-far_r, far_r + 1):
		for dz: int in range(-far_r, far_r + 1):
			var target_cell := Vector2i(sub_cell.x + dx, sub_cell.y + dz)
			var cheb: int = maxi(absi(dx), absi(dz))
			var desired_lod: int = 0 if cheb <= near_r else 1
			var existing: TerrainChunk = _streamed_chunks.get(target_cell, null) as TerrainChunk
			if existing != null and existing.current_lod == 0 and desired_lod == 1 and cheb <= keep_lod0_r:
				continue
			if existing == null or existing.current_lod != desired_lod:
				_enqueue_chunk_build(target_cell, desired_lod, false)

	# 2. Recicla celulas alem do anel de histerese (preservando ilhas de missao ativas)
	var env_zones: Array = []
	if submarine != null:
		env_zones = submarine.find_children("*", "PhysicsEnvironmentZone3D", true, false)

	var to_recycle: Array[Vector2i] = []
	for raw_cell in _streamed_chunks.keys():
		var c: Vector2i = raw_cell as Vector2i
		if absi(c.x - sub_cell.x) <= rec_r and absi(c.y - sub_cell.y) <= rec_r:
			continue
		if _is_cell_xz_protected_by_quest(c):
			continue
		to_recycle.append(c)

	for rc in to_recycle:
		_recycle_cell_xz(rc, env_zones)

	# Ordena a fila por proximidade (LOD0 sempre antes de LOD1)
	_pending_chunk_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var la: int = int(a["lod"])
		var lb: int = int(b["lod"])
		if la != lb:
			return la < lb
		var ca: Vector2i = a["cell"] as Vector2i
		var cb: Vector2i = b["cell"] as Vector2i
		return ca.distance_squared_to(sub_cell) < cb.distance_squared_to(sub_cell)
	)


func _enqueue_chunk_build(cell: Vector2i, lod: int, force_rebuild: bool) -> void:
	if _pending_chunk_keys.has(cell):
		var prev_lod: int = int(_pending_chunk_keys[cell])
		if not force_rebuild and prev_lod <= lod:
			return
		for item in _pending_chunk_queue:
			if (item["cell"] as Vector2i) == cell:
				item["lod"] = mini(prev_lod, lod) if not force_rebuild else lod
				item["force_rebuild"] = bool(item["force_rebuild"]) or force_rebuild
				_pending_chunk_keys[cell] = int(item["lod"])
				return
	_pending_chunk_keys[cell] = lod
	_pending_chunk_queue.append({
		"cell": cell,
		"lod": lod,
		"force_rebuild": force_rebuild,
	})


func _build_all_pending_lod0_now(defer_entities: bool = true) -> void:
	var is_auth: bool = _is_authoritative()
	var remaining: Array[Dictionary] = []
	for item in _pending_chunk_queue:
		if int(item["lod"]) == 0:
			var c: Vector2i = item["cell"] as Vector2i
			_pending_chunk_keys.erase(c)
			_spawn_or_update_terrain_chunk(c, 0, is_auth, bool(item["force_rebuild"]), defer_entities)
		else:
			remaining.append(item)
	_pending_chunk_queue = remaining


func _process_chunk_build_queue(budget: int, deadline_usec: int = 0, defer_entities: bool = true) -> void:
	if _pending_chunk_queue.is_empty() or budget <= 0:
		return
	var is_auth: bool = _is_authoritative()
	var built: int = 0
	while built < budget and not _pending_chunk_queue.is_empty():
		if deadline_usec > 0 and built > 0 and Time.get_ticks_usec() >= deadline_usec:
			break
		var item: Dictionary = _pending_chunk_queue.pop_front() as Dictionary
		var c: Vector2i = item["cell"] as Vector2i
		_pending_chunk_keys.erase(c)
		_spawn_or_update_terrain_chunk(c, int(item["lod"]), is_auth, bool(item["force_rebuild"]), defer_entities)
		built += 1


func _process_deferred_entity_spawns(max_entities: int, deadline_usec: int = 0) -> void:
	if _chunks_with_pending_spawns.is_empty() or max_entities <= 0:
		return
	var remaining_budget: int = max_entities
	var idx: int = 0
	while idx < _chunks_with_pending_spawns.size() and remaining_budget > 0:
		if deadline_usec > 0 and remaining_budget < max_entities and Time.get_ticks_usec() >= deadline_usec:
			break
		var chunk: TerrainChunk = _chunks_with_pending_spawns[idx]
		if chunk == null or not is_instance_valid(chunk) or not chunk.has_pending_spawns():
			_chunks_with_pending_spawns.remove_at(idx)
			continue
		var ran: int = chunk.process_deferred_spawns(remaining_budget, deadline_usec)
		remaining_budget -= ran
		if not chunk.has_pending_spawns():
			_chunks_with_pending_spawns.remove_at(idx)
		else:
			idx += 1


func _spawn_or_update_terrain_chunk(
	cell: Vector2i,
	lod_level: int,
	spawn_server_entities: bool,
	force_rebuild: bool,
	defer_entities: bool = false
) -> TerrainChunk:
	if terrain_sampler == null:
		terrain_sampler = TerrainSampler.new(active_world_seed, _biomes)

	var chunk: TerrainChunk = _streamed_chunks.get(cell, null) as TerrainChunk
	if chunk != null and is_instance_valid(chunk):
		if chunk.current_lod == lod_level and not force_rebuild:
			return chunk
		var env_zones: Array = []
		if submarine != null:
			env_zones = submarine.find_children("*", "PhysicsEnvironmentZone3D", true, false)
		for dyn in chunk.get_owned_dynamic_nodes():
			_active_dynamic_nodes.erase(dyn)
		chunk.clear_all_content(env_zones)
	else:
		chunk = TerrainChunk.new()
		chunk.name = "TerrainChunk_%d_%d" % [cell.x, cell.y]
		_get_chunks_parent().add_child(chunk)
		_streamed_chunks[cell] = chunk
		_active_chunks.append(chunk)

	var center_w := Vector3(float(cell.x) * CHUNK_SIZE_XZ, 0.0, float(cell.y) * CHUNK_SIZE_XZ)
	var sample: Dictionary = terrain_sampler.sample_point(center_w.x, center_w.z)
	var biome: BiomeDef = sample.get("primary_biome", null) as BiomeDef
	var cell_seed: int = _compute_cell_seed(Vector3i(cell.x, 0, cell.y))

	var pools: Dictionary = {}
	var spawn_loot_now: bool = false
	if lod_level == 0:
		var b_loot: Array[PackedScene] = _resolve_biome_pool(biome.loot_scene_paths if biome != null else PackedStringArray(), loot_pool)
		var b_enemy: Array[PackedScene] = []
		if not disable_enemies:
			b_enemy = _resolve_biome_pool(biome.enemy_scene_paths if biome != null else PackedStringArray(), enemy_pool)
		var b_hazard: Array[PackedScene] = []
		if not disable_hazards:
			b_hazard = _resolve_biome_pool(biome.hazard_scene_paths if biome != null else PackedStringArray(), hazard_pool)
		var b_nest: Array[PackedScene] = []
		if not disable_enemies:
			b_nest = _resolve_biome_pool(biome.nest_scene_paths if biome != null else PackedStringArray(), nest_pool)
		var b_tool: Array[PackedScene] = _resolve_biome_pool(biome.tool_loot_scene_paths if biome != null else PackedStringArray(), tool_loot_pool)
		pools = {
			"loot": b_loot,
			"enemy": b_enemy,
			"hazard": b_hazard,
			"nest": b_nest,
			"tool": b_tool,
		}
		spawn_loot_now = spawn_server_entities and not _visited_loot_cells.has(cell)
		if spawn_loot_now:
			_visited_loot_cells[cell] = true

	chunk.build_chunk(
		cell,
		lod_level,
		terrain_sampler,
		cell_seed,
		pools,
		spawn_server_entities,
		spawn_loot_now,
		disable_enemies,
		disable_hazards,
		defer_entities
	)

	if lod_level == 0:
		if chunk.has_pending_spawns() and not _chunks_with_pending_spawns.has(chunk):
			_chunks_with_pending_spawns.append(chunk)
		_active_dynamic_nodes.append_array(chunk.get_owned_dynamic_nodes())
		if not disable_enemies and spawn_server_entities and biome != null and biome.has_boss_roaming:
			var rng := RandomNumberGenerator.new()
			rng.seed = cell_seed + 409
			if rng.randf() < 0.14 and not _has_nearby_boss(center_w, 220.0):
				var fy: float = float(sample["floor_y"])
				_spawn_roaming_leviathan_on_chunk(chunk, Vector3(center_w.x, fy + 14.0, center_w.z), int(sample["difficulty_tier"]))

	chunk_streamed.emit(Vector3i(cell.x, 0, cell.y), chunk.primary_biome_id)
	return chunk


func _recycle_cell_xz(cell: Vector2i, env_zones: Array) -> void:
	if not _streamed_chunks.has(cell):
		return
	var chunk: Node = _streamed_chunks[cell] as Node
	_streamed_chunks.erase(cell)
	_active_chunks.erase(chunk)
	if is_instance_valid(chunk):
		if chunk is TerrainChunk:
			var tc := chunk as TerrainChunk
			for dyn in tc.get_owned_dynamic_nodes():
				_active_dynamic_nodes.erase(dyn)
			tc.clear_all_content(env_zones)
		if chunk.get_parent() != null:
			chunk.get_parent().remove_child(chunk)
		chunk.queue_free()
	chunk_recycled.emit(Vector3i(cell.x, 0, cell.y))


func _restamp_affected_chunks(center: Vector3, outer_radius: float) -> void:
	var min_cx: int = floori((center.x - outer_radius - CHUNK_SIZE_XZ * 0.5) / CHUNK_SIZE_XZ)
	var max_cx: int = ceili((center.x + outer_radius + CHUNK_SIZE_XZ * 0.5) / CHUNK_SIZE_XZ)
	var min_cz: int = floori((center.z - outer_radius - CHUNK_SIZE_XZ * 0.5) / CHUNK_SIZE_XZ)
	var max_cz: int = ceili((center.z + outer_radius + CHUNK_SIZE_XZ * 0.5) / CHUNK_SIZE_XZ)
	for cx: int in range(min_cx, max_cx + 1):
		for cz: int in range(min_cz, max_cz + 1):
			var c := Vector2i(cx, cz)
			if _streamed_chunks.has(c):
				var existing: TerrainChunk = _streamed_chunks[c] as TerrainChunk
				if existing != null and is_instance_valid(existing):
					_enqueue_chunk_build(c, existing.current_lod, true)


func _on_quest_accepted(_sector_idx: int) -> void:
	if _is_authoritative():
		spawn_quest_island_for_active_quest()


func spawn_quest_island_for_active_quest() -> QuestIsland:
	if quest_manager == null:
		return null
	var q_idx: int = quest_manager.active_quest_index
	if _quest_islands.has(q_idx):
		var existing: Variant = _quest_islands[q_idx]
		if is_instance_valid(existing):
			return existing as QuestIsland

	var target_pos: Vector3 = quest_manager.target_world_position
	var sample: Dictionary = terrain_sampler.sample_point(target_pos.x, target_pos.z) if terrain_sampler != null else BiomeCatalog.sample_biome_at(target_pos, active_world_seed, _biomes)
	var biome: BiomeDef = sample.get("primary_biome", sample.get("primary", null)) as BiomeDef
	if quest_manager.target_biome_id != &"":
		var by_id: BiomeDef = BiomeCatalog.get_biome_by_id(_biomes, quest_manager.target_biome_id)
		if by_id != null:
			biome = by_id

	var island: QuestIsland = _create_and_register_island(
		q_idx,
		quest_manager.active_quest_seed,
		int(quest_manager.active_archetype),
		biome,
		quest_manager.target_island_name,
		target_pos,
		quest_manager.contract_tier,
		_is_authoritative(),
		quest_manager.field_objective_done
	)

	if _is_authoritative() and _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_spawn_quest_island.rpc(island.serialize_descriptor())

	return island


func _create_and_register_island(
	q_idx: int,
	q_seed: int,
	arch_val: int,
	biome: BiomeDef,
	title: String,
	world_pos: Vector3,
	tier: int,
	spawn_server_entities: bool,
	already_completed: bool
) -> QuestIsland:
	var island: QuestIsland = QuestIsland.new()
	var parent_target: Node3D = _get_chunks_parent()
	parent_target.add_child(island)

	if not island.island_objective_completed.is_connected(_on_island_objective_completed):
		island.island_objective_completed.connect(_on_island_objective_completed)
	if not island.island_boss_spawned.is_connected(_on_island_boss_spawned):
		island.island_boss_spawned.connect(_on_island_boss_spawned)
	if not island.island_boss_defeated.is_connected(_on_island_boss_defeated):
		island.island_boss_defeated.connect(_on_island_boss_defeated)

	island.configure_and_build(
		q_idx,
		q_seed,
		arch_val,
		biome,
		title,
		world_pos,
		tier,
		spawn_server_entities,
		null if disable_enemies else boss_creature_scene,
		not disable_enemies
	)
	if already_completed:
		island.set_objective_completed_visual(true)

	# Terrain Stamping suave para encaixar a ilha/estacao de missao no terreno continuo
	if terrain_sampler != null:
		var stamp_id := StringName("quest_%d" % q_idx)
		var outer_r: float = 68.0
		terrain_sampler.register_stamp(
			stamp_id,
			world_pos,
			28.0,
			outer_r,
			world_pos.y - 6.0,
			world_pos.y + 36.0,
			true
		)
		_restamp_affected_chunks(world_pos, outer_r)

	_quest_islands[q_idx] = island
	quest_island_spawned.emit(island, q_idx)
	return island


@rpc("authority", "call_remote", "reliable")
func _rpc_spawn_quest_island(desc: Dictionary) -> void:
	if multiplayer.is_server():
		return
	_spawn_island_from_descriptor(desc)


func _spawn_island_from_descriptor(desc: Dictionary) -> void:
	var q_idx: int = int(desc.get("quest_index", 1))
	if _quest_islands.has(q_idx) and is_instance_valid(_quest_islands[q_idx]):
		var existing := _quest_islands[q_idx] as QuestIsland
		if bool(desc.get("completed", false)):
			existing.set_objective_completed_visual(true)
		return
	var b_id: StringName = StringName(str(desc.get("biome_id", "rust_kelp_shallows")))
	var biome: BiomeDef = BiomeCatalog.get_biome_by_id(_biomes, b_id)
	var pos: Vector3 = desc.get("pos", Vector3.ZERO) as Vector3
	_create_and_register_island(
		q_idx,
		int(desc.get("quest_seed", 4242)),
		int(desc.get("archetype", 0)),
		biome,
		str(desc.get("title", "Estação Relé")),
		pos,
		int(desc.get("tier", 1)),
		false,
		bool(desc.get("completed", false))
	)


func _apply_island_descriptors(descriptors: Array) -> void:
	for raw in descriptors:
		if raw is Dictionary:
			_spawn_island_from_descriptor(raw as Dictionary)


func _serialize_active_islands() -> Array:
	var out: Array = []
	for k in _quest_islands.keys():
		var island: Variant = _quest_islands[k]
		if is_instance_valid(island) and island is QuestIsland:
			out.append((island as QuestIsland).serialize_descriptor())
	return out


func _on_island_objective_completed(q_idx: int, _archetype: int, _world_pos: Vector3) -> void:
	if not _is_authoritative():
		return
	if quest_manager != null:
		quest_manager.notify_field_objective_completed(q_idx)


func _on_island_boss_spawned(boss_node: Node) -> void:
	_active_boss = boss_node
	boss_spawned.emit(boss_node)


func _on_island_boss_defeated(_q_idx: int, defeat_pos: Vector3) -> void:
	_on_boss_defeated(&"boss", defeat_pos)


func _on_boss_defeated(_id: StringName, defeat_pos: Vector3) -> void:
	if _is_boss_defeated_in_sector:
		return
	_is_boss_defeated_in_sector = true
	var sector_idx: int = economy_manager.sector_index if economy_manager != null else 1

	var trophy: Node3D = _spawn_boss_trophy(defeat_pos)
	_active_trophy = trophy
	if _next_gate_beacon != null:
		_next_gate_beacon.is_active = true
		_next_gate_beacon.label = "Troféu / Retornar à Estação"

	if quest_manager != null:
		quest_manager.notify_boss_defeated(trophy)

	boss_defeated.emit(sector_idx)


func _spawn_boss_trophy(spawn_pos: Vector3) -> Node3D:
	var trophy_scene: PackedScene = boss_trophy_scene
	if trophy_scene == null and ResourceLoader.exists(SCENE_BOSS_CORE_PATH):
		trophy_scene = load(SCENE_BOSS_CORE_PATH) as PackedScene
	if trophy_scene == null:
		return null
	var trophy := trophy_scene.instantiate() as Node3D
	if trophy == null:
		return null
	trophy.set_meta(&"_dynamic_sync", true)
	var parent_target: Node = get_tree().current_scene
	if parent_target == null:
		parent_target = get_parent()
	if parent_target == null:
		parent_target = self
	parent_target.add_child(trophy)
	trophy.global_position = spawn_pos + Vector3(0.0, 0.5, 0.0)
	if trophy is RigidBody3D:
		var rb := trophy as RigidBody3D
		rb.gravity_scale = 0.04
		rb.linear_damp = 2.5
	return trophy


func advance_to_next_island() -> bool:
	if _transition_lock or not _is_authoritative():
		return false
	if require_quest_turn_in_for_next_station and quest_manager != null and not quest_manager.is_next_station_unlocked():
		return false
	_transition_lock = true

	if economy_manager != null:
		economy_manager.advance_sector(0)

	var next_sec: int = economy_manager.sector_index if economy_manager != null else (quest_manager.current_sector + 1 if quest_manager != null else 2)
	_is_boss_defeated_in_sector = false
	_active_boss = null
	_active_trophy = null

	# Limpa ilhas de contratos anteriores ja concluidos para manter o mundo leve em partidas infinitas
	_cleanup_completed_quest_islands()

	if submarine != null:
		var dist_from_dock: float = submarine.global_position.distance_to(Vector3(0.0, 2.0, 0.0))
		if dist_from_dock > 52.0:
			var prev_sub_pos: Vector3 = submarine.global_position
			var target_pos := Vector3(0.0, 2.0, 0.0)
			var delta: Vector3 = target_pos - prev_sub_pos
			submarine.global_position = target_pos
			submarine.global_rotation = Vector3.ZERO
			if thruster != null:
				thruster.velocity = Vector3.ZERO
				thruster.angular_velocity_y = 0.0
			for z in submarine.find_children("*", "PhysicsEnvironmentZone3D", true, false):
				var zone := z as PhysicsEnvironmentZone3D
				zone.carry_occupants(delta, target_pos, 0.0)
			if _has_network_peers() and not multiplayer.get_peers().is_empty():
				_rpc_sync_craft_jump.rpc(delta, target_pos)

	if _bunker_chunk != null and is_instance_valid(_bunker_chunk):
		_configure_station_decorators(_bunker_chunk, next_sec, active_world_seed)

	if quest_manager != null:
		quest_manager.reset_for_sector(next_sec, "")

	force_stream_update(false)
	_apply_departure_barrier_state()

	if _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_sync_tier_advance.rpc(next_sec)

	_transition_lock = false
	next_island_entered.emit(next_sec)
	sector_generated.emit(next_sec, CHUNK_SIZE_XZ * 3.0)
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_tier_advance(next_sec: int) -> void:
	if multiplayer.is_server():
		return
	_is_boss_defeated_in_sector = false
	_active_boss = null
	_active_trophy = null
	_cleanup_completed_quest_islands()
	if _bunker_chunk != null and is_instance_valid(_bunker_chunk):
		_configure_station_decorators(_bunker_chunk, next_sec, active_world_seed)
	force_stream_update(false)
	_apply_departure_barrier_state()


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_craft_jump(delta: Vector3, target_pos: Vector3) -> void:
	if multiplayer.is_server() or submarine == null:
		return
	submarine.global_position = target_pos
	submarine.global_rotation = Vector3.ZERO
	for z in submarine.find_children("*", "PhysicsEnvironmentZone3D", true, false):
		(z as PhysicsEnvironmentZone3D).carry_occupants(delta, target_pos, 0.0)


func _cleanup_completed_quest_islands() -> void:
	var to_remove: Array[int] = []
	for raw_k in _quest_islands.keys():
		var k: int = int(raw_k)
		var island: Variant = _quest_islands[k]
		if not is_instance_valid(island) or (island is QuestIsland and (island as QuestIsland).is_objective_completed):
			to_remove.append(k)
	for k in to_remove:
		var island: Variant = _quest_islands[k]
		_quest_islands.erase(k)
		if terrain_sampler != null:
			terrain_sampler.remove_stamp(StringName("quest_%d" % k))
		if is_instance_valid(island):
			(island as Node).queue_free()


func _on_quest_updated(_state: int, _title: String, _objective: String, _coords: String) -> void:
	_apply_departure_barrier_state()


func _apply_departure_barrier_state() -> void:
	if _departure_barrier == null or not is_instance_valid(_departure_barrier):
		return
	var unlocked: bool = quest_manager == null or quest_manager.is_departure_unlocked()
	if _departure_barrier is Node3D:
		(_departure_barrier as Node3D).visible = not unlocked
	for col in _departure_barrier.find_children("*", "CollisionShape3D", true, false):
		if col is CollisionShape3D:
			(col as CollisionShape3D).disabled = unlocked


func _configure_station_decorators(bunker_root: Node, sector_idx: int, sector_seed: int) -> void:
	for node in bunker_root.find_children("*", "Node", true, false):
		if node.has_method(&"configure_station"):
			node.call(&"configure_station", sector_idx, sector_seed)


func _freeze_chunk_static_grabbables(chunk: Node) -> void:
	for node in chunk.find_children("*", "Grabbable3D", true, false):
		if node is Grabbable3D:
			(node as Grabbable3D).set_network_proxy(true)


func _clear_sector() -> void:
	_departure_barrier = null
	_next_gate_beacon = null
	_active_boss = null
	_active_trophy = null
	_bunker_chunk = null
	var env_zones: Array = []
	if submarine != null:
		env_zones = submarine.find_children("*", "PhysicsEnvironmentZone3D", true, false)

	for dyn in _active_dynamic_nodes:
		if not is_instance_valid(dyn):
			continue
		if _is_item_retained_by_crew(dyn, env_zones):
			continue
		dyn.queue_free()
	_active_dynamic_nodes.clear()

	for ch in _active_chunks:
		if is_instance_valid(ch):
			if ch is TerrainChunk:
				(ch as TerrainChunk).clear_all_content(env_zones)
			elif ch is ModularRouteChunk3D:
				(ch as ModularRouteChunk3D).clear_all_cell_content(env_zones)
			if ch.get_parent() != null:
				ch.get_parent().remove_child(ch)
			ch.queue_free()
	_active_chunks.clear()
	_streamed_chunks.clear()
	_pending_chunk_queue.clear()
	_pending_chunk_keys.clear()
	_chunks_with_pending_spawns.clear()
	_cached_atmo_sample.clear()
	_atmo_sample_accum = 999.0
	_visited_loot_cells.clear()
	if terrain_sampler != null:
		terrain_sampler.clear_dynamic_stamps()

	for raw_k in _quest_islands.keys():
		var isl: Variant = _quest_islands[raw_k]
		if is_instance_valid(isl):
			(isl as Node).queue_free()
	_quest_islands.clear()


func _is_item_retained_by_crew(node: Node, env_zones: Array) -> bool:
	for child in node.get_children():
		if child is Grabbable3D and (child as Grabbable3D).current_holder != null:
			return true
	for z in env_zones:
		if z is PhysicsEnvironmentZone3D and (z as PhysicsEnvironmentZone3D).occupants.has(node):
			return true
	return false


func _update_atmosphere(delta: float, snap_immediate: bool) -> void:
	_resolve_environment_nodes()
	if _biomes.is_empty():
		return

	var ref_pos: Vector3 = _get_reference_position()
	_atmo_sample_accum += delta
	if snap_immediate or _cached_atmo_sample.is_empty() or _atmo_sample_accum >= atmosphere_sample_interval_sec or ref_pos.distance_squared_to(_cached_atmo_pos) > 36.0:
		_atmo_sample_accum = 0.0
		_cached_atmo_pos = ref_pos
		_cached_atmo_sample = terrain_sampler.sample_point(ref_pos.x, ref_pos.z) if terrain_sampler != null else BiomeCatalog.sample_biome_at(ref_pos, active_world_seed, _biomes)
	var sample: Dictionary = _cached_atmo_sample
	var primary: BiomeDef = sample.get("primary_biome", sample.get("primary", null)) as BiomeDef
	var secondary: BiomeDef = sample.get("secondary_biome", sample.get("secondary", null)) as BiomeDef
	if primary == null:
		return

	var blend_w: float = float(sample.get("biome_blend", sample.get("blend", 0.0)))
	var tier: int = int(sample.get("difficulty_tier", 1))
	current_archetype = int(sample.get("archetype", BiomeDef.TerrainArchetype.FLAT))
	if secondary == null:
		secondary = primary

	var target_bg: Color = primary.background_color.lerp(secondary.background_color, blend_w)
	var target_amb_col: Color = primary.ambient_light_color.lerp(secondary.ambient_light_color, blend_w)
	var target_amb_energy: float = lerpf(primary.ambient_light_energy, secondary.ambient_light_energy, blend_w)
	var target_fog_col: Color = primary.fog_light_color.lerp(secondary.fog_light_color, blend_w)
	var target_fog_dens: float = lerpf(primary.get_tier_scaled_fog_density(tier), secondary.get_tier_scaled_fog_density(tier), blend_w)
	var target_vfog_dens: float = lerpf(primary.get_tier_scaled_volumetric_density(tier), secondary.get_tier_scaled_volumetric_density(tier), blend_w)
	var target_vfog_alb: Color = primary.volumetric_fog_albedo.lerp(secondary.volumetric_fog_albedo, blend_w)
	var target_vfog_emi: Color = primary.volumetric_fog_emission.lerp(secondary.volumetric_fog_emission, blend_w)
	var target_vfog_aniso: float = lerpf(primary.volumetric_fog_anisotropy, secondary.volumetric_fog_anisotropy, blend_w)
	var target_vfog_len: float = lerpf(primary.volumetric_fog_length, secondary.volumetric_fog_length, blend_w)
	var target_vfog_spread: float = lerpf(primary.volumetric_fog_detail_spread, secondary.volumetric_fog_detail_spread, blend_w)
	var target_vfog_amb: float = lerpf(primary.volumetric_fog_ambient_inject, secondary.volumetric_fog_ambient_inject, blend_w)
	var target_vfog_sky: float = lerpf(primary.volumetric_fog_sky_affect, secondary.volumetric_fog_sky_affect, blend_w)
	var target_dir_col: Color = primary.directional_light_color.lerp(secondary.directional_light_color, blend_w)
	var target_dir_energy: float = lerpf(primary.directional_light_energy, secondary.directional_light_energy, blend_w)

	var above_surface: bool = ref_pos.y > TerrainSampler.SEA_LEVEL_Y + 0.5
	var clear_ocean_view: bool = above_surface or _should_use_clear_ocean_view()
	if above_surface:
		# Atmosfera noturna neblinosa acima da superficie (estilo Dredge / Suspense Maritimo)
		target_bg = Color(0.032, 0.048, 0.068, 1.0)
		target_fog_col = Color(0.075, 0.11, 0.145, 1.0)
		target_fog_dens = 0.0065
		target_vfog_dens = 0.0055 if primary.use_volumetric_fog else 0.0
		target_amb_col = Color(0.20, 0.28, 0.36, 1.0)
		target_amb_energy = 0.45
		target_dir_col = Color(0.55, 0.68, 0.80, 1.0)
		target_dir_energy = 0.48
	elif clear_ocean_view:
		target_fog_dens *= 0.28
		target_vfog_dens *= 0.34
		target_amb_energy = maxf(target_amb_energy * 2.5, 0.36)
		target_dir_energy = maxf(target_dir_energy * 3.0, 0.34)
		target_fog_col = target_fog_col.lerp(Color(0.08, 0.20, 0.22, 1.0), 0.35)
		target_vfog_alb = target_vfog_alb.lerp(Color(0.28, 0.44, 0.46, 1.0), 0.25)

	var speed_mult: float = 1.8 if clear_ocean_view else 2.6
	var t: float = 1.0 if snap_immediate else clampf(delta * atmosphere_transition_speed * speed_mult, 0.0, 1.0)

	if enable_atmosphere_override and world_environment != null and world_environment.environment != null:
		var env: Environment = world_environment.environment
		env.fog_enabled = true
		env.background_color = env.background_color.lerp(target_bg, t)
		env.ambient_light_color = env.ambient_light_color.lerp(target_amb_col, t)
		env.ambient_light_energy = lerpf(env.ambient_light_energy, target_amb_energy, t)
		env.fog_light_color = env.fog_light_color.lerp(target_fog_col, t)
		env.fog_density = lerpf(env.fog_density, target_fog_dens, t)
		env.volumetric_fog_density = target_vfog_dens if snap_immediate else lerpf(env.volumetric_fog_density, target_vfog_dens, t)
		env.volumetric_fog_enabled = (env.volumetric_fog_density > 0.0008)
		if env.volumetric_fog_enabled:
			env.volumetric_fog_albedo = env.volumetric_fog_albedo.lerp(target_vfog_alb, t)
			env.volumetric_fog_emission = env.volumetric_fog_emission.lerp(target_vfog_emi, t)
			env.volumetric_fog_anisotropy = lerpf(env.volumetric_fog_anisotropy, target_vfog_aniso, t)
			env.volumetric_fog_length = lerpf(env.volumetric_fog_length, target_vfog_len, t)
			env.volumetric_fog_detail_spread = lerpf(env.volumetric_fog_detail_spread, target_vfog_spread, t)
			env.volumetric_fog_ambient_inject = lerpf(env.volumetric_fog_ambient_inject, target_vfog_amb, t)
			env.volumetric_fog_sky_affect = lerpf(env.volumetric_fog_sky_affect, target_vfog_sky, t)

	# Low-cost volumetric god-rays subaquaticos (1 draw call MultiMesh)
	_ensure_volumetric_rays()
	if _volumetric_rays != null and is_instance_valid(_volumetric_rays):
		var rays_on: bool = (not above_surface) and (primary.use_low_cost_god_rays or (secondary.use_low_cost_god_rays and blend_w > 0.2))
		var r_col: Color = primary.god_ray_color.lerp(secondary.god_ray_color, blend_w)
		var r_int_p: float = primary.god_ray_intensity if primary.use_low_cost_god_rays else 0.0
		var r_int_s: float = secondary.god_ray_intensity if secondary.use_low_cost_god_rays else 0.0
		var r_int: float = lerpf(r_int_p, r_int_s, blend_w)
		var r_cnt: int = roundi(lerpf(float(primary.god_ray_count), float(secondary.god_ray_count), blend_w))
		_volumetric_rays.apply_biome_rays(ref_pos, rays_on, r_col, r_int, r_cnt, t)

	if enable_atmosphere_override and directional_light != null:
		directional_light.light_color = directional_light.light_color.lerp(target_dir_col, t)
		directional_light.light_energy = lerpf(directional_light.light_energy, target_dir_energy, t)

	if current_biome_id != primary.biome_id or current_difficulty_tier != tier:
		current_biome_id = primary.biome_id
		current_biome_name = primary.display_name
		current_difficulty_tier = tier
		biome_changed.emit(current_biome_id, current_biome_name, current_difficulty_tier)

	_apply_biome_environmental_effects(primary, secondary, blend_w, ref_pos, delta)


func _apply_biome_environmental_effects(primary: BiomeDef, secondary: BiomeDef, blend_w: float, ref_pos: Vector3, delta: float = 0.016) -> void:
	if not is_inside_tree():
		return
	var in_safe_dock: bool = Vector2(ref_pos.x, ref_pos.z).length() < 95.0
	if not in_safe_dock and primary != null and not primary.environment_modules.is_empty():
		for env_mod in primary.environment_modules:
			if env_mod != null and env_mod.enabled:
				env_mod.apply_environment_tick(self, submarine, delta, 1.0 - blend_w)
	var heat_mult: float = 1.0 if in_safe_dock else lerpf(primary.ambient_heat_multiplier, secondary.ambient_heat_multiplier, blend_w)
	var cur_strength: float = 0.0 if in_safe_dock else lerpf(primary.current_strength, secondary.current_strength, blend_w)
	var sonar_interf: float = 0.0 if in_safe_dock else lerpf(primary.sonar_interference, secondary.sonar_interference, blend_w)

	for f_node: Node in get_tree().get_nodes_in_group(&"furnace_controllers"):
		if f_node != null and is_instance_valid(f_node) and f_node.has_method(&"set_ambient_heat_multiplier"):
			f_node.call(&"set_ambient_heat_multiplier", heat_mult)

	if thruster != null and is_instance_valid(thruster) and thruster.has_method(&"set_external_current"):
		if cur_strength > 0.02:
			var flow_ang: float = _env_effect_time * 0.14 + ref_pos.x * 0.004 - ref_pos.z * 0.003
			var cur_vec := Vector3(cos(flow_ang), sin(flow_ang * 0.7) * 0.2, sin(flow_ang)) * cur_strength
			thruster.call(&"set_external_current", cur_vec)
		else:
			thruster.call(&"set_external_current", Vector3.ZERO)

	for s_node: Node in get_tree().get_nodes_in_group(&"sonar_scanners"):
		if s_node != null and is_instance_valid(s_node) and s_node.has_method(&"set_biome_interference"):
			s_node.call(&"set_biome_interference", sonar_interf)


func _should_use_clear_ocean_view() -> bool:
	if not is_inside_tree():
		return true
	for v: Node in get_tree().get_nodes_in_group(&"player_vitals"):
		if v != null and is_instance_valid(v) and v.has_method(&"is_local_authority"):
			if bool(v.call(&"is_local_authority")) and v.has_method(&"has_clear_ocean_vision"):
				return bool(v.call(&"has_clear_ocean_vision"))
	return true


func _resolve_environment_nodes() -> void:
	if world_environment == null and is_inside_tree():
		var search_root: Node = get_parent() if get_parent() != null else get_tree().current_scene
		if search_root != null:
			var found_envs: Array[Node] = search_root.find_children("*", "WorldEnvironment", true, false)
			if not found_envs.is_empty():
				world_environment = found_envs[0] as WorldEnvironment

	if world_environment != null and world_environment.environment != null and not _env_duplicated:
		world_environment.environment = world_environment.environment.duplicate() as Environment
		_env_duplicated = true

	if directional_light == null and is_inside_tree():
		var search_root: Node = get_parent() if get_parent() != null else get_tree().current_scene
		if search_root != null:
			var found_lights: Array[Node] = search_root.find_children("*", "DirectionalLight3D", true, false)
			if not found_lights.is_empty():
				directional_light = found_lights[0] as DirectionalLight3D


func _get_reference_position() -> Vector3:
	if submarine != null and is_instance_valid(submarine):
		return submarine.global_position
	if is_inside_tree():
		for p in get_tree().get_nodes_in_group(&"players"):
			if p is Node3D and is_instance_valid(p) and (p as Node).is_multiplayer_authority():
				return (p as Node3D).global_position
	return Vector3.ZERO


func world_pos_to_cell_xz(world_pos: Vector3) -> Vector2i:
	return Vector2i(roundi(world_pos.x / CHUNK_SIZE_XZ), roundi(world_pos.z / CHUNK_SIZE_XZ))


func world_pos_to_cell(world_pos: Vector3) -> Vector3i:
	var c2: Vector2i = world_pos_to_cell_xz(world_pos)
	var gy: int = floori((world_pos.y + CHUNK_SIZE_Y * 0.5) / CHUNK_SIZE_Y)
	return Vector3i(c2.x, gy, c2.y)


func cell_to_world_origin(cell: Vector3i) -> Vector3:
	var ox: float = float(cell.x) * CHUNK_SIZE_XZ
	var oy: float = float(cell.y) * CHUNK_SIZE_Y
	var oz: float = 0.0
	if cell.z <= -1:
		oz = -BUNKER_LENGTH_Z + float(cell.z + 1) * CHUNK_SIZE_XZ
	elif cell.z == 0:
		oz = 0.0 if cell.x == 0 else 20.0
	else:
		oz = 20.0 + float(cell.z) * CHUNK_SIZE_XZ
	return Vector3(ox, oy, oz)


func _compute_cell_seed(cell: Vector3i) -> int:
	var h: int = active_world_seed
	h = posmod(h * 1103515245 + cell.x * 73856093 + 12345, 2147483647)
	h = posmod(h * 1103515245 + cell.y * 19349663 + 54321, 2147483647)
	h = posmod(h * 1103515245 + cell.z * 83492791 + 98765, 2147483647)
	return maxi(1, h)


func _pick_template_index_for_biome(biome: BiomeDef, rng: RandomNumberGenerator) -> int:
	if route_chunk_scenes.is_empty():
		return -1
	if biome != null and not biome.preferred_chunk_indices.is_empty():
		var pref: int = biome.preferred_chunk_indices[rng.randi_range(0, biome.preferred_chunk_indices.size() - 1)]
		return clampi(pref, 0, route_chunk_scenes.size() - 1)
	return rng.randi_range(0, route_chunk_scenes.size() - 1)


func _resolve_biome_pool(paths: PackedStringArray, fallback_pool: Array[PackedScene]) -> Array[PackedScene]:
	if paths.is_empty():
		return fallback_pool
	var out: Array[PackedScene] = []
	for p in paths:
		var ps: PackedScene = _load_cached_scene(p)
		if ps != null:
			out.append(ps)
	return out if not out.is_empty() else fallback_pool


func _load_cached_scene(path: String) -> PackedScene:
	if path.is_empty():
		return null
	if _scene_cache.has(path):
		return _scene_cache[path] as PackedScene
	if not ResourceLoader.exists(path):
		return null
	var res: PackedScene = load(path) as PackedScene
	if res != null:
		_scene_cache[path] = res
	return res


func _collect_exclusion_points() -> Array[Vector3]:
	var pts: Array[Vector3] = [
		Vector3(0.0, 0.0, -45.0),
		Vector3(0.0, 2.0, -96.0),
	]
	for k in _quest_islands.keys():
		var isl: Variant = _quest_islands[k]
		if is_instance_valid(isl) and isl is Node3D:
			pts.append((isl as Node3D).global_position)
	return pts


func _is_cell_xz_protected_by_quest(cell: Vector2i) -> bool:
	for k in _quest_islands.keys():
		var isl: Variant = _quest_islands[k]
		if not is_instance_valid(isl) or not (isl is QuestIsland):
			continue
		var island := isl as QuestIsland
		var is_active_q: bool = quest_manager != null and island.quest_index == quest_manager.active_quest_index
		if not island.is_objective_completed or is_active_q:
			var icell: Vector2i = world_pos_to_cell_xz(island.global_position)
			if absi(icell.x - cell.x) <= 1 and absi(icell.y - cell.y) <= 1:
				return true
	return false


func _spawn_roaming_leviathan_on_chunk(chunk: TerrainChunk, world_pos: Vector3, tier: int) -> void:
	var b_scene: PackedScene = boss_creature_scene
	if b_scene == null:
		b_scene = _load_cached_scene(SCENE_BOSS_KRAKEN_PATH)
	if b_scene == null:
		return
	var kraken := b_scene.instantiate() as Node3D
	if kraken == null:
		return
	kraken.name = "RoamingKraken_%d_%d" % [chunk.cell_xz.x, chunk.cell_xz.y]
	kraken.set_meta(&"_sector_dynamic", true)
	chunk.add_child(kraken)
	kraken.global_position = world_pos
	kraken.add_to_group(&"boss_creatures")
	var hc: HealthComponent = WeaponHitUtils.find_health_component(kraken, false)
	if hc != null:
		var scaled: float = hc.max_health * (0.85 + float(tier - 1) * 0.35)
		hc.max_health = scaled
		hc.current_health = scaled
	chunk.register_owned_dynamic_node(kraken)
	_active_dynamic_nodes.append(kraken)


func _has_nearby_boss(pos: Vector3, radius: float) -> bool:
	var r_sq: float = radius * radius
	for b in get_tree().get_nodes_in_group(&"boss_creatures"):
		if b is Node3D and is_instance_valid(b):
			if (b as Node3D).global_position.distance_squared_to(pos) <= r_sq:
				return true
	return false


func _spawn_roaming_leviathan(chunk: ModularRouteChunk3D, world_pos: Vector3, tier: int) -> void:
	var b_scene: PackedScene = boss_creature_scene
	if b_scene == null:
		b_scene = _load_cached_scene(SCENE_BOSS_KRAKEN_PATH)
	if b_scene == null:
		return
	var kraken := b_scene.instantiate() as Node3D
	if kraken == null:
		return
	kraken.name = "RoamingKraken_%d_%d_%d" % [chunk.grid_cell.x, chunk.grid_cell.y, chunk.grid_cell.z]
	kraken.set_meta(&"_sector_dynamic", true)
	chunk.add_child(kraken)
	kraken.global_position = world_pos
	kraken.add_to_group(&"boss_creatures")
	var hc: HealthComponent = WeaponHitUtils.find_health_component(kraken, false)
	if hc != null:
		var scaled: float = hc.max_health * (0.85 + float(tier - 1) * 0.35)
		hc.max_health = scaled
		hc.current_health = scaled
	chunk.register_owned_dynamic_node(kraken)
	_active_dynamic_nodes.append(kraken)


func _broadcast_creature_transforms() -> void:
	if not is_inside_tree():
		return
	var paths: PackedStringArray = PackedStringArray()
	var positions: PackedVector3Array = PackedVector3Array()
	var rotations: PackedVector3Array = PackedVector3Array()
	var root: Node = _get_chunks_parent()
	for c in get_tree().get_nodes_in_group(&"sea_creatures"):
		if not (c is Node3D) or not is_instance_valid(c):
			continue
		var c3 := c as Node3D
		if not c3.visible or not root.is_ancestor_of(c3):
			continue
		paths.append(String(root.get_path_to(c3)))
		positions.append(c3.global_position)
		rotations.append(c3.global_rotation)
	if not paths.is_empty():
		_rpc_sync_creatures.rpc(paths, positions, rotations)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_creatures(paths: PackedStringArray, positions: PackedVector3Array, rotations: PackedVector3Array) -> void:
	if multiplayer.is_server():
		return
	var root: Node = _get_chunks_parent()
	for i in range(paths.size()):
		var n: Node = root.get_node_or_null(paths[i])
		if n is Node3D and is_instance_valid(n):
			var n3 := n as Node3D
			n3.global_position = n3.global_position.lerp(positions[i], 0.45)
			n3.global_rotation = rotations[i]


func get_active_chunk_count() -> int:
	return _streamed_chunks.size()


func get_streamed_cell_keys() -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for k in _streamed_chunks.keys():
		var c2: Vector2i = k as Vector2i
		out.append(Vector3i(c2.x, 0, c2.y))
	return out


func get_terrain_sampler() -> TerrainSampler:
	return terrain_sampler


func get_current_archetype() -> int:
	return current_archetype


func get_current_biome() -> BiomeDef:
	return BiomeCatalog.get_biome_by_id(_biomes, current_biome_id)


func get_current_biome_id() -> StringName:
	return current_biome_id


func get_current_difficulty_tier() -> int:
	return current_difficulty_tier


func get_biome_at_position(world_pos: Vector3) -> BiomeDef:
	if terrain_sampler != null:
		var sample: Dictionary = terrain_sampler.sample_point(world_pos.x, world_pos.z)
		return sample.get("primary_biome", null) as BiomeDef
	var sample_fb: Dictionary = BiomeCatalog.sample_biome_at(world_pos, active_world_seed, _biomes)
	return sample_fb.get("primary", null) as BiomeDef


func get_active_quest_island() -> QuestIsland:
	if quest_manager != null and _quest_islands.has(quest_manager.active_quest_index):
		var isl: Variant = _quest_islands[quest_manager.active_quest_index]
		if is_instance_valid(isl):
			return isl as QuestIsland
	for k in _quest_islands.keys():
		var isl: Variant = _quest_islands[k]
		if is_instance_valid(isl):
			return isl as QuestIsland
	return null


func _get_chunks_parent() -> Node3D:
	if chunks_parent != null and is_instance_valid(chunks_parent):
		return chunks_parent
	if get_parent() is Node3D:
		return get_parent() as Node3D
	if _fallback_chunks_root == null or not is_instance_valid(_fallback_chunks_root):
		_fallback_chunks_root = Node3D.new()
		_fallback_chunks_root.name = "FallbackChunksRoot"
		add_child(_fallback_chunks_root)
	return _fallback_chunks_root


func _get_sector_boss_display_name() -> String:
	return "Polvo-Gerente Abissal"


func _is_authoritative() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()


func _has_network_peers() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return false
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return false
	return true
