class_name ModularRouteChunk3D
extends Node3D
## Template modular e gerador procedural 3D de celulas de bioma.
## Suporta recolorimento por AbyssalBiomeDefinition, marcos mid-poly por bioma,
## camadas verticais abertas (fundo marinho, coluna d'agua e cavernas profundas),
## e separacao limpa entre entidades deterministicas (Host+Cliente) e loot fisico autoritativo.

enum ObstacleFormation {
	ARCH_GATE = 0,
	WRECK_RIBS = 1,
	BASALT_SPIRES = 2,
	OVERHANG_SHELF = 3,
}

const BiomeDef := preload("res://addons/endless_sector_3d/abyssal_biome_definition.gd")
const BiomeCatalog := preload("res://addons/endless_sector_3d/abyssal_biome_catalog.gd")

const SCENE_VENT_BUBBLES_COL: Color = Color(0.95, 0.56, 0.18, 1.0)

@export var chunk_id: StringName = &"route_chunk"
@export var chunk_length: float = 110.0

var grid_cell: Vector3i = Vector3i.ZERO
var biome_id: StringName = BiomeCatalog.ID_RUST_KELP
var is_protected_anchor: bool = false

var _spawned_entities: Array[Node] = []
var _spawned_obstacles: Array[Node] = []
var _biome_props_root: Node3D = null
var _owned_dynamic_nodes: Array[Node] = []
var _procedural_anchors_root: Node3D = null


func register_owned_dynamic_node(node: Node) -> void:
	if node != null and not _owned_dynamic_nodes.has(node):
		_owned_dynamic_nodes.append(node)


func get_owned_dynamic_nodes() -> Array[Node]:
	return _owned_dynamic_nodes


func configure_biome_cell(
	biome: BiomeDef,
	rng: RandomNumberGenerator,
	p_cell: Vector3i,
	difficulty_tier: int,
	is_seabed_layer: bool,
	is_subsurface_cavern: bool,
	local_seabed_y: float,
	is_procedural_shell: bool,
	exclusion_points: Array[Vector3] = [],
	exclusion_radius: float = 30.0
) -> void:
	grid_cell = p_cell
	if biome != null:
		biome_id = biome.biome_id

	_clear_biome_props()

	var rock_col: Color = biome.rock_primary_color if biome != null else Color(0.09, 0.12, 0.11, 1.0)
	var rock_dark: Color = biome.rock_secondary_color if biome != null else Color(0.045, 0.06, 0.055, 1.0)
	var bio_col: Color = biome.bio_moss_color if biome != null else Color(0.11, 0.22, 0.12, 1.0)
	var metal_col: Color = biome.metal_rust_color if biome != null else Color(0.32, 0.18, 0.11, 1.0)
	var glow_col: Color = biome.accent_glow_color if biome != null else Color(0.84, 0.62, 0.18, 1.0)
	var glow_energy: float = biome.accent_emission_energy if biome != null else 1.15
	var bio_emit: float = biome.bio_emission_strength if biome != null else 0.06

	var rock_mat: StandardMaterial3D = _create_obstacle_material(rock_col, 0.08, 0.94, Color.BLACK, 0.0)
	var rock_dark_mat: StandardMaterial3D = _create_obstacle_material(rock_dark, 0.08, 0.96, Color.BLACK, 0.0)
	var metal_mat: StandardMaterial3D = _create_obstacle_material(metal_col, 0.55, 0.72, Color.BLACK, 0.0)
	var glow_mat: StandardMaterial3D = _create_obstacle_material(glow_col, 0.15, 0.25, glow_col, glow_energy)
	var foliage_mat: StandardMaterial3D = _create_obstacle_material(bio_col, 0.04, 0.88, bio_col, bio_emit)

	if is_procedural_shell:
		_build_procedural_shell(
			rng,
			is_seabed_layer,
			is_subsurface_cavern,
			local_seabed_y,
			rock_mat,
			rock_dark_mat,
			glow_mat,
			exclusion_points,
			exclusion_radius
		)
	else:
		_adapt_template_geometry(
			biome,
			is_seabed_layer,
			local_seabed_y,
			rock_col,
			rock_dark,
			bio_col,
			glow_col,
			bio_emit,
			metal_mat
		)

	_build_biome_landmarks(
		biome,
		rng,
		difficulty_tier,
		is_seabed_layer,
		is_subsurface_cavern,
		local_seabed_y,
		rock_mat,
		rock_dark_mat,
		metal_mat,
		glow_mat,
		foliage_mat,
		exclusion_points,
		exclusion_radius
	)


