@tool
class_name AbyssalTerrainSampler
extends RefCounted
## Amostrador deterministico de terreno Noise + Voronoi Progressivo com 6 Modificadores de Relevo
## e Terrain Stamping suave (Bunker + Ilhas de Missao).
## Garante continuidade C1 entre chunks e fronteiras de bioma (zero degraus ou costuras).

const BiomeDef := preload("res://addons/endless_sector_3d/abyssal_biome_definition.gd")
const BiomeCatalog := preload("res://addons/endless_sector_3d/abyssal_biome_catalog.gd")

const SEA_LEVEL_Y: float = 120.0
const VORONOI_CELL_SIZE: float = 820.0
const VORONOI_SHARPNESS: float = 11.5
const DOMAIN_WARP_AMP: float = 110.0
const BUNKER_SAFE_RADIUS: float = 115.0
const MIN_CAVERN_HEADROOM: float = 32.0
const SEAMOUNT_OUTER_RADIUS: float = 155.0
const SEAMOUNT_PLATEAU_RADIUS: float = 46.0

var world_seed: int = 4242
var biomes: Array[BiomeDef] = []
var biome_registry: AbyssalBiomeRegistry = null

var _eval_ctx: BiomeTerrainContext = BiomeTerrainContext.new()
var _warp_x: FastNoiseLite = null
var _warp_z: FastNoiseLite = null
var _base_fbm: FastNoiseLite = null
var _canyon_noise: FastNoiseLite = null
var _spire_noise: FastNoiseLite = null
var _terrace_noise: FastNoiseLite = null
var _ceiling_noise: FastNoiseLite = null
var _accent_noise: FastNoiseLite = null

var _stamps: Dictionary = {} # StringName -> Dictionary
var _cell_cache: Dictionary = {} # Vector2i -> Dictionary


func _init(p_seed: int = 4242, p_biomes: Array[BiomeDef] = [], p_registry: AbyssalBiomeRegistry = null) -> void:
	configure(p_seed, p_biomes, p_registry)


func configure(p_seed: int, p_biomes: Array[BiomeDef] = [], p_registry: AbyssalBiomeRegistry = null) -> void:
	world_seed = p_seed if p_seed != 0 else 4242
	biome_registry = p_registry
	if not p_biomes.is_empty():
		biomes = p_biomes
	elif biome_registry != null and not biome_registry.get_active_biomes().is_empty():
		biomes = biome_registry.get_active_biomes()
	else:
		biomes = BiomeCatalog.create_default_biomes()
	_cell_cache.clear()
	_setup_noises()
	for b in biomes:
		if b != null:
			b.prepare_modules_for_seed(world_seed)
	_ensure_bunker_stamp()


func _setup_noises() -> void:
	_warp_x = FastNoiseLite.new()
	_warp_x.seed = world_seed + 101
	_warp_x.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_warp_x.frequency = 0.0024
	_warp_x.fractal_octaves = 2

	_warp_z = FastNoiseLite.new()
	_warp_z.seed = world_seed + 211
	_warp_z.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_warp_z.frequency = 0.0024
	_warp_z.fractal_octaves = 2

	_base_fbm = FastNoiseLite.new()
	_base_fbm.seed = world_seed + 307
	_base_fbm.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_base_fbm.frequency = 0.0075
	_base_fbm.fractal_type = FastNoiseLite.FRACTAL_FBM
	_base_fbm.fractal_octaves = 3
	_base_fbm.fractal_gain = 0.48

	_canyon_noise = FastNoiseLite.new()
	_canyon_noise.seed = world_seed + 419
	_canyon_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_canyon_noise.frequency = 0.0046
	_canyon_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_canyon_noise.fractal_octaves = 3

	_spire_noise = FastNoiseLite.new()
	_spire_noise.seed = world_seed + 523
	_spire_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_spire_noise.frequency = 0.0068
	_spire_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_spire_noise.fractal_octaves = 3

	_terrace_noise = FastNoiseLite.new()
	_terrace_noise.seed = world_seed + 631
	_terrace_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_terrace_noise.frequency = 0.0065
	_terrace_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_terrace_noise.fractal_octaves = 2

	_ceiling_noise = FastNoiseLite.new()
	_ceiling_noise.seed = world_seed + 743
	_ceiling_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_ceiling_noise.frequency = 0.011
	_ceiling_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_ceiling_noise.fractal_octaves = 3

	_accent_noise = FastNoiseLite.new()
	_accent_noise.seed = world_seed + 857
	_accent_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_accent_noise.frequency = 0.018
	_accent_noise.fractal_octaves = 2


