class_name AbyssalBiomeCatalog
extends RefCounted
## Catalogo deterministico dos 4 biomas abissais-industriais e funcoes puras de amostragem 3D.
## Permite transicao continua com distancia e profundidade em ciclos infinitos de dificuldade.

const BiomeDef := preload("res://addons/endless_sector_3d/abyssal_biome_definition.gd")

const BIOME_SPAN_METERS: float = 320.0
const BLEND_MARGIN_METERS: float = 40.0
const SAFE_BUNKER_RADIUS: float = 115.0

const ID_RUST_KELP: StringName = &"rust_kelp_shallows"
const ID_HULL_GRAVEYARD: StringName = &"sunken_hull_graveyard"
const ID_BIOLUM_CAVERNS: StringName = &"biolum_crystal_caverns"
const ID_THERMAL_ABYSS: StringName = &"thermal_volcanic_abyss"


static func create_default_biomes() -> Array[BiomeDef]:
	var list: Array[BiomeDef] = []

	# 1. Fenda de Algas Enferrujadas (Rust-Kelp Shallows)
	var b0: BiomeDef = BiomeDef.new()
	b0.biome_id = ID_RUST_KELP
	b0.biome_index = 0
	b0.display_name = "Fenda de Algas Enferrujadas"
	b0.subtitle = "Rust-Kelp Shallows"
	b0.danger_tier_base = 1
	b0.background_color = Color(0.012, 0.032, 0.028, 1.0)
	b0.ambient_light_color = Color(0.055, 0.125, 0.095, 1.0)
	b0.ambient_light_energy = 0.14
	b0.fog_light_color = Color(0.034, 0.088, 0.068, 1.0)
	b0.fog_density = 0.034
	b0.volumetric_fog_density = 0.026
	b0.volumetric_fog_albedo = Color(0.20, 0.36, 0.26, 1.0)
	b0.volumetric_fog_emission = Color(0.008, 0.022, 0.016, 1.0)
	b0.directional_light_color = Color(0.26, 0.44, 0.34, 1.0)
	b0.directional_light_energy = 0.11
	b0.rock_primary_color = Color(0.095, 0.125, 0.105, 1.0)
	b0.rock_secondary_color = Color(0.045, 0.065, 0.055, 1.0)
	b0.bio_moss_color = Color(0.11, 0.24, 0.12, 1.0)
	b0.metal_rust_color = Color(0.36, 0.19, 0.10, 1.0)
	b0.accent_glow_color = Color(0.84, 0.62, 0.18, 1.0)
	b0.accent_emission_energy = 1.05
	b0.bio_emission_strength = 0.04
	b0.target_seabed_depth = -18.0
	b0.preferred_chunk_indices = PackedInt32Array([0])
	b0.enemy_scene_paths = PackedStringArray([
		"res://game/submarine_coop/creatures/creature_boxer_crab.tscn",
		"res://game/submarine_coop/creatures/creature_puffer_chomp.tscn",
	])
	b0.hazard_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/hazard_naval_mine.tscn",
		"res://game/submarine_coop/hazards/hazard_debris_cable.tscn",
	])
	b0.loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/items/item_scrap_pearl.tscn",
		"res://game/submarine_coop/items/item_coal.tscn",
		"res://game/submarine_coop/items/item_hull_kit.tscn",
	])
	b0.tool_loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/stations/node_harvestable_crystal.tscn",
	])
	b0.nest_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/creature_nest.tscn",
	])
	b0.enemy_density_mult = 0.9
	b0.hazard_density_mult = 0.85
	b0.loot_density_mult = 1.0
	b0.has_boss_roaming = false
	list.append(b0)

	# 2. Cemiterio de Cascos (Sunken Hull Graveyard)
	var b1: BiomeDef = BiomeDef.new()
	b1.biome_id = ID_HULL_GRAVEYARD
	b1.biome_index = 1
	b1.display_name = "Cemitério de Cascos"
	b1.subtitle = "Sunken Hull Graveyard"
	b1.danger_tier_base = 2
	b1.background_color = Color(0.018, 0.017, 0.022, 1.0)
	b1.ambient_light_color = Color(0.115, 0.082, 0.052, 1.0)
	b1.ambient_light_energy = 0.12
	b1.fog_light_color = Color(0.078, 0.056, 0.036, 1.0)
	b1.fog_density = 0.042
	b1.volumetric_fog_density = 0.034
	b1.volumetric_fog_albedo = Color(0.32, 0.24, 0.16, 1.0)
	b1.volumetric_fog_emission = Color(0.018, 0.011, 0.005, 1.0)
	b1.directional_light_color = Color(0.40, 0.28, 0.17, 1.0)
	b1.directional_light_energy = 0.08
	b1.rock_primary_color = Color(0.085, 0.09, 0.105, 1.0)
	b1.rock_secondary_color = Color(0.045, 0.048, 0.058, 1.0)
	b1.bio_moss_color = Color(0.18, 0.12, 0.07, 1.0)
	b1.metal_rust_color = Color(0.34, 0.16, 0.09, 1.0)
	b1.accent_glow_color = Color(0.96, 0.54, 0.16, 1.0)
	b1.accent_emission_energy = 1.25
	b1.bio_emission_strength = 0.02
	b1.target_seabed_depth = -38.0
	b1.preferred_chunk_indices = PackedInt32Array([1])
	b1.enemy_scene_paths = PackedStringArray([
		"res://game/submarine_coop/creatures/creature_puffer_chomp.tscn",
		"res://game/submarine_coop/creatures/creature_boxer_crab.tscn",
	])
	b1.hazard_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/hazard_debris_cable.tscn",
		"res://game/submarine_coop/hazards/hazard_naval_mine.tscn",
	])
	b1.loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/items/item_scrap_pearl.tscn",
		"res://game/submarine_coop/items/item_hull_kit.tscn",
		"res://game/submarine_coop/items/item_coal.tscn",
	])
	b1.tool_loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/stations/node_harvestable_crystal.tscn",
	])
	b1.nest_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/creature_nest.tscn",
	])
	b1.enemy_density_mult = 1.15
	b1.hazard_density_mult = 1.1
	b1.loot_density_mult = 1.2
	b1.has_boss_roaming = false
	list.append(b1)

	# 3. Cavernas Bioluminescentes (Bioluminescent Crystal Caverns)
	var b2: BiomeDef = BiomeDef.new()
	b2.biome_id = ID_BIOLUM_CAVERNS
	b2.biome_index = 2
	b2.display_name = "Cavernas Bioluminescentes"
	b2.subtitle = "Bioluminescent Crystal Caverns"
	b2.danger_tier_base = 3
	b2.background_color = Color(0.008, 0.012, 0.036, 1.0)
	b2.ambient_light_color = Color(0.042, 0.092, 0.165, 1.0)
	b2.ambient_light_energy = 0.13
	b2.fog_light_color = Color(0.022, 0.068, 0.128, 1.0)
	b2.fog_density = 0.038
	b2.volumetric_fog_density = 0.030
	b2.volumetric_fog_albedo = Color(0.16, 0.34, 0.50, 1.0)
	b2.volumetric_fog_emission = Color(0.006, 0.024, 0.046, 1.0)
	b2.directional_light_color = Color(0.18, 0.40, 0.62, 1.0)
	b2.directional_light_energy = 0.09
	b2.rock_primary_color = Color(0.065, 0.085, 0.14, 1.0)
	b2.rock_secondary_color = Color(0.032, 0.042, 0.085, 1.0)
	b2.bio_moss_color = Color(0.10, 0.58, 0.72, 1.0)
	b2.metal_rust_color = Color(0.16, 0.22, 0.30, 1.0)
	b2.accent_glow_color = Color(0.22, 0.90, 1.0, 1.0)
	b2.accent_emission_energy = 1.65
	b2.bio_emission_strength = 0.42
	b2.target_seabed_depth = -66.0
	b2.preferred_chunk_indices = PackedInt32Array([2])
	b2.enemy_scene_paths = PackedStringArray([
		"res://game/submarine_coop/creatures/creature_slime_squid.tscn",
		"res://game/submarine_coop/creatures/creature_puffer_chomp.tscn",
	])
	b2.hazard_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/hazard_naval_mine.tscn",
		"res://game/submarine_coop/hazards/hazard_debris_cable.tscn",
	])
	b2.loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/items/item_abyssal_crystal.tscn",
		"res://game/submarine_coop/items/item_scrap_pearl.tscn",
		"res://game/submarine_coop/items/item_coal.tscn",
	])
	b2.tool_loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/stations/node_harvestable_crystal.tscn",
	])
	b2.nest_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/creature_nest.tscn",
	])
	b2.enemy_density_mult = 1.25
	b2.hazard_density_mult = 1.15
	b2.loot_density_mult = 1.35
	b2.has_boss_roaming = false
	list.append(b2)

	# 4. Fossa Termovulcanica (Thermal Volcanic Abyss)
	var b3: BiomeDef = BiomeDef.new()
	b3.biome_id = ID_THERMAL_ABYSS
	b3.biome_index = 3
	b3.display_name = "Fossa Termovulcânica"
	b3.subtitle = "Thermal Volcanic Abyss"
	b3.danger_tier_base = 4
	b3.background_color = Color(0.026, 0.006, 0.008, 1.0)
	b3.ambient_light_color = Color(0.13, 0.036, 0.028, 1.0)
	b3.ambient_light_energy = 0.11
	b3.fog_light_color = Color(0.105, 0.022, 0.018, 1.0)
	b3.fog_density = 0.048
	b3.volumetric_fog_density = 0.040
	b3.volumetric_fog_albedo = Color(0.38, 0.13, 0.11, 1.0)
	b3.volumetric_fog_emission = Color(0.038, 0.008, 0.004, 1.0)
	b3.directional_light_color = Color(0.46, 0.16, 0.12, 1.0)
	b3.directional_light_energy = 0.06
	b3.rock_primary_color = Color(0.065, 0.048, 0.050, 1.0)
	b3.rock_secondary_color = Color(0.030, 0.022, 0.024, 1.0)
	b3.bio_moss_color = Color(0.75, 0.22, 0.08, 1.0)
	b3.metal_rust_color = Color(0.22, 0.11, 0.09, 1.0)
	b3.accent_glow_color = Color(1.0, 0.34, 0.10, 1.0)
	b3.accent_emission_energy = 1.85
	b3.bio_emission_strength = 0.55
	b3.target_seabed_depth = -98.0
	b3.preferred_chunk_indices = PackedInt32Array([2, 1])
	b3.enemy_scene_paths = PackedStringArray([
		"res://game/submarine_coop/creatures/creature_slime_squid.tscn",
		"res://game/submarine_coop/creatures/creature_puffer_chomp.tscn",
		"res://game/submarine_coop/creatures/creature_boxer_crab.tscn",
	])
	b3.hazard_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/hazard_naval_mine.tscn",
		"res://game/submarine_coop/hazards/hazard_debris_cable.tscn",
	])
	b3.loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/items/item_abyssal_crystal.tscn",
		"res://game/submarine_coop/items/item_scrap_pearl.tscn",
		"res://game/submarine_coop/items/item_hull_kit.tscn",
		"res://game/submarine_coop/items/item_coal.tscn",
	])
	b3.tool_loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/stations/node_harvestable_crystal.tscn",
	])
	b3.nest_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/creature_nest.tscn",
	])
	b3.enemy_density_mult = 1.45
	b3.hazard_density_mult = 1.4
	b3.loot_density_mult = 1.55
	b3.has_boss_roaming = true
	list.append(b3)

	return list