func spawn_obstacles(
	rng: RandomNumberGenerator,
	sector_index: int,
	biome: BiomeDef = null,
	exclusion_points: Array[Vector3] = [],
	exclusion_radius: float = 28.0
) -> Array[Node]:
	clear_obstacles()
	if rng == null:
		return []
	var anchors: Array[Marker3D] = _collect_anchors(&"chunk_obstacle_anchors")
	if anchors.is_empty():
		return []

	var rock_col: Color = biome.rock_primary_color if biome != null else Color(0.11, 0.15, 0.19, 1.0)
	var metal_col: Color = biome.metal_rust_color if biome != null else Color(0.28, 0.19, 0.15, 1.0)
	var glow_col: Color = biome.accent_glow_color if biome != null else Color(0.16, 0.85, 0.95, 1.0)
	var glow_energy: float = biome.accent_emission_energy if biome != null else 1.35

	var rock_mat: StandardMaterial3D = _create_obstacle_material(rock_col, 0.1, 0.94, Color.BLACK, 0.0)
	var metal_mat: StandardMaterial3D = _create_obstacle_material(metal_col, 0.55, 0.72, Color.BLACK, 0.0)
	var glow_mat: StandardMaterial3D = _create_obstacle_material(glow_col, 0.15, 0.25, glow_col, glow_energy)

	var spawn_chance: float = clampf(0.65 + float(sector_index - 1) * 0.08, 0.65, 1.0)
	for idx in range(anchors.size()):
		if idx > 0 and rng.randf() > spawn_chance:
			continue
		var anchor: Marker3D = anchors[idx]
		if _is_near_exclusion(anchor.global_position, exclusion_points, exclusion_radius):
			continue
		var preset: int = int(anchor.get_meta(&"obstacle_type", -1))
		var formation: int = preset if preset >= 0 and preset <= 3 else rng.randi_range(0, 3)

		var obs_root := StaticBody3D.new()
		obs_root.name = "ProcObstacle_%d" % idx
		obs_root.collision_layer = 1
		obs_root.collision_mask = 0
		add_child(obs_root)
		obs_root.global_position = anchor.global_position
		obs_root.rotation.y = anchor.rotation.y

		match formation:
			ObstacleFormation.ARCH_GATE:
				_build_arch_gate(obs_root, rng, rock_mat, glow_mat)
			ObstacleFormation.WRECK_RIBS:
				_build_wreck_ribs(obs_root, rng, metal_mat, glow_mat)
			ObstacleFormation.BASALT_SPIRES:
				_build_basalt_spires(obs_root, rng, rock_mat, glow_mat)
			ObstacleFormation.OVERHANG_SHELF:
				_build_overhang_shelf(obs_root, rng, rock_mat, glow_mat)

		_spawned_obstacles.append(obs_root)

	return _spawned_obstacles


func populate_procedural(
	rng: RandomNumberGenerator,
	sector_index: int,
	loot_scenes: Array[PackedScene],
	enemy_scenes: Array[PackedScene],
	hazard_scenes: Array[PackedScene],
	nest_scenes: Array[PackedScene] = [],
	tool_loot_scenes: Array[PackedScene] = [],
	spawn_server_entities: bool = true,
	spawn_loot_items: bool = true,
	biome: BiomeDef = null,
	exclusion_points: Array[Vector3] = [],
	exclusion_radius: float = 26.0
) -> Array[Node]:
	clear_spawned()
	var spawned: Array[Node] = []
	if rng == null:
		return spawned

	var anchors_loot: Array[Marker3D] = _collect_anchors(&"chunk_loot_anchors")
	var anchors_enemy: Array[Marker3D] = _collect_anchors(&"chunk_enemy_anchors")
	var anchors_hazard: Array[Marker3D] = _collect_anchors(&"chunk_hazard_anchors")

	var enemy_mult: float = biome.enemy_density_mult if biome != null else 1.0
	var hazard_mult: float = biome.hazard_density_mult if biome != null else 1.0
	var loot_mult: float = biome.loot_density_mult if biome != null else 1.0

	var enemy_chance: float = clampf((0.58 + float(sector_index - 1) * 0.08) * enemy_mult, 0.4, 0.98)
	var hazard_chance: float = clampf((0.44 + float(sector_index - 1) * 0.08) * hazard_mult, 0.35, 0.94)
	var loot_chance: float = clampf((0.68 + float(sector_index - 1) * 0.05) * loot_mult, 0.5, 0.96)
	var enemy_scale: float = biome.get_tier_scaled_enemy_multiplier(sector_index) if biome != null else (1.0 + float(maxi(0, sector_index - 1)) * 0.25)

	# Itens fisicos Grabbable3D apenas no Host/Solo (CoopItemSync3D replica para Clientes)
	if spawn_server_entities and spawn_loot_items:
		_spawn_at_anchors(
			anchors_loot, loot_scenes, loot_chance, rng, spawned, 1.0, false, 1.2,
			true, "Loot", exclusion_points, exclusion_radius
		)

	# Criaturas, perigos, ninhos e veios sao deterministicos em Host+Cliente para RPCs baterem 1:1
	_spawn_at_anchors(
		anchors_enemy, enemy_scenes, enemy_chance, rng, spawned, enemy_scale, true, 0.75,
		false, "Mob", exclusion_points, exclusion_radius
	)
	_spawn_at_anchors(
		anchors_hazard, hazard_scenes, hazard_chance, rng, spawned, 1.0, false, 0.9,
		false, "Haz", exclusion_points, exclusion_radius
	)

	if not nest_scenes.is_empty():
		spawned.append_array(_spawn_nests_internal(
			nest_scenes, rng, sector_index, enemy_scale, exclusion_points, exclusion_radius
		))
	if not tool_loot_scenes.is_empty():
		spawned.append_array(_spawn_tool_loot_internal(
			tool_loot_scenes, rng, sector_index, exclusion_points, exclusion_radius
		))

	_spawned_entities = spawned
	for s in spawned:
		register_owned_dynamic_node(s)
	return spawned


