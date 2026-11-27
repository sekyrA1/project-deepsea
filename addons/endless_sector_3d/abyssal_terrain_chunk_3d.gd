class_name AbyssalTerrainChunk3D
extends Node3D
## Chunk continuo de terreno Low-Poly Suspense Semi-Horror Arcade (Double-Heightmap: Chao + Teto).
## - LOD0 (16x16): malha flat-shaded + colisao exata + teto de caverna + MultiMesh props + POIs/entidades
## - LOD1 (8x8): malha visual leve com saia de borda (skirt) para horizonte distante sem costuras

const BiomeDef := preload("res://addons/endless_sector_3d/abyssal_biome_definition.gd")
const BiomeCatalog := preload("res://addons/endless_sector_3d/abyssal_biome_catalog.gd")
const TerrainSampler := preload("res://addons/endless_sector_3d/abyssal_terrain_sampler.gd")
const CarnivorousPlant := preload("res://addons/endless_sector_3d/carnivorous_plant_3d.gd")
const BioInteractable := preload("res://addons/endless_sector_3d/bio_interactive_object_3d.gd")
const RareRelicShrine := preload("res://addons/endless_sector_3d/rare_relic_shrine_3d.gd")

const SCENE_ANCIENT_RELIC: String = "res://game/submarine_coop/items/item_ancient_relic.tscn"
const SCENE_BIO_AMBER: String = "res://game/submarine_coop/items/item_bio_amber.tscn"
const SCENE_VOID_SHARD: String = "res://game/submarine_coop/items/item_void_shard.tscn"

const TERRAIN_SHADER: Shader = preload("res://assets/shaders/abyssal_terrain_lowpoly.gdshader")
const KELP_SHADER: Shader = preload("res://assets/shaders/kelp_sway.gdshader")

const CHUNK_SIZE_XZ: float = 110.0
const LOD0_SUBDIVS: int = 16
const LOD1_SUBDIVS: int = 8
const LOD1_SKIRT_DROP: float = 4.5
const CEILING_ACTIVE_THRESHOLD: float = 0.45
const CEILING_BASE_THICKNESS: float = 10.0
const CEILING_EXTRA_THICKNESS: float = 14.0

var cell_xz: Vector2i = Vector2i.ZERO
var current_lod: int = -1 # 0 = Near (Detail+Col+Props), 1 = Far (Visual only)
var primary_biome_id: StringName = BiomeCatalog.ID_RUST_KELP
var primary_archetype: int = BiomeDef.TerrainArchetype.FLAT
var difficulty_tier: int = 1
var has_cavern_ceiling: bool = false
var is_protected_anchor: bool = false

var _floor_mesh_instance: MeshInstance3D = null
var _ceiling_mesh_instance: MeshInstance3D = null
var _collision_body: StaticBody3D = null
var _collision_shape: CollisionShape3D = null
var _props_root: Node3D = null
var _entities_root: Node3D = null
var _owned_dynamic_nodes: Array[Node] = []

static var _shared_terrain_mat: ShaderMaterial = null
static var _shared_kelp_mat: ShaderMaterial = null
static var _shared_rock_mesh: ArrayMesh = null
static var _shared_kelp_mesh: ArrayMesh = null
static var _shared_coral_mesh: ArrayMesh = null
static var _shared_crystal_mesh: ArrayMesh = null
static var _shared_mushroom_mesh: ArrayMesh = null


func get_owned_dynamic_nodes() -> Array[Node]:
	return _owned_dynamic_nodes


func register_owned_dynamic_node(node: Node) -> void:
	if node != null and not _owned_dynamic_nodes.has(node):
		_owned_dynamic_nodes.append(node)


func build_chunk(
	p_cell_xz: Vector2i,
	lod_level: int,
	sampler: TerrainSampler,
	cell_seed: int,
	spawn_pools: Dictionary = {},
	spawn_server_entities: bool = true,
	spawn_loot_items: bool = true,
	disable_enemies: bool = false,
	disable_hazards: bool = false
) -> void:
	cell_xz = p_cell_xz
	current_lod = clampi(lod_level, 0, 1)
	position = Vector3(float(cell_xz.x) * CHUNK_SIZE_XZ, 0.0, float(cell_xz.y) * CHUNK_SIZE_XZ)

	_ensure_shared_resources()
	_clear_visual_and_col()

	var subdivs: int = LOD0_SUBDIVS if current_lod == 0 else LOD1_SUBDIVS
	var grid_w: int = subdivs + 1
	var half: float = CHUNK_SIZE_XZ * 0.5
	var step: float = CHUNK_SIZE_XZ / float(subdivs)

	var samples: Array[Dictionary] = []
	samples.resize(grid_w * grid_w)
	var max_ceil_mask: float = 0.0

	for iz: int in range(grid_w):
		var lz: float = -half + float(iz) * step
		var wz: float = position.z + lz
		for ix: int in range(grid_w):
			var lx: float = -half + float(ix) * step
			var wx: float = position.x + lx
			var s: Dictionary = sampler.sample_point(wx, wz)
			# Leve rebaixo sob o piso da doca do Bunker para evitar z-fighting
			if absf(wx) < 18.0 and wz <= 14.0 and wz >= -86.0:
				s["floor_y"] = float(s["floor_y"]) - 0.35
			samples[iz * grid_w + ix] = s
			var cm: float = float(s["ceiling_mask"])
			if cm > max_ceil_mask:
				max_ceil_mask = cm

	var center_s: Dictionary = samples[(subdivs / 2) * grid_w + (subdivs / 2)]
	var center_biome: BiomeDef = center_s.get("primary_biome", null) as BiomeDef
	primary_biome_id = center_biome.biome_id if center_biome != null else BiomeCatalog.ID_RUST_KELP
	primary_archetype = int(center_s.get("archetype", 0))
	difficulty_tier = int(center_s.get("difficulty_tier", 1))
	has_cavern_ceiling = max_ceil_mask > CEILING_ACTIVE_THRESHOLD

	var floor_verts := PackedVector3Array()
	var floor_normals := PackedVector3Array()
	var floor_colors := PackedColorArray()

	var ceil_verts := PackedVector3Array()
	var ceil_normals := PackedVector3Array()
	var ceil_colors := PackedColorArray()

	var col_faces := PackedVector3Array()
	var build_collision: bool = (current_lod == 0)

	var ceil_quad_active: PackedByteArray = PackedByteArray()
	if has_cavern_ceiling:
		ceil_quad_active.resize(subdivs * subdivs)
		for iz_c: int in range(subdivs):
			for ix_c: int in range(subdivs):
				var cm00: float = float(samples[iz_c * grid_w + ix_c]["ceiling_mask"])
				var cm10: float = float(samples[iz_c * grid_w + ix_c + 1]["ceiling_mask"])
				var cm01: float = float(samples[(iz_c + 1) * grid_w + ix_c]["ceiling_mask"])
				var cm11: float = float(samples[(iz_c + 1) * grid_w + ix_c + 1]["ceiling_mask"])
				var cm_avg: float = (cm00 + cm10 + cm01 + cm11) * 0.25
				ceil_quad_active[iz_c * subdivs + ix_c] = 1 if cm_avg >= CEILING_ACTIVE_THRESHOLD else 0

	for iz: int in range(subdivs):
		var z0: float = -half + float(iz) * step
		var z1: float = z0 + step
		for ix: int in range(subdivs):
			var x0: float = -half + float(ix) * step
			var x1: float = x0 + step

			var s00: Dictionary = samples[iz * grid_w + ix]
			var s10: Dictionary = samples[iz * grid_w + ix + 1]
			var s01: Dictionary = samples[(iz + 1) * grid_w + ix]
			var s11: Dictionary = samples[(iz + 1) * grid_w + ix + 1]

			var p00 := Vector3(x0, float(s00["floor_y"]), z0)
			var p10 := Vector3(x1, float(s10["floor_y"]), z0)
			var p01 := Vector3(x0, float(s01["floor_y"]), z1)
			var p11 := Vector3(x1, float(s11["floor_y"]), z1)

			var c_tri0: Color = _compute_facet_color(s00, s10, s11, p00, p10, p11, ix, iz, 0, false)
			var c_tri1: Color = _compute_facet_color(s00, s11, s01, p00, p11, p01, ix, iz, 1, false)

			_append_flat_triangle(floor_verts, floor_normals, floor_colors, p00, p10, p11, c_tri0)
			_append_flat_triangle(floor_verts, floor_normals, floor_colors, p00, p11, p01, c_tri1)

			if build_collision:
				col_faces.append(p00)
				col_faces.append(p10)
				col_faces.append(p11)
				col_faces.append(p00)
				col_faces.append(p11)
				col_faces.append(p01)

			if has_cavern_ceiling and ceil_quad_active[iz * subdivs + ix] == 1:
				var q00 := Vector3(x0, float(s00["ceiling_y"]), z0)
				var q10 := Vector3(x1, float(s10["ceiling_y"]), z0)
				var q01 := Vector3(x0, float(s01["ceiling_y"]), z1)
				var q11 := Vector3(x1, float(s11["ceiling_y"]), z1)

				var t00 := Vector3(x0, _compute_roof_top_y(s00), z0)
				var t10 := Vector3(x1, _compute_roof_top_y(s10), z0)
				var t01 := Vector3(x0, _compute_roof_top_y(s01), z1)
				var t11 := Vector3(x1, _compute_roof_top_y(s11), z1)

				# Face inferior do teto (estalactites voltadas para BAIXO)
				var cc0: Color = _compute_facet_color(s00, s11, s10, q00, q11, q10, ix, iz, 2, true)
				var cc1: Color = _compute_facet_color(s00, s01, s11, q00, q01, q11, ix, iz, 3, true)
				_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, q00, q11, q10, cc0)
				_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, q00, q01, q11, cc1)

				# Face superior do teto (casca rochosa solida voltada para CIMA)
				var ct0: Color = _compute_facet_color(s00, s10, s11, t00, t10, t11, ix, iz, 4, false)
				var ct1: Color = _compute_facet_color(s00, s11, s01, t00, t11, t01, ix, iz, 5, false)
				_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, t00, t10, t11, ct0)
				_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, t00, t11, t01, ct1)

				# Fecha APENAS bordas realmente abertas (checando vizinho alem da borda do chunk para nao fechar cavernas continuas)
				var rim_col: Color = cc0.darkened(0.08)
				var q_mid_x: float = position.x + (x0 + x1) * 0.5
				var q_mid_z: float = position.z + (z0 + z1) * 0.5
				var open_north: bool = (ceil_quad_active[(iz - 1) * subdivs + ix] == 0) if iz > 0 else (float(sampler.sample_point(q_mid_x, q_mid_z - step)["ceiling_mask"]) < CEILING_ACTIVE_THRESHOLD)
				var open_south: bool = (ceil_quad_active[(iz + 1) * subdivs + ix] == 0) if iz < subdivs - 1 else (float(sampler.sample_point(q_mid_x, q_mid_z + step)["ceiling_mask"]) < CEILING_ACTIVE_THRESHOLD)
				var open_west: bool = (ceil_quad_active[iz * subdivs + (ix - 1)] == 0) if ix > 0 else (float(sampler.sample_point(q_mid_x - step, q_mid_z)["ceiling_mask"]) < CEILING_ACTIVE_THRESHOLD)
				var open_east: bool = (ceil_quad_active[iz * subdivs + (ix + 1)] == 0) if ix < subdivs - 1 else (float(sampler.sample_point(q_mid_x + step, q_mid_z)["ceiling_mask"]) < CEILING_ACTIVE_THRESHOLD)

				if open_north:
					_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, q00, q10, t10, rim_col)
					_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, q00, t10, t00, rim_col)
				if open_south:
					_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, q11, q01, t01, rim_col)
					_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, q11, t01, t11, rim_col)
				if open_west:
					_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, q01, q00, t00, rim_col)
					_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, q01, t00, t01, rim_col)
				if open_east:
					_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, q10, q11, t11, rim_col)
					_append_flat_triangle(ceil_verts, ceil_normals, ceil_colors, q10, t11, t10, rim_col)

				if build_collision:
					col_faces.append(q00)
					col_faces.append(q11)
					col_faces.append(q10)
					col_faces.append(q00)
					col_faces.append(q01)
					col_faces.append(q11)
					col_faces.append(t00)
					col_faces.append(t10)
					col_faces.append(t11)
					col_faces.append(t00)
					col_faces.append(t11)
					col_faces.append(t01)

	# Saia (skirt) de borda no LOD1 para ocultar micro-frestas na transicao LOD0 <-> LOD1
	if current_lod == 1:
		_append_lod_skirts(floor_verts, floor_normals, floor_colors, samples, subdivs, grid_w, half, step)

	_floor_mesh_instance = MeshInstance3D.new()
	_floor_mesh_instance.name = "SeabedMesh"
	_floor_mesh_instance.mesh = _pack_array_mesh(floor_verts, floor_normals, floor_colors)
	_floor_mesh_instance.material_override = _shared_terrain_mat
	add_child(_floor_mesh_instance)

	if not ceil_verts.is_empty():
		_ceiling_mesh_instance = MeshInstance3D.new()
		_ceiling_mesh_instance.name = "CavernCeilingMesh"
		_ceiling_mesh_instance.mesh = _pack_array_mesh(ceil_verts, ceil_normals, ceil_colors)
		_ceiling_mesh_instance.material_override = _shared_terrain_mat
		add_child(_ceiling_mesh_instance)

	if build_collision and not col_faces.is_empty():
		_collision_body = StaticBody3D.new()
		_collision_body.name = "TerrainStaticBody"
		_collision_body.collision_layer = 1
		_collision_body.collision_mask = 0
		add_child(_collision_body)

		_collision_shape = CollisionShape3D.new()
		_collision_shape.name = "TerrainCollisionShape"
		var concave := ConcavePolygonShape3D.new()
		concave.set_faces(col_faces)
		_collision_shape.shape = concave
		_collision_body.add_child(_collision_shape)

	if current_lod == 0:
		var rng := RandomNumberGenerator.new()
		rng.seed = cell_seed
		_populate_lod0_props_and_pois(rng, sampler, center_biome)
		_populate_lod0_entities(
			rng,
			sampler,
			center_biome,
			spawn_pools,
			spawn_server_entities,
			spawn_loot_items,
			disable_enemies,
			disable_hazards
		)