static func get_biome_by_id(biomes: Array[BiomeDef], target_id: StringName) -> BiomeDef:
	for b in biomes:
		if b != null and b.biome_id == target_id:
			return b
	return biomes[0] if not biomes.is_empty() else null


static func compute_progression_distance(world_pos: Vector3, world_seed: int) -> float:
	var horiz_dist: float = Vector2(world_pos.x, world_pos.z).length()
	var depth_down: float = maxf(0.0, -world_pos.y)
	var climb_up: float = maxf(0.0, world_pos.y - 25.0)
	var base_prog: float = horiz_dist + depth_down * 1.5 + climb_up * 1.0
	if horiz_dist <= SAFE_BUNKER_RADIUS and depth_down < 24.0:
		return maxf(0.0, base_prog)

	# Deslocamento angular deterministico por seed para contornos organicos fora da zona segura
	var seed_phase: float = float(posmod(absi(world_seed), 997)) * 0.0173
	var angle: float = atan2(world_pos.z, world_pos.x)
	var warp: float = (sin(angle * 3.0 + seed_phase) * 0.6 + cos(angle * 5.0 - seed_phase * 1.7) * 0.4) * 52.0
	var ramp: float = clampf((horiz_dist - SAFE_BUNKER_RADIUS) / 140.0, 0.0, 1.0)
	return maxf(0.0, base_prog + warp * ramp)