func populate_nests(nest_scenes: Array[PackedScene], rng: RandomNumberGenerator, sector_index: int) -> Array[Node]:
	var enemy_scale: float = 1.0 + float(maxi(0, sector_index - 1)) * 0.25
	var list: Array[Node] = _spawn_nests_internal(nest_scenes, rng, sector_index, enemy_scale, [], 0.0)
	_spawned_entities.append_array(list)
	for s in list:
		register_owned_dynamic_node(s)
	return list


func populate_tool_loot(tool_loot_scenes: Array[PackedScene], rng: RandomNumberGenerator, sector_index: int) -> Array[Node]:
	var list: Array[Node] = _spawn_tool_loot_internal(tool_loot_scenes, rng, sector_index, [], 0.0)
	_spawned_entities.append_array(list)
	for s in list:
		register_owned_dynamic_node(s)
	return list


func clear_spawned(env_zones: Array = []) -> void:
	for n in _spawned_entities:
		if not is_instance_valid(n):
			continue
		if not env_zones.is_empty() and _is_retained_by_crew(n, env_zones):
			continue
		n.queue_free()
	_spawned_entities.clear()


func clear_obstacles() -> void:
	for obs in _spawned_obstacles:
		if is_instance_valid(obs):
			obs.queue_free()
	_spawned_obstacles.clear()


func clear_all_cell_content(env_zones: Array = []) -> void:
	clear_spawned(env_zones)
	clear_obstacles()
	_clear_biome_props()
	for dyn in _owned_dynamic_nodes:
		if not is_instance_valid(dyn):
			continue
		if not env_zones.is_empty() and _is_retained_by_crew(dyn, env_zones):
			continue
		dyn.queue_free()
	_owned_dynamic_nodes.clear()


func _is_retained_by_crew(node: Node, env_zones: Array) -> bool:
	for child in node.get_children():
		if child is Grabbable3D and (child as Grabbable3D).current_holder != null:
			return true
	for z in env_zones:
		if z is PhysicsEnvironmentZone3D and (z as PhysicsEnvironmentZone3D).occupants.has(node):
			return true
	return false


func _clear_biome_props() -> void:
	if _biome_props_root != null and is_instance_valid(_biome_props_root):
		_biome_props_root.queue_free()
	_biome_props_root = Node3D.new()
	_biome_props_root.name = "BiomeLandmarks"
	add_child(_biome_props_root)


func _adapt_template_geometry(
	biome: BiomeDef,
	is_seabed_layer: bool,
	local_seabed_y: float,
	rock_col: Color,
	rock_dark: Color,
	bio_col: Color,
	glow_col: Color,
	bio_emit: float,
	metal_mat: StandardMaterial3D
) -> void:
	var geo := get_node_or_null("Geometry") as Node3D
	if geo != null:
		var seabed_col := geo.get_node_or_null("SeabedCol") as CollisionShape3D
		if not is_seabed_layer:
			if seabed_col != null:
				seabed_col.set_deferred(&"disabled", true)
				seabed_col.visible = false
		else:
			if seabed_col != null:
				seabed_col.set_deferred(&"disabled", false)
				seabed_col.visible = true
			var shift_y: float = clampf(local_seabed_y - (-14.0), -18.0, 18.0)
			if absf(shift_y) > 0.25:
				geo.position.y = shift_y
				for m in _collect_anchors(&"chunk_nest_anchors"):
					m.position.y += shift_y
				for m in _collect_anchors(&"chunk_tool_loot_anchors"):
					m.position.y += shift_y
				for m in _collect_anchors(&"chunk_obstacle_anchors"):
					m.position.y += shift_y

		# Aplica cores do bioma aos ShaderMaterials/MeshInstances do template sem mutar o recurso global
		for child in geo.find_children("*", "MeshInstance3D", true, false):
			var mi := child as MeshInstance3D
			if mi == null:
				continue
			var src_mat: Material = mi.material_override
			if src_mat == null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
				src_mat = mi.mesh.surface_get_material(0)
			if src_mat is ShaderMaterial:
				var sm := (src_mat as ShaderMaterial).duplicate() as ShaderMaterial
				sm.set_shader_parameter(&"rock_base_color", rock_col)
				sm.set_shader_parameter(&"rock_strata_color", rock_dark)
				sm.set_shader_parameter(&"bio_moss_color", bio_col)
				sm.set_shader_parameter(&"caustic_color", glow_col)
				sm.set_shader_parameter(&"bio_emission", bio_emit)
				mi.material_override = sm
			elif mi.get_parent() != null and mi.get_parent().name.contains("Wreck"):
				mi.material_override = metal_mat

	if biome != null:
		for child in get_children():
			if child is OmniLight3D:
				(child as OmniLight3D).light_color = glow_col