func clear_all_content(env_zones: Array = []) -> void:
	_clear_entities(env_zones)
	_clear_props()
	_clear_visual_and_col()
	for dyn in _owned_dynamic_nodes:
		if not is_instance_valid(dyn):
			continue
		if not env_zones.is_empty() and _is_retained_by_crew(dyn, env_zones):
			continue
		dyn.queue_free()
	_owned_dynamic_nodes.clear()


func _clear_visual_and_col() -> void:
	if _floor_mesh_instance != null and is_instance_valid(_floor_mesh_instance):
		_floor_mesh_instance.queue_free()
	_floor_mesh_instance = null
	if _ceiling_mesh_instance != null and is_instance_valid(_ceiling_mesh_instance):
		_ceiling_mesh_instance.queue_free()
	_ceiling_mesh_instance = null
	if _collision_body != null and is_instance_valid(_collision_body):
		_collision_body.queue_free()
	_collision_body = null
	_collision_shape = null


func _clear_props() -> void:
	if _props_root != null and is_instance_valid(_props_root):
		_props_root.queue_free()
	_props_root = null


func _clear_entities(env_zones: Array = []) -> void:
	if _entities_root != null and is_instance_valid(_entities_root):
		for child in _entities_root.get_children():
			if not is_instance_valid(child):
				continue
			if not env_zones.is_empty() and _is_retained_by_crew(child, env_zones):
				continue
			child.queue_free()
		_entities_root.queue_free()
	_entities_root = null


func _is_retained_by_crew(node: Node, env_zones: Array) -> bool:
	for child in node.get_children():
		if child is Grabbable3D and (child as Grabbable3D).current_holder != null:
			return true
	for z in env_zones:
		if z is PhysicsEnvironmentZone3D and (z as PhysicsEnvironmentZone3D).occupants.has(node):
			return true
	return false


func _compute_facet_color(
	s0: Dictionary,
	s1: Dictionary,
	s2: Dictionary,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	ix: int,
	iz: int,
	tri_idx: int,
	is_ceiling: bool
) -> Color:
	var n: Vector3 = (p1 - p0).cross(p2 - p0).normalized()
	var up_dot: float = absf(n.y)

	var rock_c: Color = ((s0["rock_color"] as Color) + (s1["rock_color"] as Color) + (s2["rock_color"] as Color)) / 3.0
	var dark_c: Color = ((s0["rock_dark_color"] as Color) + (s1["rock_dark_color"] as Color) + (s2["rock_dark_color"] as Color)) / 3.0
	var bio_c: Color = ((s0["bio_color"] as Color) + (s1["bio_color"] as Color) + (s2["bio_color"] as Color)) / 3.0
	var acc_c: Color = ((s0["accent_color"] as Color) + (s1["accent_color"] as Color) + (s2["accent_color"] as Color)) / 3.0
	var emit_s: float = (float(s0["emissive_strength"]) + float(s1["emissive_strength"]) + float(s2["emissive_strength"])) / 3.0
	var acc_n: float = (float(s0["accent_noise"]) + float(s1["accent_noise"]) + float(s2["accent_noise"])) / 3.0
	var arch: int = int(s0["archetype"])

	var primary_b: BiomeDef = s0.get("primary_biome", null) as BiomeDef
	var b_id: StringName = primary_b.biome_id if primary_b != null else BiomeCatalog.ID_RUST_KELP
	var avg_y: float = (p0.y + p1.y + p2.y) / 3.0

	# Mistura plana vs parede ingreme + musgo/corais/lava/acido conforme o bioma
	var base: Color = dark_c.lerp(rock_c, clampf(up_dot * 1.15, 0.0, 1.0))
	if is_ceiling:
		base = dark_c.darkened(0.16)
	elif up_dot > 0.74:
		var moss_w: float = 0.42 if arch == BiomeDef.TerrainArchetype.CORAL_REEF else 0.24
		base = base.lerp(bio_c, moss_w)

	# Variacao tonal deterministica por triangulo para estetica low-poly facetada
	var h: int = posmod((cell_xz.x * 73856093) ^ (cell_xz.y * 19349663) ^ (ix * 83492791) ^ (iz * 2654435761) ^ (tri_idx * 97), 1000)
	var jitter: float = (float(h) / 1000.0 - 0.5) * 0.20
	base = Color(
		clampf(base.r * (1.0 + jitter), 0.01, 1.0),
		clampf(base.g * (1.0 + jitter), 0.01, 1.0),
		clampf(base.b * (1.0 + jitter), 0.01, 1.0),
		0.0
	)

	# Efeitos irreais e costeiros de alto contraste por bioma
	if not is_ceiling and avg_y >= TerrainSampler.SEA_LEVEL_Y - 1.8:
		# Zona de ilha acima do nivel do mar: faixa de areia/cascalho na costa + vegetacao/rocha seca acima
		if avg_y <= TerrainSampler.SEA_LEVEL_Y + 3.2:
			base = base.lerp(Color(0.56, 0.50, 0.36, 1.0), 0.72)
		elif up_dot > 0.72:
			base = base.lerp(Color(0.20, 0.36, 0.19, 1.0), 0.76)
		else:
			base = base.lerp(Color(0.26, 0.27, 0.30, 1.0), 0.60)
	elif not is_ceiling and b_id == BiomeCatalog.ID_THERMAL_ABYSS:
		# Rios de lava incandescente nos vales baixos + fissuras nas encostas
		if (up_dot > 0.78 and avg_y < -82.0) or acc_n > 0.36:
			var lava_w: float = 0.95 if (up_dot > 0.78 and avg_y < -82.0) else clampf((acc_n - 0.36) * 2.5, 0.0, 0.9)
			base = base.lerp(Color(1.0, 0.36, 0.04, 1.0), lava_w)
			base.a = lava_w
	elif not is_ceiling and b_id == BiomeCatalog.ID_BIOTOXIC_MIRE:
		# Pocas e veios verde-acido radioativo nas areas planas/baixas
		if (up_dot > 0.80 and acc_n > 0.05) or acc_n > 0.38:
			var acid_w: float = clampf((acc_n + 0.15) * 1.4, 0.35, 0.95)
			base = base.lerp(Color(0.46, 1.0, 0.12, 1.0), acid_w * 0.85)
			base.a = acid_w * 0.9
	elif not is_ceiling and b_id == BiomeCatalog.ID_ELECTRO_RIFT:
		# Fissuras eletricas azul-violeta pulsando no basalto
		if acc_n > 0.30:
			var volt_w: float = clampf((acc_n - 0.30) * 2.6, 0.0, 0.92)
			base = base.lerp(Color(0.32, 0.62, 1.0, 1.0), volt_w)
			base.a = volt_w
	elif not is_ceiling and b_id == BiomeCatalog.ID_GLACIAL_SHELF:
		# Crosta gelada branca-ciano nas areas planas
		if up_dot > 0.78:
			base = base.lerp(Color(0.76, 0.92, 0.98, 1.0), 0.55)
	elif emit_s > 0.18 and acc_n > 0.28:
		var glow_w: float = clampf((acc_n - 0.28) * 2.3 * emit_s, 0.0, 0.9)
		base = base.lerp(acc_c, glow_w * 0.82)
		base.a = glow_w

	return base


