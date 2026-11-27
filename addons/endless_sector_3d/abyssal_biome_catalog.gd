class_name AbyssalBiomeCatalog
extends RefCounted
## Catalogo deterministico dos 6 biomas abissais-industriais e irreais (low-poly suspense arcade):
## 1. Floresta de Algas & Corais
## 2. Canion dos Cascos
## 3. Grutas de Cristal Bioluminescente
## 4. Pantano Biotoxico (acido radioativo)
## 5. Fenda de Lava & Magma (basalto + rios incandescentes)
## 6. Cordilheira dos Picos Abissais (montanhas colossais & ossario)

const BiomeDef := preload("res://addons/endless_sector_3d/abyssal_biome_definition.gd")

const BIOME_SPAN_METERS: float = 300.0
const BLEND_MARGIN_METERS: float = 36.0
const SAFE_BUNKER_RADIUS: float = 115.0

const ID_RUST_KELP: StringName = &"rust_kelp_shallows"
const ID_HULL_GRAVEYARD: StringName = &"sunken_hull_graveyard"
const ID_BIOLUM_CAVERNS: StringName = &"biolum_crystal_caverns"
const ID_BIOTOXIC_MIRE: StringName = &"biotoxic_mire"
const ID_THERMAL_ABYSS: StringName = &"thermal_volcanic_abyss"
const ID_BONE_PEAKS: StringName = &"abyssal_bone_peaks"