func _build_procedural_shell(
	rng: RandomNumberGenerator,
	is_seabed_layer: bool,
	is_subsurface_cavern: bool,
	local_seabed_y: float,
	rock_mat: Material,
	rock_dark_mat: Material,
	glow_mat: Material,
	exclusion_points: Array[Vector3],
	exclusion_radius: float
) -> void:
	if _procedural_anchors_root != null and is_instance_valid(_procedural_anchors_root):
		_procedural_anchors_root.queue_free()
	_procedural_anchors_root = Node3D.new()
	_procedural_anchors_root.name = "ProceduralShell"
	add_child(_procedural_anchors_root)

	var body := StaticBody3D.new()
	body.name = "ShellStaticBody"
	body.collision_layer = 1
	body.collision_mask = 0
	_procedural_anchors_root.add_child(body)

	if is_seabed_layer:
		_add_box_col(body, Vector3(0.0, local_seabed_y, -55.0), Vector3(110.0, 2.0, 110.0), rock_dark_mat)
		# Rochas perimetrais abertas nos cantos (nunca fecham as bordas)
		for corner in [Vector3(-38.0, local_seabed_y + 4.0, -20.0), Vector3(38.0, local_seabed_y + 4.0, -90.0)]:
			var cpos: Vector3 = corner as Vector3
			if not _is_near_exclusion(global_position + cpos, exclusion_points, exclusion_radius):
				_add_box_col(body, cpos, Vector3(11.0, 10.0, 14.0), rock_mat, Vector3(0.0, rng.randf_range(-0.3, 0.3), 0.0))
	elif is_subsurface_cavern:
		# Camada cavernosa profunda com teto parcial e contrafortes abertos no centro
		for arch_z in [-28.0, -82.0]:
			var az: float = float(arch_z)
			if not _is_near_exclusion(global_position + Vector3(0.0, 0.0, az), exclusion_points, exclusion_radius):
				_add_box_col(body, Vector3(-34.0, 0.0, az), Vector3(10.0, 32.0, 14.0), rock_dark_mat)
				_add_box_col(body, Vector3(34.0, 0.0, az), Vector3(10.0, 32.0, 14.0), rock_dark_mat)
				_add_box_col(body, Vector3(0.0, 18.0, az), Vector3(72.0, 4.5, 12.0), rock_mat)
				_add_box(body, Vector3(-28.0, 2.0, az), Vector3(1.2, 6.0, 1.2), glow_mat)
				_add_box(body, Vector3(28.0, 2.0, az), Vector3(1.2, 6.0, 1.2), glow_mat)

	# Anchors procedurais deterministicos para inimigos, perigos, loot e obstaculos
	var base_y: float = (local_seabed_y + 8.0) if is_seabed_layer else 0.0
	for i in range(3):
		var ex: float = rng.randf_range(-28.0, 28.0)
		var ey: float = base_y + rng.randf_range(-6.0, 10.0)
		var ez: float = rng.randf_range(-92.0, -18.0)
		_add_anchor_marker("ProcEnemy_%d" % i, &"chunk_enemy_anchors", Vector3(ex, ey, ez), i == 0)

	for i in range(2):
		var hx: float = rng.randf_range(-26.0, 26.0)
		var hy: float = base_y + rng.randf_range(-4.0, 8.0)
		var hz: float = rng.randf_range(-88.0, -20.0)
		_add_anchor_marker("ProcHazard_%d" % i, &"chunk_hazard_anchors", Vector3(hx, hy, hz), false)

	for i in range(2):
		var lx: float = rng.randf_range(-24.0, 24.0)
		var ly: float = (local_seabed_y + 3.0) if is_seabed_layer else rng.randf_range(-8.0, 8.0)
		var lz: float = rng.randf_range(-86.0, -22.0)
		_add_anchor_marker("ProcLoot_%d" % i, &"chunk_loot_anchors", Vector3(lx, ly, lz), false)

	if is_seabed_layer:
		_add_anchor_marker("ProcNest_0", &"chunk_nest_anchors", Vector3(rng.randf_range(-22.0, 22.0), local_seabed_y + 1.5, rng.randf_range(-78.0, -32.0)), false)
		_add_anchor_marker("ProcTool_0", &"chunk_tool_loot_anchors", Vector3(rng.randf_range(-22.0, 22.0), local_seabed_y + 1.2, rng.randf_range(-80.0, -30.0)), false)

	_add_anchor_marker("ProcObs_0", &"chunk_obstacle_anchors", Vector3(0.0, base_y - 2.0, -55.0), false)


func _build_biome_landmarks(
	biome: BiomeDef,
	rng: RandomNumberGenerator,
	difficulty_tier: int,
	is_seabed_layer: bool,
	is_subsurface_cavern: bool,
	local_seabed_y: float,
	rock_mat: Material,
	rock_dark_mat: Material,
	metal_mat: Material,
	glow_mat: Material,
	foliage_mat: Material,
	exclusion_points: Array[Vector3],
	exclusion_radius: float
) -> void:
	if rng == null:
		return
	var b_id: StringName = biome.biome_id if biome != null else BiomeCatalog.ID_RUST_KELP
	var floor_y: float = local_seabed_y + 1.0 if is_seabed_layer else -10.0

	var body := StaticBody3D.new()
	body.name = "BiomeFeaturesBody"
	body.collision_layer = 1
	body.collision_mask = 0
	_biome_props_root.add_child(body)

	var feature_count: int = 3 + mini(2, difficulty_tier - 1)
	for i in range(feature_count):
		var fx: float = rng.randf_range(-34.0, 34.0)
		var fz: float = rng.randf_range(-96.0, -14.0)
		var fy: float = floor_y if is_seabed_layer else rng.randf_range(-14.0, 12.0)
		var local_pos := Vector3(fx, fy, fz)
		if _is_near_exclusion(global_position + local_pos, exclusion_points, exclusion_radius):
			continue

		match b_id:
			BiomeCatalog.ID_RUST_KELP:
				if i % 2 == 0:
					_build_corroded_buoy(body, local_pos, rng, metal_mat, glow_mat, i == 0)
				else:
					_build_kelp_pillar(body, local_pos, rng, foliage_mat, rock_mat)
			BiomeCatalog.ID_HULL_GRAVEYARD:
				if i % 2 == 0:
					_build_sunken_ship_ribs(body, local_pos, rng, metal_mat, glow_mat)
				else:
					_build_steam_vent(body, local_pos, rock_dark_mat, metal_mat, glow_mat)
			BiomeCatalog.ID_BIOLUM_CAVERNS:
				_build_crystal_spire_cluster(body, local_pos, rng, rock_dark_mat, glow_mat, is_subsurface_cavern or not is_seabed_layer, i == 0)
			BiomeCatalog.ID_THERMAL_ABYSS:
				if i % 2 == 0:
					_build_hydrothermal_vent(body, local_pos, rock_dark_mat, glow_mat)
				else:
					_build_volcanic_basalt_arch(body, local_pos, rng, rock_dark_mat, glow_mat)