func _compute_roof_top_y(s: Dictionary) -> float:
	var cy: float = float(s["ceiling_y"])
	var cm: float = clampf(float(s["ceiling_mask"]), 0.0, 1.0)
	var arch_dome: float = smoothstep(0.35, 0.90, cm)
	return cy + CEILING_BASE_THICKNESS + arch_dome * CEILING_EXTRA_THICKNESS


func _append_flat_triangle(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	colors: PackedColorArray,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	col: Color
) -> void:
	var n: Vector3 = (b - a).cross(c - a).normalized()
	if n.is_zero_approx():
		n = Vector3.UP
	verts.append(a)
	verts.append(b)
	verts.append(c)
	normals.append(n)
	normals.append(n)
	normals.append(n)
	colors.append(col)
	colors.append(col)
	colors.append(col)


func _append_lod_skirts(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	colors: PackedColorArray,
	samples: Array[Dictionary],
	subdivs: int,
	grid_w: int,
	half: float,
	step: float
) -> void:
	var drop := Vector3(0.0, -LOD1_SKIRT_DROP, 0.0)
	# Bordas Norte/Sul (iz = 0 e iz = subdivs)
	for ix: int in range(subdivs):
		var x0: float = -half + float(ix) * step
		var x1: float = x0 + step
		# Borda Norte (z = -half)
		var sn0: Dictionary = samples[ix]
		var sn1: Dictionary = samples[ix + 1]
		var pn0 := Vector3(x0, float(sn0["floor_y"]), -half)
		var pn1 := Vector3(x1, float(sn1["floor_y"]), -half)
		var cn: Color = (sn0["rock_dark_color"] as Color)
		cn.a = 0.0
		_append_flat_triangle(verts, normals, colors, pn0, pn0 + drop, pn1, cn)
		_append_flat_triangle(verts, normals, colors, pn1, pn0 + drop, pn1 + drop, cn)

		# Borda Sul (z = +half)
		var ss0: Dictionary = samples[subdivs * grid_w + ix]
		var ss1: Dictionary = samples[subdivs * grid_w + ix + 1]
		var ps0 := Vector3(x0, float(ss0["floor_y"]), half)
		var ps1 := Vector3(x1, float(ss1["floor_y"]), half)
		var cs: Color = (ss0["rock_dark_color"] as Color)
		cs.a = 0.0
		_append_flat_triangle(verts, normals, colors, ps0, ps1, ps0 + drop, cs)
		_append_flat_triangle(verts, normals, colors, ps1, ps1 + drop, ps0 + drop, cs)

	# Bordas Oeste/Leste (ix = 0 e ix = subdivs)
	for iz: int in range(subdivs):
		var z0: float = -half + float(iz) * step
		var z1: float = z0 + step
		# Borda Oeste (x = -half)
		var sw0: Dictionary = samples[iz * grid_w]
		var sw1: Dictionary = samples[(iz + 1) * grid_w]
		var pw0 := Vector3(-half, float(sw0["floor_y"]), z0)
		var pw1 := Vector3(-half, float(sw1["floor_y"]), z1)
		var cw: Color = (sw0["rock_dark_color"] as Color)
		cw.a = 0.0
		_append_flat_triangle(verts, normals, colors, pw0, pw1, pw0 + drop, cw)
		_append_flat_triangle(verts, normals, colors, pw1, pw1 + drop, pw0 + drop, cw)

		# Borda Leste (x = +half)
		var se0: Dictionary = samples[iz * grid_w + subdivs]
		var se1: Dictionary = samples[(iz + 1) * grid_w + subdivs]
		var pe0 := Vector3(half, float(se0["floor_y"]), z0)
		var pe1 := Vector3(half, float(se1["floor_y"]), z1)
		var ce: Color = (se0["rock_dark_color"] as Color)
		ce.a = 0.0
		_append_flat_triangle(verts, normals, colors, pe0, pe0 + drop, pe1, ce)
		_append_flat_triangle(verts, normals, colors, pe1, pe0 + drop, pe1 + drop, ce)


func _pack_array_mesh(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	colors: PackedColorArray
) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if verts.is_empty():
		return mesh
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _populate_lod0_props_and_pois(
	rng: RandomNumberGenerator,
	sampler: TerrainSampler,
	center_biome: BiomeDef
) -> void:
	_clear_props()
	_props_root = Node3D.new()
	_props_root.name = "LowPolyProps"
	add_child(_props_root)

	var rock_xforms: Array[Transform3D] = []
	var rock_colors: Array[Color] = []
	var kelp_xforms: Array[Transform3D] = []
	var kelp_colors: Array[Color] = []
	var coral_xforms: Array[Transform3D] = []
	var coral_colors: Array[Color] = []
	var crystal_xforms: Array[Transform3D] = []
	var crystal_colors: Array[Color] = []
	var mushroom_xforms: Array[Transform3D] = []
	var mushroom_colors: Array[Color] = []

	var half: float = CHUNK_SIZE_XZ * 0.46
	var scatter_attempts: int = 38

	for _i: int in range(scatter_attempts):
		var lx: float = rng.randf_range(-half, half)
		var lz: float = rng.randf_range(-half, half)
		var wx: float = position.x + lx
		var wz: float = position.z + lz
		if sampler.is_inside_any_stamp_inner(wx, wz, 6.0):
			continue

		var s: Dictionary = sampler.sample_point(wx, wz)
		var fy: float = float(s["floor_y"])
		var b: BiomeDef = s.get("primary_biome", center_biome) as BiomeDef
		var arch: int = int(s["archetype"])

		# Estima inclinacao local para plantar props apenas em terrenos adequados
		var fy_dx: float = sampler.sample_floor_y(wx + 2.5, wz) - fy
		var fy_dz: float = sampler.sample_floor_y(wx, wz + 2.5) - fy
		var slope: float = sqrt(fy_dx * fy_dx + fy_dz * fy_dz) / 2.5

		var yaw: float = rng.randf_range(0.0, TAU)
		var pos := Vector3(lx, fy, lz)

		# 1. Rochas facetadas low-poly (escala generosa para leitura forte)
		var rock_prob: float = 0.45 if (arch == BiomeDef.TerrainArchetype.ROCK_SPIRES or arch == BiomeDef.TerrainArchetype.CANYON) else 0.24
		if rng.randf() < rock_prob:
			var sc: float = rng.randf_range(2.2, 6.2)
			var xf := Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.25, 0.25), yaw, rng.randf_range(-0.25, 0.25))).scaled(Vector3(sc, sc * rng.randf_range(0.75, 1.85), sc)), pos + Vector3(0.0, sc * 0.22, 0.0))
			rock_xforms.append(xf)
			rock_colors.append((s["rock_color"] as Color).lerp(s["rock_dark_color"] as Color, rng.randf_range(0.15, 0.65)))
			continue

		if slope > 0.95:
			continue

		# 2. Corais / Bulbos Toxicos low-poly (grandes e coloridos)
		if arch == BiomeDef.TerrainArchetype.CORAL_REEF or arch == BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND or (b != null and b.biome_id == BiomeCatalog.ID_BIOTOXIC_MIRE):
			if rng.randf() < 0.64:
				var csc: float = rng.randf_range(2.0, 5.2)
				var cxf := Transform3D(Basis.from_euler(Vector3(0.0, yaw, rng.randf_range(-0.18, 0.18))).scaled(Vector3(csc, csc * rng.randf_range(0.9, 1.7), csc)), pos)
				coral_xforms.append(cxf)
				var c_tint: Color = (s["bio_color"] as Color).lerp(s["accent_color"] as Color, rng.randf_range(0.25, 0.78))
				coral_colors.append(c_tint)
				continue

		# 2.5 Cogumelos gigantes luminosos no Jardim de Fungos Abissais
		if b != null and b.biome_id == BiomeCatalog.ID_FUNGAL_GARDEN and fy < TerrainSampler.SEA_LEVEL_Y - 4.0:
			if rng.randf() < 0.72:
				var msc: float = rng.randf_range(2.2, 6.4)
				var mxf := Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.14, 0.14), yaw, rng.randf_range(-0.14, 0.14))).scaled(Vector3(msc, msc * rng.randf_range(0.85, 1.65), msc)), pos)
				mushroom_xforms.append(mxf)
				mushroom_colors.append((s["bio_color"] as Color).lerp(s["accent_color"] as Color, rng.randf_range(0.25, 0.85)))
				continue

		# 3. Algas / Kelp gigantes balancando (apenas submersas!)
		if fy < TerrainSampler.SEA_LEVEL_Y - 6.0 and ((b != null and (b.biome_id == BiomeCatalog.ID_RUST_KELP or b.biome_id == BiomeCatalog.ID_BIOTOXIC_MIRE)) or arch == BiomeDef.TerrainArchetype.FLAT or arch == BiomeDef.TerrainArchetype.CORAL_REEF):
			if rng.randf() < 0.54:
				var kh: float = rng.randf_range(2.0, 4.8)
				var kxf := Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3(rng.randf_range(1.4, 2.6), kh, rng.randf_range(1.4, 2.6))), pos)
				kelp_xforms.append(kxf)
				kelp_colors.append((s["bio_color"] as Color).lightened(rng.randf_range(-0.08, 0.16)))
				continue

		# 4. Cristais / Espinhos Emissivos gigantes (Cavernas, Lava, Biotoxico, Picos, Glacial, Eletromagnetico)
		if fy < TerrainSampler.SEA_LEVEL_Y - 2.0 and (arch == BiomeDef.TerrainArchetype.CAVERN or (b != null and (b.biome_id == BiomeCatalog.ID_BIOLUM_CAVERNS or b.biome_id == BiomeCatalog.ID_THERMAL_ABYSS or b.biome_id == BiomeCatalog.ID_BONE_PEAKS or b.biome_id == BiomeCatalog.ID_GLACIAL_SHELF or b.biome_id == BiomeCatalog.ID_ELECTRO_RIFT))):
			if rng.randf() < 0.60:
				var cr_sc: float = rng.randf_range(2.2, 5.8)
				var cr_xf := Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.35, 0.35), yaw, rng.randf_range(-0.35, 0.35))).scaled(Vector3(cr_sc, cr_sc * rng.randf_range(1.1, 2.4), cr_sc)), pos)
				crystal_xforms.append(cr_xf)
				crystal_colors.append(s["accent_color"] as Color)

	_spawn_multimesh_batch("RocksMultiMesh", _shared_rock_mesh, _make_lowpoly_prop_mat(0.90, 0.06, 0.0), rock_xforms, rock_colors, false)
	_spawn_multimesh_batch("CoralsMultiMesh", _shared_coral_mesh, _make_lowpoly_prop_mat(0.76, 0.04, 0.22), coral_xforms, coral_colors, false)
	_spawn_multimesh_batch("KelpMultiMesh", _shared_kelp_mesh, _shared_kelp_mat, kelp_xforms, kelp_colors, true)
	_spawn_multimesh_batch("CrystalsMultiMesh", _shared_crystal_mesh, _make_lowpoly_prop_mat(0.32, 0.15, 1.45), crystal_xforms, crystal_colors, false)
	_spawn_multimesh_batch("MushroomsMultiMesh", _shared_mushroom_mesh, _make_lowpoly_prop_mat(0.55, 0.04, 0.95), mushroom_xforms, mushroom_colors, false)

	# Pilares de caverna (Double-Heightmap + Pilares/Arcos low-poly)
	if has_cavern_ceiling:
		_build_cavern_pillars(rng, sampler, center_biome)

	# Landmarks especificos de bioma (boias enferrujadas, costelas de navio, jatos termais, ruina em Seamount natural)
	_build_chunk_landmarks(rng, sampler, center_biome)