static func create_default_biomes() -> Array[BiomeDef]:
	var list: Array[BiomeDef] = []

	# 1. Floresta de Algas & Corais (Verde-oliva / Ocre / Turquesa)
	var b0: BiomeDef = BiomeDef.new()
	b0.biome_id = ID_RUST_KELP
	b0.biome_index = 0
	b0.display_name = "Floresta de Algas & Corais"
	b0.subtitle = "Rust-Kelp Reef"
	b0.danger_tier_base = 1
	b0.background_color = Color(0.012, 0.042, 0.036, 1.0)
	b0.ambient_light_color = Color(0.10, 0.22, 0.17, 1.0)
	b0.ambient_light_energy = 0.18
	b0.fog_light_color = Color(0.045, 0.13, 0.10, 1.0)
	b0.fog_density = 0.032
	b0.volumetric_fog_density = 0.024
	b0.volumetric_fog_albedo = Color(0.22, 0.44, 0.34, 1.0)
	b0.volumetric_fog_emission = Color(0.008, 0.026, 0.020, 1.0)
	b0.directional_light_color = Color(0.34, 0.58, 0.46, 1.0)
	b0.directional_light_energy = 0.13
	b0.rock_primary_color = Color(0.22, 0.34, 0.26, 1.0)
	b0.rock_secondary_color = Color(0.12, 0.19, 0.16, 1.0)
	b0.bio_moss_color = Color(0.22, 0.56, 0.30, 1.0)
	b0.metal_rust_color = Color(0.56, 0.30, 0.14, 1.0)
	b0.accent_glow_color = Color(1.0, 0.58, 0.18, 1.0)
	b0.accent_emission_energy = 1.25
	b0.bio_emission_strength = 0.08
	b0.target_seabed_depth = -18.0
	b0.preferred_chunk_indices = PackedInt32Array([0])
	b0.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.CORAL_REEF,
		BiomeDef.TerrainArchetype.FLAT,
		BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND,
	])
	b0.ambient_heat_multiplier = 1.0
	b0.current_strength = 0.85
	b0.sonar_interference = 0.0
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

	# 2. Canion dos Cascos (Ferrugem / Terracota / Ocre Industrial — paredoes enormes)
	var b1: BiomeDef = BiomeDef.new()
	b1.biome_id = ID_HULL_GRAVEYARD
	b1.biome_index = 1
	b1.display_name = "Cânion dos Cascos"
	b1.subtitle = "Rust Hull Canyon"
	b1.danger_tier_base = 2
	b1.background_color = Color(0.032, 0.018, 0.014, 1.0)
	b1.ambient_light_color = Color(0.22, 0.14, 0.09, 1.0)
	b1.ambient_light_energy = 0.16
	b1.fog_light_color = Color(0.14, 0.085, 0.048, 1.0)
	b1.fog_density = 0.038
	b1.volumetric_fog_density = 0.030
	b1.volumetric_fog_albedo = Color(0.45, 0.28, 0.16, 1.0)
	b1.volumetric_fog_emission = Color(0.025, 0.014, 0.006, 1.0)
	b1.directional_light_color = Color(0.58, 0.36, 0.20, 1.0)
	b1.directional_light_energy = 0.11
	b1.rock_primary_color = Color(0.42, 0.27, 0.18, 1.0)
	b1.rock_secondary_color = Color(0.22, 0.14, 0.11, 1.0)
	b1.bio_moss_color = Color(0.58, 0.34, 0.14, 1.0)
	b1.metal_rust_color = Color(0.52, 0.22, 0.11, 1.0)
	b1.accent_glow_color = Color(1.0, 0.68, 0.16, 1.0)
	b1.accent_emission_energy = 1.4
	b1.bio_emission_strength = 0.06
	b1.target_seabed_depth = -34.0
	b1.preferred_chunk_indices = PackedInt32Array([1])
	b1.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.CANYON,
		BiomeDef.TerrainArchetype.CANYON,
		BiomeDef.TerrainArchetype.ROCK_SPIRES,
	])
	b1.ambient_heat_multiplier = 1.05
	b1.current_strength = 0.35
	b1.sonar_interference = 0.08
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

	# 3. Grutas de Cristal Bioluminescente (Indigo / Roxo Escuro + Ciano Neon)
	var b2: BiomeDef = BiomeDef.new()
	b2.biome_id = ID_BIOLUM_CAVERNS
	b2.biome_index = 2
	b2.display_name = "Cavernas Bioluminescentes"
	b2.subtitle = "Bioluminescent Crystal Caverns"
	b2.danger_tier_base = 3
	b2.background_color = Color(0.010, 0.012, 0.048, 1.0)
	b2.ambient_light_color = Color(0.08, 0.14, 0.32, 1.0)
	b2.ambient_light_energy = 0.16
	b2.fog_light_color = Color(0.032, 0.09, 0.22, 1.0)
	b2.fog_density = 0.036
	b2.volumetric_fog_density = 0.028
	b2.volumetric_fog_albedo = Color(0.18, 0.38, 0.66, 1.0)
	b2.volumetric_fog_emission = Color(0.008, 0.034, 0.068, 1.0)
	b2.directional_light_color = Color(0.24, 0.56, 0.88, 1.0)
	b2.directional_light_energy = 0.11
	b2.rock_primary_color = Color(0.16, 0.18, 0.38, 1.0)
	b2.rock_secondary_color = Color(0.08, 0.09, 0.22, 1.0)
	b2.bio_moss_color = Color(0.12, 0.78, 0.92, 1.0)
	b2.metal_rust_color = Color(0.22, 0.28, 0.44, 1.0)
	b2.accent_glow_color = Color(0.15, 0.96, 1.0, 1.0)
	b2.accent_emission_energy = 1.95
	b2.bio_emission_strength = 0.65
	b2.target_seabed_depth = -56.0
	b2.preferred_chunk_indices = PackedInt32Array([2])
	b2.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.CAVERN,
		BiomeDef.TerrainArchetype.CAVERN,
		BiomeDef.TerrainArchetype.CORAL_REEF,
	])
	b2.ambient_heat_multiplier = 1.0
	b2.current_strength = 0.15
	b2.sonar_interference = 0.38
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

	# 4. Pantano Biotoxico (Irreal: Rocha Purpura-Petroleo + Pocas/Veios Verde-Acido Radioativo!)
	var b3: BiomeDef = BiomeDef.new()
	b3.biome_id = ID_BIOTOXIC_MIRE
	b3.biome_index = 3
	b3.display_name = "Pântano Biotóxico"
	b3.subtitle = "Radioactive Acid Mire"
	b3.danger_tier_base = 3
	b3.background_color = Color(0.014, 0.036, 0.012, 1.0)
	b3.ambient_light_color = Color(0.14, 0.28, 0.09, 1.0)
	b3.ambient_light_energy = 0.17
	b3.fog_light_color = Color(0.08, 0.20, 0.04, 1.0)
	b3.fog_density = 0.040
	b3.volumetric_fog_density = 0.034
	b3.volumetric_fog_albedo = Color(0.32, 0.62, 0.16, 1.0)
	b3.volumetric_fog_emission = Color(0.022, 0.062, 0.010, 1.0)
	b3.directional_light_color = Color(0.45, 0.85, 0.22, 1.0)
	b3.directional_light_energy = 0.11
	b3.rock_primary_color = Color(0.24, 0.17, 0.30, 1.0)
	b3.rock_secondary_color = Color(0.13, 0.09, 0.18, 1.0)
	b3.bio_moss_color = Color(0.44, 0.96, 0.16, 1.0)
	b3.metal_rust_color = Color(0.28, 0.34, 0.16, 1.0)
	b3.accent_glow_color = Color(0.52, 1.0, 0.14, 1.0)
	b3.accent_emission_energy = 2.15
	b3.bio_emission_strength = 0.88
	b3.target_seabed_depth = -46.0
	b3.preferred_chunk_indices = PackedInt32Array([0, 2])
	b3.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.FLAT,
		BiomeDef.TerrainArchetype.CORAL_REEF,
		BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND,
	])
	b3.ambient_heat_multiplier = 1.15
	b3.current_strength = 0.55
	b3.sonar_interference = 0.24
	b3.enemy_scene_paths = PackedStringArray([
		"res://game/submarine_coop/creatures/creature_slime_squid.tscn",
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
	])
	b3.tool_loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/stations/node_harvestable_crystal.tscn",
	])
	b3.nest_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/creature_nest.tscn",
	])
	b3.enemy_density_mult = 1.30
	b3.hazard_density_mult = 1.25
	b3.loot_density_mult = 1.40
	b3.has_boss_roaming = false
	list.append(b3)

	# 5. Fenda de Lava & Magma (Irreal: Basalto Negro + Rios/Fissuras Incandescentes de Lava!)
	var b4: BiomeDef = BiomeDef.new()
	b4.biome_id = ID_THERMAL_ABYSS
	b4.biome_index = 4
	b4.display_name = "Fenda de Lava & Magma"
	b4.subtitle = "Molten Volcanic Abyss"
	b4.danger_tier_base = 4
	b4.background_color = Color(0.042, 0.008, 0.006, 1.0)
	b4.ambient_light_color = Color(0.28, 0.07, 0.03, 1.0)
	b4.ambient_light_energy = 0.16
	b4.fog_light_color = Color(0.19, 0.042, 0.018, 1.0)
	b4.fog_density = 0.042
	b4.volumetric_fog_density = 0.034
	b4.volumetric_fog_albedo = Color(0.55, 0.16, 0.08, 1.0)
	b4.volumetric_fog_emission = Color(0.065, 0.015, 0.004, 1.0)
	b4.directional_light_color = Color(0.75, 0.24, 0.10, 1.0)
	b4.directional_light_energy = 0.10
	b4.rock_primary_color = Color(0.14, 0.09, 0.10, 1.0)
	b4.rock_secondary_color = Color(0.06, 0.04, 0.05, 1.0)
	b4.bio_moss_color = Color(0.98, 0.34, 0.06, 1.0)
	b4.metal_rust_color = Color(0.30, 0.12, 0.09, 1.0)
	b4.accent_glow_color = Color(1.0, 0.38, 0.05, 1.0)
	b4.accent_emission_energy = 2.45
	b4.bio_emission_strength = 0.95
	b4.target_seabed_depth = -76.0
	b4.preferred_chunk_indices = PackedInt32Array([2, 1])
	b4.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.CANYON,
		BiomeDef.TerrainArchetype.ROCK_SPIRES,
		BiomeDef.TerrainArchetype.CAVERN,
	])
	b4.ambient_heat_multiplier = 1.55
	b4.current_strength = 0.45
	b4.sonar_interference = 0.22
	b4.enemy_scene_paths = PackedStringArray([
		"res://game/submarine_coop/creatures/creature_slime_squid.tscn",
		"res://game/submarine_coop/creatures/creature_puffer_chomp.tscn",
		"res://game/submarine_coop/creatures/creature_boxer_crab.tscn",
	])
	b4.hazard_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/hazard_naval_mine.tscn",
		"res://game/submarine_coop/hazards/hazard_debris_cable.tscn",
	])
	b4.loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/items/item_abyssal_crystal.tscn",
		"res://game/submarine_coop/items/item_scrap_pearl.tscn",
		"res://game/submarine_coop/items/item_hull_kit.tscn",
		"res://game/submarine_coop/items/item_coal.tscn",
	])
	b4.tool_loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/stations/node_harvestable_crystal.tscn",
	])
	b4.nest_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/creature_nest.tscn",
	])
	b4.enemy_density_mult = 1.45
	b4.hazard_density_mult = 1.4
	b4.loot_density_mult = 1.55
	b4.has_boss_roaming = true
	list.append(b4)

	# 6. Cordilheira dos Picos Abissais / Ossario (Montanhas Colossais Palidas + Acentos Magenta Espectral!)
	var b5: BiomeDef = BiomeDef.new()
	b5.biome_id = ID_BONE_PEAKS
	b5.biome_index = 5
	b5.display_name = "Cordilheira dos Picos"
	b5.subtitle = "Abyssal Bone Peaks"
	b5.danger_tier_base = 4
	b5.background_color = Color(0.024, 0.018, 0.036, 1.0)
	b5.ambient_light_color = Color(0.24, 0.24, 0.30, 1.0)
	b5.ambient_light_energy = 0.17
	b5.fog_light_color = Color(0.14, 0.12, 0.20, 1.0)
	b5.fog_density = 0.034
	b5.volumetric_fog_density = 0.026
	b5.volumetric_fog_albedo = Color(0.46, 0.42, 0.54, 1.0)
	b5.volumetric_fog_emission = Color(0.024, 0.014, 0.036, 1.0)
	b5.directional_light_color = Color(0.68, 0.64, 0.76, 1.0)
	b5.directional_light_energy = 0.12
	b5.rock_primary_color = Color(0.56, 0.54, 0.50, 1.0)
	b5.rock_secondary_color = Color(0.30, 0.31, 0.35, 1.0)
	b5.bio_moss_color = Color(0.68, 0.26, 0.86, 1.0)
	b5.metal_rust_color = Color(0.42, 0.36, 0.32, 1.0)
	b5.accent_glow_color = Color(0.88, 0.26, 1.0, 1.0)
	b5.accent_emission_energy = 2.0
	b5.bio_emission_strength = 0.55
	b5.target_seabed_depth = -52.0
	b5.preferred_chunk_indices = PackedInt32Array([1, 2])
	b5.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.ROCK_SPIRES,
		BiomeDef.TerrainArchetype.ROCK_SPIRES,
		BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND,
	])
	b5.ambient_heat_multiplier = 1.0
	b5.current_strength = 0.70
	b5.sonar_interference = 0.18
	b5.enemy_scene_paths = PackedStringArray([
		"res://game/submarine_coop/creatures/creature_puffer_chomp.tscn",
		"res://game/submarine_coop/creatures/creature_slime_squid.tscn",
	])
	b5.hazard_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/hazard_naval_mine.tscn",
		"res://game/submarine_coop/hazards/hazard_debris_cable.tscn",
	])
	b5.loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/items/item_abyssal_crystal.tscn",
		"res://game/submarine_coop/items/item_scrap_pearl.tscn",
		"res://game/submarine_coop/items/item_coal.tscn",
	])
	b5.tool_loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/stations/node_harvestable_crystal.tscn",
	])
	b5.nest_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/creature_nest.tscn",
	])
	b5.enemy_density_mult = 1.35
	b5.hazard_density_mult = 1.25
	b5.loot_density_mult = 1.45
	b5.has_boss_roaming = true
	list.append(b5)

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