static func sample_biome_at(
	world_pos: Vector3,
	world_seed: int,
	biomes: Array[BiomeDef]
) -> Dictionary:
	var count: int = biomes.size()
	if count <= 0:
		return {}

	var prog: float = compute_progression_distance(world_pos, world_seed)
	var cycle_len: float = BIOME_SPAN_METERS * float(count)
	var tier: int = 1 + int(floor(prog / maxf(1.0, cycle_len)))
	var raw_slot: float = prog / BIOME_SPAN_METERS
	var slot_idx: int = int(floor(raw_slot))
	var frac: float = raw_slot - float(slot_idx)
	var primary_idx: int = posmod(slot_idx, count)
	var primary_biome: BiomeDef = biomes[primary_idx]

	var secondary_biome: BiomeDef = primary_biome
	var blend_w: float = 0.0
	var edge_frac: float = clampf(BLEND_MARGIN_METERS / BIOME_SPAN_METERS, 0.02, 0.45)

	if frac > 1.0 - edge_frac:
		var next_idx: int = posmod(slot_idx + 1, count)
		secondary_biome = biomes[next_idx]
		var u: float = (frac - (1.0 - edge_frac)) / (edge_frac * 2.0)
		blend_w = clampf(u, 0.0, 0.5)
	elif frac < edge_frac and slot_idx > 0:
		var prev_idx: int = posmod(slot_idx - 1, count)
		secondary_biome = biomes[prev_idx]
		var u_prev: float = (edge_frac - frac) / (edge_frac * 2.0)
		blend_w = clampf(u_prev, 0.0, 0.5)

	var seabed_y: float = compute_seabed_elevation(world_pos.x, world_pos.z, world_seed, biomes)
	return {
		"primary": primary_biome,
		"secondary": secondary_biome,
		"blend": blend_w,
		"biome_index": primary_idx,
		"difficulty_tier": tier,
		"progression_distance": prog,
		"seabed_y": seabed_y,
	}