func _build_corroded_buoy(parent: StaticBody3D, pos: Vector3, rng: RandomNumberGenerator, metal_mat: Material, glow_mat: Material, with_light: bool) -> void:
	_add_cyl_col(parent, pos, 1.15, 2.6, 8, metal_mat)
	_add_cyl(parent, pos + Vector3(0.0, -7.0, 0.0), 0.09, 14.0, 6, metal_mat)
	_add_box(parent, pos + Vector3(0.0, 1.9, 0.0), Vector3(0.55, 1.2, 0.55), metal_mat)
	_add_box(parent, pos + Vector3(0.0, 2.7, 0.0), Vector3(0.45, 0.45, 0.45), glow_mat)
	parent.rotation.z = 0.0
	if with_light:
		var l := OmniLight3D.new()
		l.position = pos + Vector3(0.0, 3.0, 0.0)
		l.light_color = Color(0.95, 0.68, 0.22, 1.0)
		l.light_energy = 2.1
		l.omni_range = 16.0
		_biome_props_root.add_child(l)
	var _unused: float = rng.randf()


func _build_kelp_pillar(parent: StaticBody3D, pos: Vector3, rng: RandomNumberGenerator, foliage_mat: Material, rock_mat: Material) -> void:
	var h: float = rng.randf_range(12.0, 22.0)
	_add_cyl_col(parent, pos + Vector3(0.0, 1.0, 0.0), 1.4, 2.4, 6, rock_mat)
	_add_cyl_col(parent, pos + Vector3(0.0, h * 0.5, 0.0), 0.42, h, 7, foliage_mat)
	for f in range(4):
		var fy: float = pos.y + h * (0.35 + float(f) * 0.16)
		var fang: float = float(f) * 1.6 + rng.randf_range(-0.3, 0.3)
		_add_box(
			parent,
			Vector3(pos.x + cos(fang) * 1.4, fy, pos.z + sin(fang) * 1.4),
			Vector3(2.8, 0.22, 1.1),
			foliage_mat,
			Vector3(0.0, fang, 0.28)
		)


func _build_sunken_ship_ribs(parent: StaticBody3D, pos: Vector3, rng: RandomNumberGenerator, metal_mat: Material, glow_mat: Material) -> void:
	var yaw: float = rng.randf_range(-0.6, 0.6)
	_add_box_col_mat(parent, pos + Vector3(0.0, 1.2, 0.0), Vector3(7.5, 1.2, 11.0), metal_mat, Vector3(0.18, yaw, -0.14))
	for r in [-3.5, 0.0, 3.5]:
		_add_box_col_mat(parent, pos + Vector3(-3.4, 3.8, float(r)), Vector3(1.1, 6.2, 1.1), metal_mat, Vector3(0.0, yaw, -0.32))
		_add_box_col_mat(parent, pos + Vector3(3.4, 3.8, float(r)), Vector3(1.1, 6.2, 1.1), metal_mat, Vector3(0.0, yaw, 0.32))
	_add_box(parent, pos + Vector3(0.0, 2.2, 0.0), Vector3(0.8, 0.8, 0.8), glow_mat)


func _build_steam_vent(parent: StaticBody3D, pos: Vector3, rock_mat: Material, metal_mat: Material, glow_mat: Material) -> void:
	_add_cyl_col(parent, pos + Vector3(0.0, 1.4, 0.0), 1.6, 2.8, 7, rock_mat)
	_add_cyl_col(parent, pos + Vector3(0.0, 3.0, 0.0), 0.75, 1.6, 8, metal_mat)
	_add_cyl(parent, pos + Vector3(0.0, 3.85, 0.0), 0.55, 0.4, 8, glow_mat)

	var vent_hazard := PhysicalHazardArea3D.new()
	vent_hazard.name = "SteamVentHazard"
	vent_hazard.position = pos + Vector3(0.0, 8.5, 0.0)
	vent_hazard.collision_layer = 0
	vent_hazard.collision_mask = 38
	vent_hazard.is_hazard_active = true
	vent_hazard.local_force_direction = Vector3(0.0, 1.0, 0.0)
	vent_hazard.push_acceleration = 14.0
	vent_hazard.disarm_held_items = false
	var shape_node := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 2.4
	cyl.height = 10.0
	shape_node.shape = cyl
	vent_hazard.add_child(shape_node)
	_biome_props_root.add_child(vent_hazard)