func _ensure_bunker_stamp() -> void:
	register_stamp(
		&"bunker_start",
		Vector3(0.0, -14.0, -40.0),
		64.0,
		122.0,
		-14.0,
		110.0,
		true
	)


func register_stamp(
	stamp_id: StringName,
	center: Vector3,
	inner_radius: float,
	outer_radius: float,
	target_floor_y: float,
	min_ceiling_y: float = 36.0,
	clear_ceiling: bool = false
) -> void:
	var r_in: float = maxf(4.0, inner_radius)
	var r_out: float = maxf(r_in + 8.0, outer_radius)
	_stamps[stamp_id] = {
		"id": stamp_id,
		"center": center,
		"inner_radius": r_in,
		"outer_radius": r_out,
		"floor_y": target_floor_y,
		"min_ceiling_y": min_ceiling_y,
		"clear_ceiling": clear_ceiling,
	}


func remove_stamp(stamp_id: StringName) -> void:
	if stamp_id == &"bunker_start":
		return
	_stamps.erase(stamp_id)


func clear_dynamic_stamps() -> void:
	var keys: Array = _stamps.keys()
	for raw_k in keys:
		var k: StringName = raw_k as StringName
		if k != &"bunker_start":
			_stamps.erase(k)
	_ensure_bunker_stamp()


func get_all_stamps() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw_v in _stamps.values():
		if raw_v is Dictionary:
			out.append(raw_v as Dictionary)
	return out


func is_inside_any_stamp_inner(world_x: float, world_z: float, extra_margin: float = 0.0) -> bool:
	for raw_v in _stamps.values():
		if not (raw_v is Dictionary):
			continue
		var st: Dictionary = raw_v as Dictionary
		var c: Vector3 = st["center"] as Vector3
		var r: float = float(st["inner_radius"]) + extra_margin
		var dx: float = world_x - c.x
		var dz: float = world_z - c.z
		if dx * dx + dz * dz <= r * r:
			return true
	return false