static func compute_seabed_elevation(
	world_x: float,
	world_z: float,
	world_seed: int,
	biomes: Array[BiomeDef]
) -> float:
	var horiz: float = Vector2(world_x, world_z).length()
	if horiz <= SAFE_BUNKER_RADIUS:
		return -14.0

	var prog: float = horiz
	var count: int = maxi(1, biomes.size())
	var raw_slot: float = prog / BIOME_SPAN_METERS
	var slot_a: int = int(floor(raw_slot))
	var frac: float = raw_slot - float(slot_a)
	var idx_a: int = posmod(slot_a, count)
	var idx_b: int = posmod(slot_a + 1, count)
	var depth_a: float = biomes[idx_a].target_seabed_depth if not biomes.is_empty() else -20.0
	var depth_b: float = biomes[idx_b].target_seabed_depth if not biomes.is_empty() else -20.0

	# Em ciclos mais profundos (Tier 2+), o fundo abissal afunda gradualmente
	var cycle_a: int = int(floor(float(slot_a) / float(count)))
	var cycle_b: int = int(floor(float(slot_a + 1) / float(count)))
	depth_a -= float(cycle_a) * 24.0
	depth_b -= float(cycle_b) * 24.0

	var smooth_t: float = frac * frac * (3.0 - 2.0 * frac)
	var base_depth: float = lerpf(depth_a, depth_b, smooth_t)
	var ramp: float = clampf((horiz - SAFE_BUNKER_RADIUS) / 140.0, 0.0, 1.0)
	var seed_off: float = float(posmod(absi(world_seed), 313)) * 0.031
	var relief: float = sin(world_x * 0.019 + seed_off) * cos(world_z * 0.017 - seed_off) * 7.5 * ramp
	return lerpf(-14.0, base_depth + relief, ramp)