func _build_crystal_spire_cluster(parent: StaticBody3D, pos: Vector3, rng: RandomNumberGenerator, rock_mat: Material, glow_mat: Material, allow_inverted: bool, with_light: bool) -> void:
	var flip_y: float = -1.0 if (allow_inverted and rng.randf() < 0.4) else 1.0
	_add_cyl_col(parent, pos, 1.8, 2.2, 6, rock_mat)
	_add_cyl_col(parent, pos + Vector3(0.0, 3.4 * flip_y, 0.0), 0.75, 6.2, 6, glow_mat)
	_add_box(parent, pos + Vector3(-1.4, 2.1 * flip_y, 0.6), Vector3(0.85, 3.6, 0.85), glow_mat, Vector3(0.22 * flip_y, 0.0, 0.35 * flip_y))
	_add_box(parent, pos + Vector3(1.3, 2.2 * flip_y, -0.5), Vector3(0.85, 3.8, 0.85), glow_mat, Vector3(-0.2 * flip_y, 0.0, -0.32 * flip_y))
	if with_light:
		var l := OmniLight3D.new()
		l.position = pos + Vector3(0.0, 4.2 * flip_y, 0.0)
		l.light_color = Color(0.22, 0.88, 1.0, 1.0)
		l.light_energy = 3.2
		l.omni_range = 20.0
		_biome_props_root.add_child(l)


func _build_hydrothermal_vent(parent: StaticBody3D, pos: Vector3, rock_mat: Material, glow_mat: Material) -> void:
	_add_cyl_col(parent, pos + Vector3(0.0, 2.8, 0.0), 1.9, 5.6, 7, rock_mat)
	_add_cyl(parent, pos + Vector3(0.0, 5.7, 0.0), 0.85, 0.7, 7, glow_mat)
	var l := OmniLight3D.new()
	l.position = pos + Vector3(0.0, 6.2, 0.0)
	l.light_color = Color(1.0, 0.34, 0.12, 1.0)
	l.light_energy = 3.8
	l.omni_range = 22.0
	_biome_props_root.add_child(l)

	var thermal_hazard := PhysicalHazardArea3D.new()
	thermal_hazard.name = "HydrothermalVentHazard"
	thermal_hazard.position = pos + Vector3(0.0, 11.5, 0.0)
	thermal_hazard.collision_layer = 0
	thermal_hazard.collision_mask = 38
	thermal_hazard.is_hazard_active = true
	thermal_hazard.local_force_direction = Vector3(0.0, 1.0, 0.0)
	thermal_hazard.push_acceleration = 20.0
	thermal_hazard.disarm_held_items = false
	var shape_node := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 2.8
	cyl.height = 12.0
	shape_node.shape = cyl
	thermal_hazard.add_child(shape_node)
	_biome_props_root.add_child(thermal_hazard)


func _build_volcanic_basalt_arch(parent: StaticBody3D, pos: Vector3, rng: RandomNumberGenerator, rock_mat: Material, glow_mat: Material) -> void:
	var yaw: float = rng.randf_range(0.0, PI)
	var b_left := Vector3(-5.0, 4.5, 0.0).rotated(Vector3.UP, yaw)
	var b_right := Vector3(5.0, 4.5, 0.0).rotated(Vector3.UP, yaw)
	_add_box_col_mat(parent, pos + b_left, Vector3(2.8, 10.0, 2.8), rock_mat, Vector3(0.0, yaw, 0.0))
	_add_box_col_mat(parent, pos + b_right, Vector3(2.8, 10.0, 2.8), rock_mat, Vector3(0.0, yaw, 0.0))
	_add_box_col_mat(parent, pos + Vector3(0.0, 9.6, 0.0), Vector3(13.0, 2.6, 3.0), rock_mat, Vector3(0.0, yaw, 0.0))
	_add_box(parent, pos + Vector3(0.0, 8.2, 0.0), Vector3(9.5, 0.45, 0.55), glow_mat, Vector3(0.0, yaw, 0.0))


func _add_anchor_marker(node_name: String, group_name: StringName, local_pos: Vector3, required: bool) -> void:
	var m := Marker3D.new()
	m.name = node_name
	m.position = local_pos
	m.add_to_group(group_name)
	if required:
		m.set_meta(&"strategic_required", true)
	_procedural_anchors_root.add_child(m)


func _collect_anchors(group_name: StringName) -> Array[Marker3D]:
	var out: Array[Marker3D] = []
	for child in find_children("*", "Marker3D", true, false):
		if child.is_in_group(group_name):
			out.append(child as Marker3D)
	return out