func sample_point(world_x: float, world_z: float) -> Dictionary:
	var raw_horiz: float = sqrt(world_x * world_x + world_z * world_z)
	var warp_fade: float = clampf((raw_horiz - 80.0) / 140.0, 0.0, 1.0)
	var wx: float = world_x + _warp_x.get_noise_2d(world_x, world_z) * DOMAIN_WARP_AMP * warp_fade
	var wz: float = world_z + _warp_z.get_noise_2d(world_x, world_z) * DOMAIN_WARP_AMP * warp_fade

	var vx0: int = floori(wx / VORONOI_CELL_SIZE)
	var vz0: int = floori(wz / VORONOI_CELL_SIZE)

	# Encontra os 3 centros Voronoi mais proximos na vizinhanca 3x3
	var best_d0: float = 1e18
	var best_d1: float = 1e18
	var best_d2: float = 1e18
	var best_c0: Dictionary = {}
	var best_c1: Dictionary = {}
	var best_c2: Dictionary = {}

	for ox: int in range(-1, 2):
		for oz: int in range(-1, 2):
			var vcell := Vector2i(vx0 + ox, vz0 + oz)
			var info: Dictionary = _get_voronoi_cell_info(vcell)
			var cx: float = float(info["cx"])
			var cz: float = float(info["cz"])
			var dx: float = wx - cx
			var dz: float = wz - cz
			var dist: float = sqrt(dx * dx + dz * dz)
			if dist < best_d0:
				best_d2 = best_d1
				best_c2 = best_c1
				best_d1 = best_d0
				best_c1 = best_c0
				best_d0 = dist
				best_c0 = info
			elif dist < best_d1:
				best_d2 = best_d1
				best_c2 = best_c1
				best_d1 = dist
				best_c1 = info
			elif dist < best_d2:
				best_d2 = dist
				best_c2 = info

	var inv_span: float = VORONOI_SHARPNESS / VORONOI_CELL_SIZE
	var w0: float = 1.0
	var w1: float = exp(-maxf(0.0, best_d1 - best_d0) * inv_span) if not best_c1.is_empty() else 0.0
	var w2: float = exp(-maxf(0.0, best_d2 - best_d0) * inv_span) if not best_c2.is_empty() else 0.0
	var w_sum: float = maxf(0.0001, w0 + w1 + w2)
	w0 /= w_sum
	w1 /= w_sum
	w2 /= w_sum

	var n_fbm: float = _base_fbm.get_noise_2d(world_x, world_z)
	var n_canyon: float = _canyon_noise.get_noise_2d(world_x, world_z)
	var n_spire: float = _spire_noise.get_noise_2d(world_x, world_z)
	var n_terrace: float = _terrace_noise.get_noise_2d(world_x, world_z)
	var n_ceil: float = _ceiling_noise.get_noise_2d(world_x, world_z)
	var n_accent: float = _accent_noise.get_noise_2d(world_x, world_z)

	var floor_y: float = 0.0
	var ceil_mask: float = 0.0
	var ceil_y_accum: float = 0.0
	var rock_col := Color(0.0, 0.0, 0.0, 1.0)
	var rock_dark := Color(0.0, 0.0, 0.0, 1.0)
	var bio_col := Color(0.0, 0.0, 0.0, 1.0)
	var accent_col := Color(0.0, 0.0, 0.0, 1.0)
	var emit_strength: float = 0.0

	var cells_arr: Array[Dictionary] = [best_c0, best_c1, best_c2]
	var weights_arr: PackedFloat32Array = PackedFloat32Array([w0, w1, w2])

	for i: int in range(3):
		var w: float = weights_arr[i]
		if w <= 0.0005 or cells_arr[i].is_empty():
			continue
		var ci: Dictionary = cells_arr[i]
		var bdef: BiomeDef = ci["biome"] as BiomeDef
		var arch: int = int(ci["archetype"])
		var tier_i: int = int(ci["tier"])
		var eval: Vector3 = _evaluate_archetype(
			arch,
			bdef,
			tier_i,
			world_x,
			world_z,
			float(ci["cx"]),
			float(ci["cz"]),
			n_fbm,
			n_canyon,
			n_spire,
			n_terrace,
			n_ceil
		)
		floor_y += eval.x * w
		if eval.z > 0.001:
			ceil_mask += eval.z * w
			ceil_y_accum += eval.y * eval.z * w

		rock_col += bdef.rock_primary_color * w
		rock_dark += bdef.rock_secondary_color * w
		bio_col += bdef.bio_moss_color * w
		accent_col += bdef.accent_glow_color * w
		emit_strength += bdef.bio_emission_strength * w

	rock_col.a = 1.0
	rock_dark.a = 1.0
	bio_col.a = 1.0
	accent_col.a = 1.0

	var ceiling_y: float = floor_y + 42.0
	if ceil_mask > 0.005:
		ceiling_y = maxf(floor_y + MIN_CAVERN_HEADROOM, ceil_y_accum / ceil_mask)
		# Eleva suavemente a boca da caverna apenas na transicao da borda (0.42..0.75)
		var mouth_t: float = 1.0 - smoothstep(0.42, 0.78, ceil_mask)
		ceiling_y += mouth_t * 10.0

	# Aplica Terrain Stamping suave (Bunker 0,0,0 + Ilhas/Estacoes de Missao)
	for raw_v in _stamps.values():
		if not (raw_v is Dictionary):
			continue
		var st: Dictionary = raw_v as Dictionary
		var sc: Vector3 = st["center"] as Vector3
		var r_in: float = float(st["inner_radius"])
		var r_out: float = float(st["outer_radius"])
		var dx: float = world_x - sc.x
		var dz: float = world_z - sc.z
		var d_sq: float = dx * dx + dz * dz
		if d_sq >= r_out * r_out:
			continue
		var dist: float = sqrt(d_sq)
		var u: float = clampf((r_out - dist) / maxf(0.001, r_out - r_in), 0.0, 1.0)
		var smooth_u: float = u * u * (3.0 - 2.0 * u)
		floor_y = lerpf(floor_y, float(st["floor_y"]), smooth_u)
		var min_c: float = float(st["min_ceiling_y"])
		ceiling_y = maxf(ceiling_y, lerpf(ceiling_y, min_c, smooth_u))
		if bool(st["clear_ceiling"]):
			ceil_mask *= (1.0 - smooth_u)

	var primary_biome: BiomeDef = best_c0["biome"] as BiomeDef
	var secondary_biome: BiomeDef = (best_c1["biome"] as BiomeDef) if not best_c1.is_empty() else primary_biome
	var primary_arch: int = int(best_c0["archetype"])
	var primary_tier: int = int(best_c0["tier"])
	var biome_blend: float = clampf(w1 / maxf(0.001, w0 + w1), 0.0, 0.5)

	var seamount_center := Vector2(float(best_c0["cx"]), float(best_c0["cz"]))
	var seamount_dist: float = Vector2(world_x, world_z).distance_to(seamount_center)

	return {
		"floor_y": floor_y,
		"ceiling_y": ceiling_y,
		"ceiling_mask": clampf(ceil_mask, 0.0, 1.0),
		"primary_biome": primary_biome,
		"secondary_biome": secondary_biome,
		"biome_blend": biome_blend,
		"archetype": primary_arch,
		"difficulty_tier": primary_tier,
		"rock_color": rock_col,
		"rock_dark_color": rock_dark,
		"bio_color": bio_col,
		"accent_color": accent_col,
		"emissive_strength": emit_strength,
		"accent_noise": n_accent,
		"voronoi_cell": best_c0["cell"] as Vector2i,
		"seamount_center": seamount_center,
		"seamount_dist": seamount_dist,
	}