func _spawn_multimesh_batch(
	batch_name: String,
	mesh: ArrayMesh,
	mat: Material,
	xforms: Array[Transform3D],
	colors: Array[Color],
	use_custom_phase: bool
) -> void:
	if xforms.is_empty() or mesh == null:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = use_custom_phase
	mm.mesh = mesh
	mm.instance_count = xforms.size()

	for i: int in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, colors[i])
		if use_custom_phase:
			mm.set_instance_custom_data(i, Color(float(i) * 0.37, 1.0, 0.0, 0.0))

	var mmi := MultiMeshInstance3D.new()
	mmi.name = batch_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_props_root.add_child(mmi)


func _build_cavern_pillars(rng: RandomNumberGenerator, sampler: TerrainSampler, biome: BiomeDef) -> void:
	var pillar_body := StaticBody3D.new()
	pillar_body.name = "CavernPillarsBody"
	pillar_body.collision_layer = 1
	pillar_body.collision_mask = 0
	_props_root.add_child(pillar_body)

	var rock_col: Color = biome.rock_secondary_color if biome != null else Color(0.05, 0.07, 0.09, 1.0)
	var acc_col: Color = biome.accent_glow_color if biome != null else Color(0.22, 0.90, 1.0, 1.0)
	var rock_mat := _make_solid_mat(rock_col, 0.92, 0.05, Color.BLACK, 0.0)
	var glow_mat := _make_solid_mat(acc_col, 0.30, 0.15, acc_col, 1.55)

	var count: int = rng.randi_range(1, 2)
	for i: int in range(count):
		var lx: float = rng.randf_range(-34.0, 34.0)
		var lz: float = rng.randf_range(-34.0, 34.0)
		var wx: float = position.x + lx
		var wz: float = position.z + lz
		if sampler.is_inside_any_stamp_inner(wx, wz, 14.0):
			continue
		var s: Dictionary = sampler.sample_point(wx, wz)
		if float(s["ceiling_mask"]) < 0.35:
			continue
		var fy: float = float(s["floor_y"])
		var cy: float = float(s["ceiling_y"])
		var h: float = maxf(12.0, cy - fy + 4.0)
		var mid_y: float = fy + h * 0.5 - 2.0
		var rad: float = rng.randf_range(2.2, 3.8)

		var col := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = rad
		shape.height = h
		col.shape = shape
		col.position = Vector3(lx, mid_y, lz)
		pillar_body.add_child(col)

		var mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = rad * 1.15
		cyl.bottom_radius = rad * 1.3
		cyl.height = h
		cyl.radial_segments = 6
		mi.mesh = cyl
		mi.material_override = rock_mat
		col.add_child(mi)

		# Anel cristalino/emissivo para leitura de silhueta no escuro
		var ring := MeshInstance3D.new()
		var ring_m := CylinderMesh.new()
		ring_m.top_radius = rad * 1.36
		ring_m.bottom_radius = rad * 1.36
		ring_m.height = 1.2
		ring_m.radial_segments = 6
		ring.mesh = ring_m
		ring.material_override = glow_mat
		ring.position = Vector3(0.0, rng.randf_range(-h * 0.15, h * 0.15), 0.0)
		col.add_child(ring)


func _build_chunk_landmarks(rng: RandomNumberGenerator, sampler: TerrainSampler, biome: BiomeDef) -> void:
	var landmark_body := StaticBody3D.new()
	landmark_body.name = "BiomeLandmarksBody"
	landmark_body.collision_layer = 1
	landmark_body.collision_mask = 0
	_props_root.add_child(landmark_body)

	var metal_col: Color = biome.metal_rust_color if biome != null else Color(0.32, 0.18, 0.11, 1.0)
	var rock_col: Color = biome.rock_secondary_color if biome != null else Color(0.06, 0.08, 0.08, 1.0)
	var glow_col: Color = biome.accent_glow_color if biome != null else Color(0.95, 0.62, 0.18, 1.0)
	var metal_mat := _make_solid_mat(metal_col, 0.72, 0.55, Color.BLACK, 0.0)
	var rock_mat := _make_solid_mat(rock_col, 0.94, 0.06, Color.BLACK, 0.0)
	var glow_mat := _make_solid_mat(glow_col, 0.25, 0.15, glow_col, 1.85)

	# 1. POI Natural no topo de um Monte Marinho (SEAMOUNT_ISLAND) nao-missao
	var center_s: Dictionary = sampler.sample_point(position.x, position.z)
	if int(center_s["archetype"]) == BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND:
		var sm_center: Vector2 = center_s["seamount_center"] as Vector2
		var half: float = CHUNK_SIZE_XZ * 0.5
		if absf(sm_center.x - position.x) <= half and absf(sm_center.y - position.z) <= half:
			if not sampler.is_inside_any_stamp_inner(sm_center.x, sm_center.y, 12.0):
				var sm_y: float = sampler.sample_floor_y(sm_center.x, sm_center.y)
				var lpos := Vector3(sm_center.x - position.x, sm_y, sm_center.y - position.z)
				_build_natural_seamount_ruin(landmark_body, lpos, metal_mat, glow_mat, glow_col)

	# 2. Marco tematico do bioma (1 a 2 por chunk LOD0)
	var lx: float = rng.randf_range(-32.0, 32.0)
	var lz: float = rng.randf_range(-32.0, 32.0)
	var wx: float = position.x + lx
	var wz: float = position.z + lz
	if sampler.is_inside_any_stamp_inner(wx, wz, 10.0):
		return
	var fy: float = sampler.sample_floor_y(wx, wz)
	var pos := Vector3(lx, fy, lz)

	var b_id: StringName = biome.biome_id if biome != null else BiomeCatalog.ID_RUST_KELP
	match b_id:
		BiomeCatalog.ID_RUST_KELP:
			_build_lowpoly_buoy(landmark_body, pos, metal_mat, glow_mat, glow_col)
		BiomeCatalog.ID_FOG_ARCHIPELAGO:
			if fy > TerrainSampler.SEA_LEVEL_Y + 6.0:
				_build_island_lighthouse(landmark_body, pos, metal_mat, rock_mat, glow_mat, glow_col)
			else:
				_build_lowpoly_buoy(landmark_body, pos, metal_mat, glow_mat, glow_col)
		BiomeCatalog.ID_HULL_GRAVEYARD:
			_build_lowpoly_wreck_ribs(landmark_body, pos, rng.randf_range(0.0, TAU), metal_mat, glow_mat)
		BiomeCatalog.ID_GLACIAL_SHELF:
			_build_hanging_icebergs(landmark_body, rng, sampler, glow_col)
		BiomeCatalog.ID_FUNGAL_GARDEN:
			_build_hero_giant_mushroom(landmark_body, pos, rng, rock_mat, glow_mat, glow_col)
		BiomeCatalog.ID_ELECTRO_RIFT:
			_build_electro_volt_pylon(landmark_body, pos, metal_mat, glow_mat, glow_col)
		BiomeCatalog.ID_THERMAL_ABYSS, BiomeCatalog.ID_BIOTOXIC_MIRE:
			_build_lowpoly_thermal_vent(landmark_body, pos, rock_mat, glow_mat, glow_col)
		BiomeCatalog.ID_BONE_PEAKS:
			_build_lowpoly_wreck_ribs(landmark_body, pos, rng.randf_range(0.0, TAU), rock_mat, glow_mat)
		BiomeCatalog.ID_VOID_MONOLITHS:
			_build_void_monoliths(landmark_body, rng, sampler, pos, glow_mat, glow_col)
		_:
			# Cavernas Bioluminescentes: monolito de cristal iluminado
			_build_lowpoly_crystal_beacon(landmark_body, pos, rock_mat, glow_mat, glow_col)