func _spawn_at_anchors(
	anchors: Array[Marker3D],
	pool: Array[PackedScene],
	chance: float,
	rng: RandomNumberGenerator,
	out_list: Array[Node],
	health_scale: float = 1.0,
	is_enemy: bool = false,
	jitter_radius: float = 1.2,
	is_loose_loot: bool = false,
	name_prefix: String = "Spawn",
	exclusion_points: Array[Vector3] = [],
	exclusion_radius: float = 26.0
) -> void:
	if anchors.is_empty() or pool.is_empty():
		return
	var host_parent: Node = get_parent() if is_loose_loot and get_parent() != null else self
	for idx in range(anchors.size()):
		var forced: bool = bool(anchors[idx].get_meta(&"strategic_required", idx == 0))
		if not forced and rng.randf() > chance:
			continue
		var jitter := Vector3(
			rng.randf_range(-jitter_radius, jitter_radius),
			rng.randf_range(-jitter_radius * 0.45, jitter_radius * 0.45),
			rng.randf_range(-jitter_radius, jitter_radius)
		)
		var target_world_pos: Vector3 = anchors[idx].global_position + jitter
		if _is_near_exclusion(target_world_pos, exclusion_points, exclusion_radius):
			continue
		var picked: PackedScene = pool[rng.randi_range(0, pool.size() - 1)]
		if picked == null:
			continue
		var inst := picked.instantiate() as Node3D
		if inst == null:
			continue
		inst.name = "%s_%d_%d_%d_%d" % [name_prefix, grid_cell.x, grid_cell.y, grid_cell.z, idx]
		inst.set_meta(&"_sector_dynamic", true)
		if is_loose_loot:
			inst.set_meta(&"_dynamic_sync", true)
		host_parent.add_child(inst)
		inst.global_position = target_world_pos
		if is_enemy and health_scale > 1.0:
			var hc: HealthComponent = WeaponHitUtils.find_health_component(inst, false)
			if hc != null:
				hc.max_health *= health_scale
				hc.current_health = hc.max_health
		if inst is RigidBody3D and not is_enemy:
			(inst as RigidBody3D).gravity_scale = 0.08
		out_list.append(inst)


func _spawn_nests_internal(
	nest_scenes: Array[PackedScene],
	rng: RandomNumberGenerator,
	sector_index: int,
	enemy_scale: float,
	exclusion_points: Array[Vector3],
	exclusion_radius: float
) -> Array[Node]:
	var spawned: Array[Node] = []
	var anchors: Array[Marker3D] = _collect_anchors(&"chunk_nest_anchors")
	if anchors.is_empty() or nest_scenes.is_empty():
		return spawned

	var chance: float = clampf(0.65 + float(sector_index - 1) * 0.1, 0.65, 1.0)
	for idx in range(anchors.size()):
		if idx > 0 and rng.randf() > chance:
			continue
		if _is_near_exclusion(anchors[idx].global_position, exclusion_points, exclusion_radius):
			continue
		var picked: PackedScene = nest_scenes[rng.randi_range(0, nest_scenes.size() - 1)]
		if picked == null:
			continue
		var nest := picked.instantiate() as Node3D
		if nest == null:
			continue
		nest.name = "Nest_%d_%d_%d_%d" % [grid_cell.x, grid_cell.y, grid_cell.z, idx]
		nest.set_meta(&"_sector_dynamic", true)
		add_child(nest)
		nest.global_position = anchors[idx].global_position
		nest.global_rotation = anchors[idx].global_rotation
		spawned.append(nest)
		if nest.has_method(&"spawn_guardians"):
			var host_parent: Node3D = (get_parent() as Node3D) if (get_parent() is Node3D) else self
			var guardians: Variant = nest.call(&"spawn_guardians", host_parent, rng, enemy_scale)
			if guardians is Array:
				for g in guardians:
					if g is Node:
						spawned.append(g as Node)
	return spawned


func _spawn_tool_loot_internal(
	tool_loot_scenes: Array[PackedScene],
	rng: RandomNumberGenerator,
	sector_index: int,
	exclusion_points: Array[Vector3],
	exclusion_radius: float
) -> Array[Node]:
	var spawned: Array[Node] = []
	var anchors: Array[Marker3D] = _collect_anchors(&"chunk_tool_loot_anchors")
	if anchors.is_empty() or tool_loot_scenes.is_empty():
		return spawned

	var chance: float = clampf(0.75 + float(sector_index - 1) * 0.05, 0.75, 1.0)
	for idx in range(anchors.size()):
		if idx > 0 and rng.randf() > chance:
			continue
		var pos: Vector3 = anchors[idx].global_position + Vector3(rng.randf_range(-0.35, 0.35), 0.0, rng.randf_range(-0.35, 0.35))
		if _is_near_exclusion(pos, exclusion_points, exclusion_radius):
			continue
		var picked: PackedScene = tool_loot_scenes[rng.randi_range(0, tool_loot_scenes.size() - 1)]
		if picked == null:
			continue
		var node := picked.instantiate() as Node3D
		if node == null:
			continue
		node.name = "Harv_%d_%d_%d_%d" % [grid_cell.x, grid_cell.y, grid_cell.z, idx]
		node.set_meta(&"_sector_dynamic", true)
		add_child(node)
		node.global_position = pos
		node.rotation.y = rng.randf_range(0.0, TAU)
		spawned.append(node)
	return spawned


func _is_near_exclusion(world_pos: Vector3, exclusion_points: Array[Vector3], radius: float) -> bool:
	if exclusion_points.is_empty() or radius <= 0.0:
		return false
	var r_sq: float = radius * radius
	for pt in exclusion_points:
		if world_pos.distance_squared_to(pt) < r_sq:
			return true
	return false