func sample_floor_y(world_x: float, world_z: float) -> float:
	var s: Dictionary = sample_point(world_x, world_z)
	return float(s["floor_y"])


func _evaluate_archetype(
	arch: int,
	biome: BiomeDef,
	tier: int,
	world_x: float,
	world_z: float,
	cell_cx: float,
	cell_cz: float,
	n_fbm: float,
	n_canyon: float,
	n_spire: float,
	n_terrace: float,
	n_ceil: float
) -> Vector3:
	# Retorna Vector3(floor_y, ceiling_y, ceiling_mask)
	var base_depth: float = biome.target_seabed_depth - float(maxi(0, tier - 1)) * 14.0

	# Pipeline Modular (.tres): se o bioma define terrain_modifiers, executa o stack polimorfico!
	if biome != null and not biome.terrain_modifiers.is_empty():
		_eval_ctx.reset_for_eval(
			world_x,
			world_z,
			cell_cx,
			cell_cz,
			tier,
			base_depth,
			n_fbm,
			n_canyon,
			n_spire,
			n_terrace,
			n_ceil,
			0.0
		)
		for mod in biome.terrain_modifiers:
			if mod != null and mod.enabled:
				mod.apply(_eval_ctx)
		return Vector3(_eval_ctx.floor_y, _eval_ctx.ceiling_y, clampf(_eval_ctx.ceiling_mask, 0.0, 1.0))

	match arch:
		BiomeDef.TerrainArchetype.FLAT:
			# Planicie aberta ampla com crateras / bacias suaves
			var basin: float = n_fbm * 6.5
			var fy: float = base_depth + basin
			return Vector3(fy, fy + 64.0, 0.0)

		BiomeDef.TerrainArchetype.CANYON:
			# Canion REAL gigante: onde abs(n_canyon) e proximo de zero, rasga um vale fundo navegavel (-32m);
			# nas laterais sobem paredoes escalonados de +62m (~94m de desnivel dramatico!)
			var dist_chasm: float = absf(n_canyon)
			var wall_t: float = smoothstep(0.11, 0.34, dist_chasm)
			var terrace_lip: float = floorf(wall_t * 3.0) * 0.14 + wall_t * 0.86
			var fy: float = base_depth - 32.0 + terrace_lip * 92.0 + n_fbm * 8.0
			return Vector3(fy, fy + 64.0, 0.0)

		BiomeDef.TerrainArchetype.CAVERN:
			# Gruta colossal com fundo acidentado e teto estalactitico alto
			var fy: float = base_depth - 14.0 + n_fbm * 11.0
			var cy: float = maxf(fy + MIN_CAVERN_HEADROOM, base_depth + 40.0 + n_ceil * 16.0)
			return Vector3(fy, cy, 1.0)

		BiomeDef.TerrainArchetype.CORAL_REEF:
			# Terracos bem pronunciados em 5 degraus altos (~48m de amplitude total)
			var raw_step: float = clampf((n_terrace + 1.0) * 2.5, 0.0, 5.0)
			var stepped: float = floorf(raw_step) + smoothstep(0.32, 0.72, raw_step - floorf(raw_step))
			var fy: float = base_depth - 16.0 + stepped * 9.5 + n_fbm * 3.5
			return Vector3(fy, fy + 60.0, 0.0)

		BiomeDef.TerrainArchetype.ROCK_SPIRES:
			# MONTANHAS BEM ALTAS & PICOS AFIADOS (submersas em grande coluna d'agua)
			var ridge: float = 1.0 - absf(n_spire)
			var peak_sharp: float = pow(clampf(ridge, 0.0, 1.0), 2.1)
			var macro_mtn: float = clampf(n_fbm * 0.5 + 0.5, 0.0, 1.0)
			var fy: float = minf(SEA_LEVEL_Y - 16.0, base_depth - 12.0 + peak_sharp * 105.0 + macro_mtn * 28.0)
			return Vector3(fy, fy + 80.0, 0.0)

		BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND:
			# SEAMOUNT_ISLAND (Ilha / Mesa Submersa com plato plano subaquatico)
			var dx: float = world_x - cell_cx
			var dz: float = world_z - cell_cz
			var d: float = sqrt(dx * dx + dz * dz)
			var dome: float = 0.0
			if d < SEAMOUNT_OUTER_RADIUS:
				var u: float = clampf((SEAMOUNT_OUTER_RADIUS - d) / maxf(1.0, SEAMOUNT_OUTER_RADIUS - SEAMOUNT_PLATEAU_RADIUS), 0.0, 1.0)
				dome = u * u * (3.0 - 2.0 * u)
			var fy: float = minf(SEA_LEVEL_Y - 22.0, base_depth - 12.0 + dome * 68.0 + n_fbm * lerpf(9.0, 1.8, dome))
			return Vector3(fy, fy + 75.0, 0.0)

		BiomeDef.TerrainArchetype.SURFACE_ARCHIPELAGO:
			# ILHAS REAIS ROMPENDO A SUPERFICIE DO MAR (Y = +34m ate +78m acima d'agua!)
			# Gera 1 ilha principal no centro Voronoi + ilhotas satelites via noise de arquipelago
			var dx_i: float = world_x - cell_cx
			var dz_i: float = world_z - cell_cz
			var d_i: float = sqrt(dx_i * dx_i + dz_i * dz_i)
			var main_island: float = 0.0
			if d_i < 240.0:
				var ui: float = clampf((240.0 - d_i) / 170.0, 0.0, 1.0)
				main_island = ui * ui * (3.0 - 2.0 * ui)
			var sat_n: float = clampf((n_spire * 0.6 + n_fbm * 0.4) * 0.5 + 0.5, 0.0, 1.0)
			var sat_island: float = smoothstep(0.56, 0.84, sat_n)
			var island_mask: float = maxf(main_island, sat_island * 0.82)
			var fy: float = lerpf(base_depth - 14.0 + n_fbm * 8.0, SEA_LEVEL_Y + 42.0 + n_terrace * 12.0, island_mask)
			return Vector3(fy, fy + 70.0, 0.0)

		_:
			# VOID_MONOLITHS (Fossa Ultra-Profunda do Vazio com grande espaco aberto para obeliscos colossais)
			var shelf: float = smoothstep(0.55, 0.85, absf(n_canyon)) * 22.0
			var fy: float = base_depth - 18.0 + shelf + n_fbm * 6.0
			return Vector3(fy, fy + 85.0, 0.0)