func _build_natural_seamount_ruin(parent: StaticBody3D, pos: Vector3, metal_mat: Material, glow_mat: Material, glow_col: Color) -> void:
	# Ruina industrial low-poly no topo de ilha natural submersa (exploracao livre EVA)
	_add_simple_box_col(parent, pos + Vector3(0.0, 0.5, 0.0), Vector3(11.0, 1.0, 11.0), metal_mat)
	for corner: Vector3 in [Vector3(-4.2, 3.2, -4.2), Vector3(4.2, 3.2, -4.2), Vector3(-4.2, 2.4, 4.2), Vector3(4.2, 3.6, 4.2)]:
		_add_simple_box_col(parent, pos + corner, Vector3(1.1, corner.y * 2.0, 1.1), metal_mat)
	_add_simple_box_col(parent, pos + Vector3(0.0, 5.8, -4.2), Vector3(9.6, 0.9, 1.4), metal_mat)
	var beacon_mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.9, 0.9, 0.9)
	beacon_mi.mesh = bm
	beacon_mi.material_override = glow_mat
	beacon_mi.position = pos + Vector3(0.0, 6.8, -4.2)
	parent.add_child(beacon_mi)

	var light := OmniLight3D.new()
	light.position = pos + Vector3(0.0, 7.2, -4.2)
	light.light_color = glow_col
	light.light_energy = 3.2
	light.omni_range = 24.0
	_props_root.add_child(light)


func _build_lowpoly_buoy(parent: StaticBody3D, pos: Vector3, metal_mat: Material, glow_mat: Material, glow_col: Color) -> void:
	var buoy_pos := pos + Vector3(0.0, 10.5, 0.0)
	var col := CollisionShape3D.new()
	var cyl_s := CylinderShape3D.new()
	cyl_s.radius = 1.2
	cyl_s.height = 2.8
	col.shape = cyl_s
	col.position = buoy_pos
	parent.add_child(col)

	var body_mi := MeshInstance3D.new()
	var body_m := CylinderMesh.new()
	body_m.top_radius = 0.9
	body_m.bottom_radius = 1.25
	body_m.height = 2.6
	body_m.radial_segments = 6
	body_mi.mesh = body_m
	body_mi.material_override = metal_mat
	col.add_child(body_mi)

	var chain_mi := MeshInstance3D.new()
	var chain_m := CylinderMesh.new()
	chain_m.top_radius = 0.08
	chain_m.bottom_radius = 0.08
	chain_m.height = 10.5
	chain_m.radial_segments = 5
	chain_mi.mesh = chain_m
	chain_mi.material_override = metal_mat
	chain_mi.position = Vector3(0.0, -5.25, 0.0)
	col.add_child(chain_mi)

	var lamp_mi := MeshInstance3D.new()
	var lamp_m := BoxMesh.new()
	lamp_m.size = Vector3(0.55, 0.55, 0.55)
	lamp_mi.mesh = lamp_m
	lamp_mi.material_override = glow_mat
	lamp_mi.position = Vector3(0.0, 1.8, 0.0)
	col.add_child(lamp_mi)

	var light := OmniLight3D.new()
	light.position = buoy_pos + Vector3(0.0, 2.2, 0.0)
	light.light_color = glow_col
	light.light_energy = 2.4
	light.omni_range = 18.0
	_props_root.add_child(light)


func _build_lowpoly_wreck_ribs(parent: StaticBody3D, pos: Vector3, yaw: float, metal_mat: Material, glow_mat: Material) -> void:
	var b := Basis(Vector3.UP, yaw)
	_add_simple_box_col(parent, pos + Vector3(0.0, 0.8, 0.0), Vector3(7.2, 1.1, 11.5), metal_mat, Vector3(0.12, yaw, -0.10))
	for rz: float in [-3.8, 0.0, 3.8]:
		var off_l: Vector3 = b * Vector3(-3.3, 3.6, rz)
		var off_r: Vector3 = b * Vector3(3.3, 3.6, rz)
		_add_simple_box_col(parent, pos + off_l, Vector3(1.0, 6.0, 1.0), metal_mat, Vector3(0.0, yaw, -0.34))
		_add_simple_box_col(parent, pos + off_r, Vector3(1.0, 6.0, 1.0), metal_mat, Vector3(0.0, yaw, 0.34))
	var beacon := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.75, 0.75, 0.75)
	beacon.mesh = bm
	beacon.material_override = glow_mat
	beacon.position = pos + Vector3(0.0, 2.0, 0.0)
	parent.add_child(beacon)


func _build_lowpoly_thermal_vent(parent: StaticBody3D, pos: Vector3, rock_mat: Material, glow_mat: Material, glow_col: Color) -> void:
	var col := CollisionShape3D.new()
	var cyl_s := CylinderShape3D.new()
	cyl_s.radius = 2.0
	cyl_s.height = 5.4
	col.shape = cyl_s
	col.position = pos + Vector3(0.0, 2.4, 0.0)
	parent.add_child(col)

	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = 1.0
	m.bottom_radius = 2.4
	m.height = 5.4
	m.radial_segments = 6
	mi.mesh = m
	mi.material_override = rock_mat
	col.add_child(mi)

	var core_mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.85
	cm.bottom_radius = 0.65
	cm.height = 0.6
	cm.radial_segments = 6
	core_mi.mesh = cm
	core_mi.material_override = glow_mat
	core_mi.position = Vector3(0.0, 2.8, 0.0)
	col.add_child(core_mi)

	var light := OmniLight3D.new()
	light.position = pos + Vector3(0.0, 5.6, 0.0)
	light.light_color = glow_col
	light.light_energy = 3.4
	light.omni_range = 20.0
	_props_root.add_child(light)

	# Jato termal ascendente que empurra o submarino / jogadores EVA
	var vent_hazard := PhysicalHazardArea3D.new()
	vent_hazard.name = "ThermalJetHazard"
	vent_hazard.position = pos + Vector3(0.0, 11.5, 0.0)
	vent_hazard.collision_layer = 0
	vent_hazard.collision_mask = 38
	vent_hazard.is_hazard_active = true
	vent_hazard.local_force_direction = Vector3(0.0, 1.0, 0.0)
	vent_hazard.push_acceleration = 16.0
	vent_hazard.disarm_held_items = false
	var h_col := CollisionShape3D.new()
	var h_cyl := CylinderShape3D.new()
	h_cyl.radius = 2.6
	h_cyl.height = 13.0
	h_col.shape = h_cyl
	vent_hazard.add_child(h_col)
	_props_root.add_child(vent_hazard)


func _build_island_lighthouse(parent: StaticBody3D, pos: Vector3, metal_mat: Material, rock_mat: Material, glow_mat: Material, glow_col: Color) -> void:
	# Farol costeiro low-poly no topo de ilhas acima d'agua
	_add_simple_box_col(parent, pos + Vector3(0.0, 1.0, 0.0), Vector3(7.0, 2.0, 7.0), rock_mat)
	var tower_col := CollisionShape3D.new()
	var tc_shape := CylinderShape3D.new()
	tc_shape.radius = 2.4
	tc_shape.height = 16.0
	tower_col.shape = tc_shape
	tower_col.position = pos + Vector3(0.0, 9.5, 0.0)
	parent.add_child(tower_col)

	var tower_mi := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 1.65
	tm.bottom_radius = 2.5
	tm.height = 16.0
	tm.radial_segments = 6
	tower_mi.mesh = tm
	tower_mi.material_override = metal_mat
	tower_col.add_child(tower_mi)

	var lantern := MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.top_radius = 1.45
	lm.bottom_radius = 1.45
	lm.height = 2.6
	lm.radial_segments = 6
	lantern.mesh = lm
	lantern.material_override = glow_mat
	lantern.position = Vector3(0.0, 9.2, 0.0)
	tower_col.add_child(lantern)

	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.15
	cm.bottom_radius = 2.1
	cm.height = 2.4
	cm.radial_segments = 6
	cap.mesh = cm
	cap.material_override = metal_mat
	cap.position = Vector3(0.0, 11.4, 0.0)
	tower_col.add_child(cap)

	var light := OmniLight3D.new()
	light.position = pos + Vector3(0.0, 19.0, 0.0)
	light.light_color = glow_col
	light.light_energy = 6.0
	light.omni_range = 48.0
	_props_root.add_child(light)


func _build_hanging_icebergs(parent: StaticBody3D, rng: RandomNumberGenerator, sampler: TerrainSampler, glow_col: Color) -> void:
	# Icebergs colossais invertidos pendurados a partir da superficie SEA_LEVEL_Y para baixo!
	var ice_mat := _make_solid_mat(Color(0.68, 0.90, 0.98, 1.0), 0.25, 0.08, glow_col, 0.35)
	var ice_deep_mat := _make_solid_mat(Color(0.30, 0.64, 0.82, 1.0), 0.30, 0.05, glow_col, 0.22)
	var count: int = rng.randi_range(2, 3)
	for _i: int in range(count):
		var lx: float = rng.randf_range(-38.0, 38.0)
		var lz: float = rng.randf_range(-38.0, 38.0)
		var wx: float = position.x + lx
		var wz: float = position.z + lz
		if sampler.is_inside_any_stamp_inner(wx, wz, 14.0):
			continue
		var fy: float = sampler.sample_floor_y(wx, wz)
		var max_drop: float = maxf(24.0, (TerrainSampler.SEA_LEVEL_Y - fy) * 0.58)
		var sub_depth: float = minf(rng.randf_range(34.0, 72.0), max_drop)
		var top_rad: float = rng.randf_range(7.5, 15.0)

		var col := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = top_rad * 0.65
		shape.height = sub_depth
		col.shape = shape
		col.position = Vector3(lx, TerrainSampler.SEA_LEVEL_Y - sub_depth * 0.5 + 2.0, lz)
		parent.add_child(col)

		# Parte submersa (cone invertido afiado apontando para baixo)
		var keel := MeshInstance3D.new()
		var km := CylinderMesh.new()
		km.top_radius = top_rad
		km.bottom_radius = top_rad * 0.12
		km.height = sub_depth
		km.radial_segments = 6
		keel.mesh = km
		keel.material_override = ice_deep_mat
		col.add_child(keel)

		# Ponta acima da superficie da agua
		var tip := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = top_rad * 0.28
		tm.bottom_radius = top_rad * 0.92
		tm.height = rng.randf_range(5.0, 11.0)
		tm.radial_segments = 6
		tip.mesh = tm
		tip.material_override = ice_mat
		tip.position = Vector3(0.0, sub_depth * 0.5 + tm.height * 0.45, 0.0)
		col.add_child(tip)