func _build_arch_gate(parent: StaticBody3D, rng: RandomNumberGenerator, rock_mat: Material, glow_mat: Material) -> void:
	var half_gap: float = rng.randf_range(7.2, 9.5)
	_add_obstacle_box(parent, Vector3(-half_gap - 2.2, 0.0, 0.0), Vector3(4.2, 26.0, 4.2), rock_mat)
	_add_obstacle_box(parent, Vector3(half_gap + 2.2, 0.0, 0.0), Vector3(4.2, 26.0, 4.2), rock_mat)
	_add_obstacle_box(parent, Vector3(0.0, 9.5, 0.0), Vector3((half_gap + 3.0) * 2.0, 3.6, 4.6), rock_mat, Vector3(0.0, 0.0, rng.randf_range(-0.08, 0.08)))
	_add_obstacle_box(parent, Vector3(-half_gap, 2.2, 2.15), Vector3(0.45, 2.2, 0.2), glow_mat)
	_add_obstacle_box(parent, Vector3(half_gap, 2.2, 2.15), Vector3(0.45, 2.2, 0.2), glow_mat)


func _build_wreck_ribs(parent: StaticBody3D, rng: RandomNumberGenerator, metal_mat: Material, glow_mat: Material) -> void:
	var flip: float = -1.0 if rng.randf() < 0.5 else 1.0
	_add_obstacle_box(parent, Vector3(flip * 9.5, -2.5, -3.5), Vector3(11.0, 1.8, 2.2), metal_mat, Vector3(0.0, 0.22 * flip, 0.42 * flip))
	_add_obstacle_box(parent, Vector3(-flip * 9.5, 3.2, 3.5), Vector3(11.0, 1.8, 2.2), metal_mat, Vector3(0.0, -0.18 * flip, -0.35 * flip))
	_add_obstacle_box(parent, Vector3(flip * 4.2, -0.5, -3.5), Vector3(0.5, 0.5, 1.2), glow_mat)


func _build_basalt_spires(parent: StaticBody3D, rng: RandomNumberGenerator, rock_mat: Material, glow_mat: Material) -> void:
	var offset_a: float = rng.randf_range(-6.5, -4.2)
	var offset_b: float = rng.randf_range(5.5, 8.5)
	_add_obstacle_box(parent, Vector3(offset_a, -5.0, -4.0), Vector3(3.4, 15.0, 3.4), rock_mat)
	_add_obstacle_box(parent, Vector3(offset_a, 2.8, -4.0), Vector3(2.2, 0.7, 2.2), glow_mat)
	_add_obstacle_box(parent, Vector3(offset_b, -2.5, 4.5), Vector3(3.8, 20.0, 3.8), rock_mat)
	_add_obstacle_box(parent, Vector3(offset_b, 7.7, 4.5), Vector3(2.4, 0.7, 2.4), glow_mat)


func _build_overhang_shelf(parent: StaticBody3D, rng: RandomNumberGenerator, rock_mat: Material, glow_mat: Material) -> void:
	var side: float = -1.0 if rng.randf() < 0.5 else 1.0
	_add_obstacle_box(parent, Vector3(side * 6.0, 5.2, 0.0), Vector3(16.0, 2.6, 9.0), rock_mat, Vector3(0.0, 0.0, -0.1 * side))
	_add_obstacle_box(parent, Vector3(-side * 12.5, -6.5, 0.0), Vector3(9.5, 6.0, 9.5), rock_mat)
	_add_obstacle_box(parent, Vector3(side * 2.0, 3.8, 4.55), Vector3(4.2, 0.35, 0.25), glow_mat)


func _add_obstacle_box(
	parent: StaticBody3D,
	local_pos: Vector3,
	box_size: Vector3,
	mat: Material,
	euler_rot: Vector3 = Vector3.ZERO
) -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_size
	col.shape = shape
	col.position = local_pos
	col.rotation = euler_rot
	parent.add_child(col)

	var mesh_inst := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = box_size
	box_mesh.material = mat
	mesh_inst.mesh = box_mesh
	col.add_child(mesh_inst)


func _add_box_col(parent: StaticBody3D, pos: Vector3, box_size: Vector3, mat: Material, euler_rot: Vector3 = Vector3.ZERO) -> void:
	_add_obstacle_box(parent, pos, box_size, mat, euler_rot)


func _add_box_col_mat(parent: StaticBody3D, pos: Vector3, box_size: Vector3, mat: Material, euler_rot: Vector3 = Vector3.ZERO) -> void:
	_add_obstacle_box(parent, pos, box_size, mat, euler_rot)


func _add_box(parent: Node3D, pos: Vector3, box_size: Vector3, mat: Material, euler_rot: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = box_size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	mi.rotation = euler_rot
	parent.add_child(mi)


func _add_cyl(parent: Node3D, pos: Vector3, radius: float, height: float, segments: int, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = segments
	cm.material = mat
	mi.mesh = cm
	mi.position = pos
	parent.add_child(mi)


func _add_cyl_col(parent: StaticBody3D, pos: Vector3, radius: float, height: float, segments: int, mat: Material) -> void:
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	col.shape = shape
	col.position = pos
	parent.add_child(col)
	_add_cyl(col, Vector3.ZERO, radius, height, segments, mat)


func _create_obstacle_material(
	albedo: Color,
	metallic_val: float,
	roughness_val: float,
	emissive: Color,
	emissive_energy: float
) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.metallic = metallic_val
	mat.roughness = roughness_val
	if emissive_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emissive
		mat.emission_energy_multiplier = emissive_energy
	return mat