func _get_voronoi_cell_info(cell: Vector2i) -> Dictionary:
	if _cell_cache.has(cell):
		return _cell_cache[cell] as Dictionary

	var h: int = _hash_cell(cell.x, cell.y)
	var rng := RandomNumberGenerator.new()
	rng.seed = h

	var jx: float = rng.randf_range(0.16, 0.84)
	var jz: float = rng.randf_range(0.16, 0.84)
	var cx: float = (float(cell.x) + jx) * VORONOI_CELL_SIZE
	var cz: float = (float(cell.y) + jz) * VORONOI_CELL_SIZE
	var dist_origin: float = sqrt(cx * cx + cz * cz)

	# Progressao por distancia a partir do Bunker (0,0,0)
	var tier: int = 1 + int(floor(dist_origin / 1200.0))
	var biome: BiomeDef = _pick_progressive_biome(dist_origin, rng)
	var arch: int = BiomeDef.TerrainArchetype.FLAT
	if dist_origin < 220.0:
		# Zona inicial proxima ao Bunker favorece areas abertas/corais amigaveis
		arch = BiomeDef.TerrainArchetype.FLAT if rng.randf() < 0.55 else BiomeDef.TerrainArchetype.CORAL_REEF
	elif biome != null and not biome.terrain_archetypes.is_empty():
		var idx: int = rng.randi_range(0, biome.terrain_archetypes.size() - 1)
		arch = biome.terrain_archetypes[idx]

	var info: Dictionary = {
		"cell": cell,
		"cx": cx,
		"cz": cz,
		"dist": dist_origin,
		"tier": tier,
		"biome": biome,
		"archetype": arch,
	}
	# Limite simples de cache para nunca crescer infinitamente
	if _cell_cache.size() > 1024:
		_cell_cache.clear()
	_cell_cache[cell] = info
	return info