func _build_hero_giant_mushroom(parent: StaticBody3D, pos: Vector3, rng: RandomNumberGenerator, rock_mat: Material, glow_mat: Material, glow_col: Color) -> void:
	var h: float = rng.randf_range(16.0, 26.0)
	var cap_r: float = rng.randf_range(7.0, 12.5)
	var stem_col := CollisionShape3D.new()
	var sc := CylinderShape3D.new()
	sc.radius = 2.0
	sc.height = h
	stem_col.shape = sc
	stem_col.position = pos + Vector3(0.0, h * 0.5, 0.0)
	parent.add_child(stem_col)

	var stem_mi := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 1.4
	sm.bottom_radius = 2.8
	sm.height = h
	sm.radial_segments = 6
	stem_mi.mesh = sm
	stem_mi.material_override = rock_mat
	stem_col.add_child(stem_mi)

	var cap_mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = cap_r * 0.35
	cm.bottom_radius = cap_r
	cm.height = 4.8
	cm.radial_segments = 7
	cap_mi.mesh = cm
	cap_mi.material_override = glow_mat
	cap_mi.position = Vector3(0.0, h * 0.5 + 1.4, 0.0)
	stem_col.add_child(cap_mi)

	var light := OmniLight3D.new()
	light.position = pos + Vector3(0.0, h - 1.5, 0.0)
	light.light_color = glow_col
	light.light_energy = 4.2
	light.omni_range = 32.0
	_props_root.add_child(light)


func _build_electro_volt_pylon(parent: StaticBody3D, pos: Vector3, metal_mat: Material, glow_mat: Material, glow_col: Color) -> void:
	# Torre eletromagnetica colossal com bobinas brilhantes
	var h: float = 30.0
	_add_simple_box_col(parent, pos + Vector3(0.0, h * 0.5, 0.0), Vector3(3.2, h, 3.2), metal_mat)
	for ry: float in [12.0, 19.0, 26.0]:
		var coil := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 3.8
		cm.bottom_radius = 3.8
		cm.height = 1.1
		cm.radial_segments = 6
		coil.mesh = cm
		coil.material_override = glow_mat
		coil.position = pos + Vector3(0.0, ry, 0.0)
		parent.add_child(coil)
	var orb := MeshInstance3D.new()
	var om := SphereMesh.new()
	om.radius = 2.4
	om.height = 4.8
	om.radial_segments = 6
	om.rings = 3
	orb.mesh = om
	orb.material_override = glow_mat
	orb.position = pos + Vector3(0.0, h + 2.2, 0.0)
	parent.add_child(orb)

	var light := OmniLight3D.new()
	light.position = pos + Vector3(0.0, h + 2.5, 0.0)
	light.light_color = glow_col
	light.light_energy = 5.0
	light.omni_range = 36.0
	_props_root.add_child(light)


func _build_void_monoliths(parent: StaticBody3D, rng: RandomNumberGenerator, sampler: TerrainSampler, pos: Vector3, glow_mat: Material, glow_col: Color) -> void:
	# Obeliscos e portais megaliticos perfeitos emergindo da fossa escura do Vazio
	var obsidian_mat := _make_solid_mat(Color(0.04, 0.04, 0.06, 1.0), 0.35, 0.45, Color.BLACK, 0.0)
	var h1: float = rng.randf_range(46.0, 76.0)
	var w1: float = rng.randf_range(5.5, 9.0)
	_add_simple_box_col(parent, pos + Vector3(0.0, h1 * 0.5, 0.0), Vector3(w1, h1, w1 * 0.6), obsidian_mat, Vector3(0.0, rng.randf_range(0.0, TAU), 0.0))

	# Faixa fina luminosa cortando o monolito (contraste semi-horror megalitico)
	var band := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w1 + 0.5, 1.1, w1 * 0.6 + 0.5)
	band.mesh = bm
	band.material_override = glow_mat
	band.position = pos + Vector3(0.0, h1 * 0.72, 0.0)
	parent.add_child(band)

	# Segundo obelisco / portal geometrico em outro ponto do chunk
	var lx2: float = rng.randf_range(-34.0, 34.0)
	var lz2: float = rng.randf_range(-34.0, 34.0)
	var wx2: float = position.x + lx2
	var wz2: float = position.z + lz2
	if not sampler.is_inside_any_stamp_inner(wx2, wz2, 12.0):
		var fy2: float = sampler.sample_floor_y(wx2, wz2)
		var h2: float = rng.randf_range(34.0, 58.0)
		_add_simple_box_col(parent, Vector3(lx2 - 11.0, fy2 + h2 * 0.5, lz2), Vector3(4.5, h2, 4.5), obsidian_mat)
		_add_simple_box_col(parent, Vector3(lx2 + 11.0, fy2 + h2 * 0.5, lz2), Vector3(4.5, h2, 4.5), obsidian_mat)
		_add_simple_box_col(parent, Vector3(lx2, fy2 + h2 + 2.0, lz2), Vector3(28.0, 4.5, 5.0), obsidian_mat)

	var light := OmniLight3D.new()
	light.position = pos + Vector3(0.0, h1 * 0.75, 0.0)
	light.light_color = glow_col
	light.light_energy = 4.0
	light.omni_range = 34.0
	_props_root.add_child(light)


func _build_lowpoly_crystal_beacon(parent: StaticBody3D, pos: Vector3, rock_mat: Material, glow_mat: Material, glow_col: Color) -> void:
	_add_simple_box_col(parent, pos + Vector3(0.0, 1.0, 0.0), Vector3(3.2, 2.0, 3.2), rock_mat)
	var spike := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.15
	sm.bottom_radius = 1.0
	sm.height = 6.5
	sm.radial_segments = 5
	spike.mesh = sm
	spike.material_override = glow_mat
	spike.position = pos + Vector3(0.0, 4.4, 0.0)
	parent.add_child(spike)

	var light := OmniLight3D.new()
	light.position = pos + Vector3(0.0, 5.6, 0.0)
	light.light_color = glow_col
	light.light_energy = 3.0
	light.omni_range = 22.0
	_props_root.add_child(light)


func _add_simple_box_col(
	parent: StaticBody3D,
	local_pos: Vector3,
	box_size: Vector3,
	mat: Material,
	euler: Vector3 = Vector3.ZERO
) -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_size
	col.shape = shape
	col.position = local_pos
	col.rotation = euler
	parent.add_child(col)

	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = box_size
	mi.mesh = bm
	mi.material_override = mat
	col.add_child(mi)