func _pick_progressive_biome(dist_origin: float, rng: RandomNumberGenerator) -> BiomeDef:
	if biome_registry != null:
		var picked: BiomeDef = biome_registry.pick_biome_for_distance(dist_origin, rng)
		if picked != null:
			return picked
	if biomes.is_empty():
		return null
	var count: int = biomes.size()
	if dist_origin < 320.0 or count == 1:
		return biomes[0]
	# Faixa proxima (320m..950m): Algas(0), Arquipelago Ilhas(1), Canion Cascos(2), Plataforma Glacial(3)
	if dist_origin < 950.0:
		var near_pool: Array[int] = [0, 1, 2, 3]
		var pick_n: int = near_pool[rng.randi_range(0, near_pool.size() - 1)]
		return biomes[mini(pick_n, count - 1)]
	# Faixa media (950m..1800m): Ilhas(1), Cascos(2), Glacial(3), Cavernas(4), Biotoxico(5), Fungos(6)
	if dist_origin < 1800.0:
		var mid_pool: Array[int] = [1, 2, 3, 4, 5, 6]
		var pick_m: int = mid_pool[rng.randi_range(0, mid_pool.size() - 1)]
		return biomes[mini(pick_m, count - 1)]
	# Faixa profunda (1800m+): todos os 11 biomas com foco nos extremos/irreais (4..10)
	if rng.randf() < 0.78:
		var deep_idx: int = rng.randi_range(mini(4, count - 1), count - 1)
		return biomes[deep_idx]
	return biomes[rng.randi_range(0, count - 1)]


func _hash_cell(x: int, z: int) -> int:
	var h: int = world_seed
	h = posmod(h * 1103515245 + x * 73856093 + 12345, 2147483647)
	h = posmod(h * 1103515245 + z * 83492791 + 98765, 2147483647)
	return maxi(1, h)


static func archetype_display_name(arch: int) -> String:
	match arch:
		BiomeDef.TerrainArchetype.FLAT:
			return "Planície Abissal"
		BiomeDef.TerrainArchetype.CANYON:
			return "Cânion Submerso"
		BiomeDef.TerrainArchetype.CAVERN:
			return "Caverna Submersa"
		BiomeDef.TerrainArchetype.CORAL_REEF:
			return "Recife de Corais"
		BiomeDef.TerrainArchetype.ROCK_SPIRES:
			return "Rochedos de Basalto"
		BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND:
			return "Monte Marinho"
		BiomeDef.TerrainArchetype.SURFACE_ARCHIPELAGO:
			return "Arquipélago de Ilhas"
		BiomeDef.TerrainArchetype.VOID_MONOLITHS:
			return "Monólitos do Vazio"
		_:
			return "Abismo"