func _populate_lod0_entities(
	rng: RandomNumberGenerator,
	sampler: TerrainSampler,
	center_biome: BiomeDef,
	pools: Dictionary,
	spawn_server_entities: bool,
	spawn_loot_items: bool,
	disable_enemies: bool,
	disable_hazards: bool
) -> void:
	_clear_entities()
	_entities_root = Node3D.new()
	_entities_root.name = "ChunkEntities"
	add_child(_entities_root)

	var half: float = CHUNK_SIZE_XZ * 0.42
	var loot_pool: Array = pools.get("loot", []) as Array
	var enemy_pool: Array = pools.get("enemy", []) as Array
	var hazard_pool: Array = pools.get("hazard", []) as Array
	var nest_pool: Array = pools.get("nest", []) as Array
	var tool_pool: Array = pools.get("tool", []) as Array

	var enemy_scale: float = center_biome.get_tier_scaled_enemy_multiplier(difficulty_tier) if center_biome != null else 1.0

	# 1. Loot fisico (Host/Solo; replicado pelo CoopItemSync3D)
	if spawn_server_entities and spawn_loot_items and not loot_pool.is_empty():
		var loot_count: int = 2 if primary_archetype != BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND else 3
		for i: int in range(loot_count):
			if rng.randf() > 0.78:
				continue
			var lx: float = rng.randf_range(-half, half)
			var lz: float = rng.randf_range(-half, half)
			var wx: float = position.x + lx
			var wz: float = position.z + lz
			if sampler.is_inside_any_stamp_inner(wx, wz, 8.0):
				continue
			var fy: float = sampler.sample_floor_y(wx, wz)
			var ps: PackedScene = loot_pool[rng.randi_range(0, loot_pool.size() - 1)] as PackedScene
			if ps == null:
				continue
			var inst: Node3D = ps.instantiate() as Node3D
			if inst != null:
				inst.name = "Loot_%d_%d_%d" % [cell_xz.x, cell_xz.y, i]
				inst.set_meta(&"_sector_dynamic", true)
				_entities_root.add_child(inst)
				inst.position = Vector3(lx, fy + 2.2, lz)
				register_owned_dynamic_node(inst)

	# 2. Veio coletavel (cristais/minerios) deterministico
	if not tool_pool.is_empty() and rng.randf() < 0.65:
		var lx: float = rng.randf_range(-half, half)
		var lz: float = rng.randf_range(-half, half)
		var wx: float = position.x + lx
		var wz: float = position.z + lz
		if not sampler.is_inside_any_stamp_inner(wx, wz, 8.0):
			var fy: float = sampler.sample_floor_y(wx, wz)
			var ps_t: PackedScene = tool_pool[rng.randi_range(0, tool_pool.size() - 1)] as PackedScene
			if ps_t != null:
				var t_inst: Node3D = ps_t.instantiate() as Node3D
				if t_inst != null:
					t_inst.name = "ToolNode_%d_%d" % [cell_xz.x, cell_xz.y]
					t_inst.set_meta(&"_sector_dynamic", true)
					_entities_root.add_child(t_inst)
					t_inst.position = Vector3(lx, fy + 0.6, lz)
					register_owned_dynamic_node(t_inst)

	# 3. Criaturas (deterministicas Host+Cliente; respeita disable_enemies!)
	if not disable_enemies and not enemy_pool.is_empty():
		var enemy_count: int = 2 + mini(2, difficulty_tier - 1)
		for i: int in range(enemy_count):
			if rng.randf() > 0.62:
				continue
			var lx: float = rng.randf_range(-half, half)
			var lz: float = rng.randf_range(-half, half)
			var wx: float = position.x + lx
			var wz: float = position.z + lz
			if sampler.is_inside_any_stamp_inner(wx, wz, 14.0):
				continue
			var s: Dictionary = sampler.sample_point(wx, wz)
			var fy: float = float(s["floor_y"])
			var cy: float = float(s["ceiling_y"])
			var spawn_y: float = fy + rng.randf_range(5.0, minf(16.0, maxf(6.0, cy - fy - 5.0)))
			var ps_e: PackedScene = enemy_pool[rng.randi_range(0, enemy_pool.size() - 1)] as PackedScene
			if ps_e == null:
				continue
			var mob: Node3D = ps_e.instantiate() as Node3D
			if mob != null:
				mob.name = "Mob_%d_%d_%d" % [cell_xz.x, cell_xz.y, i]
				mob.set_meta(&"_sector_dynamic", true)
				_entities_root.add_child(mob)
				mob.position = Vector3(lx, spawn_y, lz)
				var hc: HealthComponent = WeaponHitUtils.find_health_component(mob, false)
				if hc != null and enemy_scale > 1.01:
					hc.max_health *= enemy_scale
					hc.current_health = hc.max_health
				register_owned_dynamic_node(mob)

	# 4. Perigos / Minas Navais (respeita disable_hazards!)
	if not disable_hazards and not hazard_pool.is_empty():
		for i: int in range(2):
			if rng.randf() > 0.48:
				continue
			var lx: float = rng.randf_range(-half, half)
			var lz: float = rng.randf_range(-half, half)
			var wx: float = position.x + lx
			var wz: float = position.z + lz
			if sampler.is_inside_any_stamp_inner(wx, wz, 14.0):
				continue
			var fy: float = sampler.sample_floor_y(wx, wz)
			var ps_h: PackedScene = hazard_pool[rng.randi_range(0, hazard_pool.size() - 1)] as PackedScene
			if ps_h == null:
				continue
			var haz: Node3D = ps_h.instantiate() as Node3D
			if haz != null:
				haz.name = "Haz_%d_%d_%d" % [cell_xz.x, cell_xz.y, i]
				haz.set_meta(&"_sector_dynamic", true)
				_entities_root.add_child(haz)
				haz.position = Vector3(lx, fy + rng.randf_range(6.0, 14.0), lz)
				register_owned_dynamic_node(haz)

	# 5. Ninho de criaturas com guardioes e bau de recompensa populado (respeita disable_enemies!)
	if not disable_enemies and not nest_pool.is_empty() and rng.randf() < 0.45:
		var lx: float = rng.randf_range(-half * 0.8, half * 0.8)
		var lz: float = rng.randf_range(-half * 0.8, half * 0.8)
		var wx: float = position.x + lx
		var wz: float = position.z + lz
		if not sampler.is_inside_any_stamp_inner(wx, wz, 14.0):
			var fy: float = sampler.sample_floor_y(wx, wz)
			if fy < TerrainSampler.SEA_LEVEL_Y - 4.0:
				var ps_n: PackedScene = nest_pool[rng.randi_range(0, nest_pool.size() - 1)] as PackedScene
				if ps_n != null:
					var nest: Node3D = ps_n.instantiate() as Node3D
					if nest != null:
						nest.name = "Nest_%d_%d" % [cell_xz.x, cell_xz.y]
						nest.set_meta(&"_sector_dynamic", true)
						_entities_root.add_child(nest)
						nest.position = Vector3(lx, fy + 0.6, lz)
						register_owned_dynamic_node(nest)
						if nest is CreatureNest3D:
							var cn := nest as CreatureNest3D
							var typed_enemies: Array[PackedScene] = []
							for ep in enemy_pool:
								if ep is PackedScene:
									typed_enemies.append(ep as PackedScene)
							if not typed_enemies.is_empty():
								cn.guardian_scenes = typed_enemies
							if cn.reward_chest != null:
								cn.reward_chest.loot_pool = _build_rich_chest_loot_pool(loot_pool)
								cn.reward_chest.drop_count = 3
							if spawn_server_entities:
								var guards: Array[Node3D] = cn.spawn_guardians(_entities_root, rng, enemy_scale)
								for g_node in guards:
									register_owned_dynamic_node(g_node)

	# 6. Plantas Carnivoras Abissais (Algas, Biotoxico, Fungos, Cavernas + ocasionais em Arquipelago/Cascos — respeita disable_enemies!)
	var b_id: StringName = center_biome.biome_id if center_biome != null else BiomeCatalog.ID_RUST_KELP
	var plant_rich: bool = (
		b_id == BiomeCatalog.ID_RUST_KELP
		or b_id == BiomeCatalog.ID_BIOTOXIC_MIRE
		or b_id == BiomeCatalog.ID_FUNGAL_GARDEN
		or b_id == BiomeCatalog.ID_BIOLUM_CAVERNS
	)
	if not disable_enemies and (plant_rich or rng.randf() < 0.55):
		var plant_count: int = rng.randi_range(1, 2) if plant_rich else 1
		for pi: int in range(plant_count):
			var px: float = rng.randf_range(-half, half)
			var pz: float = rng.randf_range(-half, half)
			var pwx: float = position.x + px
			var pwz: float = position.z + pz
			if sampler.is_inside_any_stamp_inner(pwx, pwz, 12.0):
				continue
			var pfy: float = sampler.sample_floor_y(pwx, pwz)
			if pfy >= TerrainSampler.SEA_LEVEL_Y - 3.5:
				continue
			var plant := CarnivorousPlant.new()
			plant.name = "CarnivorousPlant_%d_%d_%d" % [cell_xz.x, cell_xz.y, pi]
			if center_biome != null:
				plant.stem_color = center_biome.bio_moss_color.darkened(0.35)
				plant.biome_accent_color = center_biome.accent_glow_color
			_entities_root.add_child(plant)
			plant.position = Vector3(px, pfy, pz)
			plant.rotation.y = rng.randf_range(0.0, TAU)
			register_owned_dynamic_node(plant)

	# 7. Objetos Bio Interagiveis (Bolsas de O2, Bulbos Luminosos, Glandulas Acidas)
	var bio_count: int = rng.randi_range(1, 2)
	for bi: int in range(bio_count):
		var bx: float = rng.randf_range(-half, half)
		var bz: float = rng.randf_range(-half, half)
		var bwx: float = position.x + bx
		var bwz: float = position.z + bz
		if sampler.is_inside_any_stamp_inner(bwx, bwz, 10.0):
			continue
		var bfy: float = sampler.sample_floor_y(bwx, bwz)
		if bfy >= TerrainSampler.SEA_LEVEL_Y - 2.5:
			continue
		var bio := BioInteractable.new()
		bio.name = "BioObject_%d_%d_%d" % [cell_xz.x, cell_xz.y, bi]
		if b_id == BiomeCatalog.ID_BIOTOXIC_MIRE or b_id == BiomeCatalog.ID_THERMAL_ABYSS:
			bio.bio_type = BioInteractable.BioType.ACID_GLAND_SAC if bi == 0 else BioInteractable.BioType.OXYGEN_VENT_POD
		elif b_id == BiomeCatalog.ID_BIOLUM_CAVERNS or b_id == BiomeCatalog.ID_FUNGAL_GARDEN or b_id == BiomeCatalog.ID_VOID_MONOLITHS:
			bio.bio_type = BioInteractable.BioType.LUMINOUS_SPORE_BULB if bi == 0 else BioInteractable.BioType.OXYGEN_VENT_POD
		else:
			bio.bio_type = BioInteractable.BioType.OXYGEN_VENT_POD if bi == 0 else BioInteractable.BioType.LUMINOUS_SPORE_BULB
		if center_biome != null:
			bio.accent_color = center_biome.accent_glow_color
		_entities_root.add_child(bio)
		bio.position = Vector3(bx, bfy, bz)
		register_owned_dynamic_node(bio)

	# 8. Baus Escondidos (destrancados, escondidos em fendas/ilhas/rochas com loot rico)
	if rng.randf() < 0.44:
		var cx_l: float = rng.randf_range(-half * 0.85, half * 0.85)
		var cz_l: float = rng.randf_range(-half * 0.85, half * 0.85)
		var cwx: float = position.x + cx_l
		var cwz: float = position.z + cz_l
		if not sampler.is_inside_any_stamp_inner(cwx, cwz, 10.0):
			var cfy: float = sampler.sample_floor_y(cwx, cwz)
			var chest: LootChest3D = _build_hidden_treasure_chest(loot_pool)
			chest.name = "HiddenChest_%d_%d" % [cell_xz.x, cell_xz.y]
			_entities_root.add_child(chest)
			chest.position = Vector3(cx_l, cfy + 0.05, cz_l)
			chest.rotation.y = rng.randf_range(0.0, TAU)
			register_owned_dynamic_node(chest)

	# 9. Objetos Raros Escondidos: Santuario da Excalibur Abissal na Pedra!
	# Garante 1 santuario perto do inicio em (1, -2) + spawn raro (8%) em biomas especiais
	var is_guaranteed_shrine: bool = (cell_xz == Vector2i(1, -2))
	var rare_roll: bool = (
		primary_archetype == BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND
		or primary_archetype == BiomeDef.TerrainArchetype.SURFACE_ARCHIPELAGO
		or primary_archetype == BiomeDef.TerrainArchetype.VOID_MONOLITHS
		or primary_archetype == BiomeDef.TerrainArchetype.CAVERN
		or primary_archetype == BiomeDef.TerrainArchetype.ROCK_SPIRES
	) and rng.randf() < 0.09
	if is_guaranteed_shrine or rare_roll:
		var sx: float = 0.0 if is_guaranteed_shrine else rng.randf_range(-28.0, 28.0)
		var sz: float = 0.0 if is_guaranteed_shrine else rng.randf_range(-28.0, 28.0)
		var swx: float = position.x + sx
		var swz: float = position.z + sz
		if not sampler.is_inside_any_stamp_inner(swx, swz, 8.0):
			var sfy: float = sampler.sample_floor_y(swx, swz)
			var shrine := RareRelicShrine.new()
			shrine.name = "ExcaliburShrine_%d_%d" % [cell_xz.x, cell_xz.y]
			_entities_root.add_child(shrine)
			shrine.position = Vector3(sx, sfy, sz)
			register_owned_dynamic_node(shrine)


func _build_rich_chest_loot_pool(base_loot_pool: Array) -> Array[PackedScene]:
	var out: Array[PackedScene] = []
	for path: String in [SCENE_ANCIENT_RELIC, SCENE_BIO_AMBER, SCENE_VOID_SHARD]:
		if ResourceLoader.exists(path):
			var ps: PackedScene = load(path) as PackedScene
			if ps != null:
				out.append(ps)
	for raw in base_loot_pool:
		if raw is PackedScene and not out.has(raw):
			out.append(raw as PackedScene)
	return out


func _build_hidden_treasure_chest(base_loot_pool: Array) -> LootChest3D:
	var chest := LootChest3D.new()
	chest.start_locked = false
	chest.drop_count = 3
	chest.loot_pool = _build_rich_chest_loot_pool(base_loot_pool)
	chest.collision_layer = 1
	chest.collision_mask = 0

	var iron_mat := _make_solid_mat(Color(0.22, 0.20, 0.19, 1.0), 0.72, 0.65, Color.BLACK, 0.0)
	var brass_mat := _make_solid_mat(Color(0.84, 0.64, 0.22, 1.0), 0.35, 0.85, Color(0.85, 0.65, 0.2, 1.0), 0.35)

	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.15, 0.85, 0.75)
	col.shape = bs
	col.position = Vector3(0.0, 0.42, 0.0)
	chest.add_child(col)

	var body_mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.1, 0.52, 0.72)
	body_mi.mesh = bm
	body_mi.material_override = iron_mat
	body_mi.position = Vector3(0.0, 0.26, 0.0)
	chest.add_child(body_mi)

	var trim_mi := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(1.14, 0.10, 0.76)
	trim_mi.mesh = tm
	trim_mi.material_override = brass_mat
	trim_mi.position = Vector3(0.0, 0.48, 0.0)
	chest.add_child(trim_mi)

	var lid_pivot := Node3D.new()
	lid_pivot.name = "LidPivot"
	lid_pivot.position = Vector3(0.0, 0.52, -0.36)
	chest.add_child(lid_pivot)
	var lid_mi := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(1.12, 0.24, 0.74)
	lid_mi.mesh = lm
	lid_mi.material_override = iron_mat
	lid_mi.position = Vector3(0.0, 0.12, 0.36)
	lid_pivot.add_child(lid_mi)
	chest.lid_pivot = lid_pivot

	var glint := OmniLight3D.new()
	glint.position = Vector3(0.0, 0.95, 0.0)
	glint.light_color = Color(1.0, 0.82, 0.34, 1.0)
	glint.light_energy = 1.6
	glint.omni_range = 9.0
	chest.add_child(glint)
	chest.lock_light = glint

	var inter := Interactable3D.new()
	inter.name = "Interactable3D"
	inter.collision_layer = 16
	inter.collision_mask = 0
	inter.action_prompt = "[E] Abrir Baú Escondido"
	inter.hold_duration = 0.65
	var icol := CollisionShape3D.new()
	var ishp := SphereShape3D.new()
	ishp.radius = 1.4
	icol.shape = ishp
	icol.position = Vector3(0.0, 0.5, 0.0)
	inter.add_child(icol)
	chest.add_child(inter)
	chest.interactable = inter

	var sfx := SpatialSoundEmitter3D.new()
	sfx.name = "OpenSound"
	sfx.preset_id = &"metal_clank"
	sfx.max_distance = 22.0
	chest.add_child(sfx)
	chest.open_sound = sfx

	return chest


static func _ensure_shared_resources() -> void:
	if _shared_terrain_mat == null:
		_shared_terrain_mat = ShaderMaterial.new()
		_shared_terrain_mat.shader = TERRAIN_SHADER

	if _shared_kelp_mat == null:
		_shared_kelp_mat = ShaderMaterial.new()
		_shared_kelp_mat.shader = KELP_SHADER

	if _shared_rock_mesh == null:
		_shared_rock_mesh = _build_lowpoly_rock_mesh()
	if _shared_kelp_mesh == null:
		_shared_kelp_mesh = _build_lowpoly_kelp_mesh()
	if _shared_coral_mesh == null:
		_shared_coral_mesh = _build_lowpoly_coral_mesh()
	if _shared_crystal_mesh == null:
		_shared_crystal_mesh = _build_lowpoly_crystal_mesh()
	if _shared_mushroom_mesh == null:
		_shared_mushroom_mesh = _build_lowpoly_mushroom_mesh()


static func _make_lowpoly_prop_mat(rough: float, metal: float, emit: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = rough
	mat.metallic = metal
	if emit > 0.01:
		mat.emission_enabled = true
		mat.emission = Color(1.0, 1.0, 1.0, 1.0)
		mat.emission_energy_multiplier = emit
	return mat


static func _make_solid_mat(col: Color, rough: float, metal: float, emit_col: Color, emit_energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = metal
	if emit_energy > 0.01:
		mat.emission_enabled = true
		mat.emission = emit_col
		mat.emission_energy_multiplier = emit_energy
	return mat


static func _build_lowpoly_rock_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sp := SphereMesh.new()
	sp.radius = 1.0
	sp.height = 1.5
	sp.radial_segments = 6
	sp.rings = 3
	st.append_from(sp, 0, Transform3D.IDENTITY)
	st.generate_normals()
	return st.commit()


static func _build_lowpoly_kelp_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var segs: int = 5
	var seg_h: float = 1.65
	var w_base: float = 0.34
	for i: int in range(segs):
		var y0: float = float(i) * seg_h
		var y1: float = y0 + seg_h
		var w0: float = w_base * (1.0 - float(i) / float(segs + 1))
		var w1: float = w_base * (1.0 - float(i + 1) / float(segs + 1))
		var twist0: float = float(i) * 0.45
		var twist1: float = float(i + 1) * 0.45
		var p00 := Vector3(-cos(twist0) * w0, y0, -sin(twist0) * w0)
		var p10 := Vector3(cos(twist0) * w0, y0, sin(twist0) * w0)
		var p01 := Vector3(-cos(twist1) * w1, y1, -sin(twist1) * w1)
		var p11 := Vector3(cos(twist1) * w1, y1, sin(twist1) * w1)
		var n: Vector3 = (p10 - p00).cross(p11 - p00).normalized()
		if n.is_zero_approx():
			n = Vector3.FORWARD
		for pt: Vector3 in [p00, p10, p11, p00, p11, p01]:
			verts.append(pt)
			norms.append(n)
			cols.append(Color.WHITE)
	var mesh := ArrayMesh.new()
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


static func _build_lowpoly_coral_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var branches: Array[Dictionary] = [
		{"pos": Vector3(0.0, 0.9, 0.0), "rot": Vector3(0.0, 0.0, 0.0), "r_top": 0.42, "r_bot": 0.24, "h": 1.8},
		{"pos": Vector3(0.55, 1.05, 0.25), "rot": Vector3(0.2, 0.4, -0.45), "r_top": 0.34, "r_bot": 0.16, "h": 1.4},
		{"pos": Vector3(-0.5, 0.95, -0.2), "rot": Vector3(-0.25, -0.3, 0.48), "r_top": 0.32, "r_bot": 0.16, "h": 1.35},
	]
	for b in branches:
		var cyl := CylinderMesh.new()
		cyl.top_radius = float(b["r_top"])
		cyl.bottom_radius = float(b["r_bot"])
		cyl.height = float(b["h"])
		cyl.radial_segments = 5
		var xf := Transform3D(Basis.from_euler(b["rot"] as Vector3), b["pos"] as Vector3)
		st.append_from(cyl, 0, xf)
	st.generate_normals()
	return st.commit()


static func _build_lowpoly_crystal_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var spikes: Array[Dictionary] = [
		{"pos": Vector3(0.0, 1.35, 0.0), "rot": Vector3(0.0, 0.0, 0.0), "r_bot": 0.36, "h": 2.7},
		{"pos": Vector3(0.38, 0.95, 0.22), "rot": Vector3(0.25, 0.6, -0.38), "r_bot": 0.25, "h": 1.9},
		{"pos": Vector3(-0.32, 0.85, -0.28), "rot": Vector3(-0.32, 0.2, 0.36), "r_bot": 0.22, "h": 1.7},
	]
	for sp in spikes:
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.04
		cyl.bottom_radius = float(sp["r_bot"])
		cyl.height = float(sp["h"])
		cyl.radial_segments = 5
		var xf := Transform3D(Basis.from_euler(sp["rot"] as Vector3), sp["pos"] as Vector3)
		st.append_from(cyl, 0, xf)
	st.generate_normals()
	return st.commit()


static func _build_lowpoly_mushroom_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stem := CylinderMesh.new()
	stem.top_radius = 0.22
	stem.bottom_radius = 0.36
	stem.height = 1.6
	stem.radial_segments = 5
	st.append_from(stem, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.8, 0.0)))
	var cap := CylinderMesh.new()
	cap.top_radius = 0.32
	cap.bottom_radius = 1.15
	cap.height = 0.65
	cap.radial_segments = 6
	st.append_from(cap, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, 1.72, 0.0)))
	st.generate_normals()
	return st.commit()
