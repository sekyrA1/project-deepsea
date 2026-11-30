@tool
class_name AbyssalBiomeCatalog
extends RefCounted
## Catalogo deterministico dos 11 biomas (reais + irreais, Low-Poly Suspense Semi-Horror Arcade):
##  1. Floresta de Algas & Corais
##  2. Arquipelago Nebuloso (ilhas reais rompendo a superficie do oceano)
##  3. Canion dos Cascos
##  4. Plataforma Glacial (icebergs invertidos descendo da superficie)
##  5. Cavernas Bioluminescentes
##  6. Pantano Biotoxico (acido radioativo)
##  7. Jardim de Fungos Abissais (cogumelos gigantes luminosos)
##  8. Fenda Eletromagnetica (torres, arcos eletricos, alta interferencia)
##  9. Fenda de Lava & Magma (basalto negro + rios incandescentes)
## 10. Cordilheira dos Picos (montanhas colossais & ossario)
## 11. Monolitos do Vazio (fossa profunda + obeliscos geometricos perfeitos)

const BiomeDef := preload("res://addons/endless_sector_3d/abyssal_biome_definition.gd")

const BIOME_SPAN_METERS: float = 420.0
const BLEND_MARGIN_METERS: float = 55.0
const SAFE_BUNKER_RADIUS: float = 115.0

const ID_RUST_KELP: StringName = &"rust_kelp_shallows"
const ID_FOG_ARCHIPELAGO: StringName = &"fog_archipelago"
const ID_HULL_GRAVEYARD: StringName = &"sunken_hull_graveyard"
const ID_GLACIAL_SHELF: StringName = &"glacial_ice_shelf"
const ID_BIOLUM_CAVERNS: StringName = &"biolum_crystal_caverns"
const ID_BIOTOXIC_MIRE: StringName = &"biotoxic_mire"
const ID_FUNGAL_GARDEN: StringName = &"fungal_spore_garden"
const ID_ELECTRO_RIFT: StringName = &"electromagnetic_rift"
const ID_THERMAL_ABYSS: StringName = &"thermal_volcanic_abyss"
const ID_BONE_PEAKS: StringName = &"abyssal_bone_peaks"
const ID_VOID_MONOLITHS: StringName = &"void_monoliths"


static func create_default_biomes() -> Array[BiomeDef]:
	var list: Array[BiomeDef] = []

	# 1. Floresta de Algas & Corais
	var b0 := BiomeDef.new()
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
	b0.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.CORAL_REEF,
		BiomeDef.TerrainArchetype.FLAT,
		BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND,
	])
	b0.ambient_heat_multiplier = 1.0
	b0.current_strength = 0.85
	b0.sonar_interference = 0.0
	_fill_standard_pools(b0, false)
	list.append(b0)

	# 2. Arquipelago Nebuloso (ILHAS REAIS ACIMA DA SUPERFICIE!)
	var b1 := BiomeDef.new()
	b1.biome_id = ID_FOG_ARCHIPELAGO
	b1.biome_index = 1
	b1.display_name = "Arquipélago Nebuloso"
	b1.subtitle = "Surface Fog Islands"
	b1.danger_tier_base = 1
	b1.background_color = Color(0.018, 0.036, 0.044, 1.0)
	b1.ambient_light_color = Color(0.18, 0.25, 0.28, 1.0)
	b1.ambient_light_energy = 0.22
	b1.fog_light_color = Color(0.085, 0.145, 0.165, 1.0)
	b1.fog_density = 0.026
	b1.volumetric_fog_density = 0.020
	b1.volumetric_fog_albedo = Color(0.32, 0.44, 0.48, 1.0)
	b1.volumetric_fog_emission = Color(0.012, 0.022, 0.028, 1.0)
	b1.directional_light_color = Color(0.52, 0.64, 0.70, 1.0)
	b1.directional_light_energy = 0.16
	b1.rock_primary_color = Color(0.34, 0.36, 0.33, 1.0)
	b1.rock_secondary_color = Color(0.18, 0.20, 0.21, 1.0)
	b1.bio_moss_color = Color(0.24, 0.44, 0.24, 1.0)
	b1.metal_rust_color = Color(0.58, 0.34, 0.18, 1.0)
	b1.accent_glow_color = Color(1.0, 0.76, 0.28, 1.0)
	b1.accent_emission_energy = 1.65
	b1.bio_emission_strength = 0.05
	b1.target_seabed_depth = -12.0
	b1.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.SURFACE_ARCHIPELAGO,
		BiomeDef.TerrainArchetype.SURFACE_ARCHIPELAGO,
		BiomeDef.TerrainArchetype.CORAL_REEF,
	])
	b1.ambient_heat_multiplier = 0.95
	b1.current_strength = 0.55
	b1.sonar_interference = 0.0
	_fill_standard_pools(b1, false)
	list.append(b1)

	# 3. Canion dos Cascos
	var b2 := BiomeDef.new()
	b2.biome_id = ID_HULL_GRAVEYARD
	b2.biome_index = 2
	b2.display_name = "Cânion dos Cascos"
	b2.subtitle = "Rust Hull Canyon"
	b2.danger_tier_base = 2
	b2.background_color = Color(0.032, 0.018, 0.014, 1.0)
	b2.ambient_light_color = Color(0.22, 0.14, 0.09, 1.0)
	b2.ambient_light_energy = 0.16
	b2.fog_light_color = Color(0.14, 0.085, 0.048, 1.0)
	b2.fog_density = 0.038
	b2.volumetric_fog_density = 0.030
	b2.volumetric_fog_albedo = Color(0.45, 0.28, 0.16, 1.0)
	b2.volumetric_fog_emission = Color(0.025, 0.014, 0.006, 1.0)
	b2.directional_light_color = Color(0.58, 0.36, 0.20, 1.0)
	b2.directional_light_energy = 0.11
	b2.rock_primary_color = Color(0.42, 0.27, 0.18, 1.0)
	b2.rock_secondary_color = Color(0.22, 0.14, 0.11, 1.0)
	b2.bio_moss_color = Color(0.58, 0.34, 0.14, 1.0)
	b2.metal_rust_color = Color(0.52, 0.22, 0.11, 1.0)
	b2.accent_glow_color = Color(1.0, 0.68, 0.16, 1.0)
	b2.accent_emission_energy = 1.4
	b2.bio_emission_strength = 0.06
	b2.target_seabed_depth = -34.0
	b2.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.CANYON,
		BiomeDef.TerrainArchetype.CANYON,
		BiomeDef.TerrainArchetype.ROCK_SPIRES,
	])
	b2.ambient_heat_multiplier = 1.05
	b2.current_strength = 0.35
	b2.sonar_interference = 0.08
	_fill_standard_pools(b2, false)
	list.append(b2)

	# 4. Plataforma Glacial (ICEBERGS SUBMERSOS + RESFRIA CALDEIRA)
	var b3 := BiomeDef.new()
	b3.biome_id = ID_GLACIAL_SHELF
	b3.biome_index = 3
	b3.display_name = "Plataforma Glacial"
	b3.subtitle = "Submerged Iceberg Shelf"
	b3.danger_tier_base = 2
	b3.background_color = Color(0.014, 0.040, 0.062, 1.0)
	b3.ambient_light_color = Color(0.18, 0.36, 0.48, 1.0)
	b3.ambient_light_energy = 0.21
	b3.fog_light_color = Color(0.09, 0.22, 0.32, 1.0)
	b3.fog_density = 0.032
	b3.volumetric_fog_density = 0.025
	b3.volumetric_fog_albedo = Color(0.46, 0.72, 0.86, 1.0)
	b3.volumetric_fog_emission = Color(0.014, 0.036, 0.052, 1.0)
	b3.directional_light_color = Color(0.64, 0.86, 1.0, 1.0)
	b3.directional_light_energy = 0.15
	b3.rock_primary_color = Color(0.48, 0.68, 0.78, 1.0)
	b3.rock_secondary_color = Color(0.22, 0.38, 0.50, 1.0)
	b3.bio_moss_color = Color(0.74, 0.90, 0.96, 1.0)
	b3.metal_rust_color = Color(0.32, 0.44, 0.54, 1.0)
	b3.accent_glow_color = Color(0.55, 0.94, 1.0, 1.0)
	b3.accent_emission_energy = 1.35
	b3.bio_emission_strength = 0.22
	b3.target_seabed_depth = -42.0
	b3.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.FLAT,
		BiomeDef.TerrainArchetype.CANYON,
		BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND,
	])
	b3.ambient_heat_multiplier = 0.65
	b3.current_strength = 0.60
	b3.sonar_interference = 0.05
	_fill_standard_pools(b3, false)
	list.append(b3)

	# 5. Cavernas Bioluminescentes
	var b4 := BiomeDef.new()
	b4.biome_id = ID_BIOLUM_CAVERNS
	b4.biome_index = 4
	b4.display_name = "Cavernas Bioluminescentes"
	b4.subtitle = "Bioluminescent Crystal Caverns"
	b4.danger_tier_base = 3
	b4.background_color = Color(0.010, 0.012, 0.048, 1.0)
	b4.ambient_light_color = Color(0.08, 0.14, 0.32, 1.0)
	b4.ambient_light_energy = 0.16
	b4.fog_light_color = Color(0.032, 0.09, 0.22, 1.0)
	b4.fog_density = 0.036
	b4.volumetric_fog_density = 0.028
	b4.volumetric_fog_albedo = Color(0.18, 0.38, 0.66, 1.0)
	b4.volumetric_fog_emission = Color(0.008, 0.034, 0.068, 1.0)
	b4.directional_light_color = Color(0.24, 0.56, 0.88, 1.0)
	b4.directional_light_energy = 0.11
	b4.rock_primary_color = Color(0.16, 0.18, 0.38, 1.0)
	b4.rock_secondary_color = Color(0.08, 0.09, 0.22, 1.0)
	b4.bio_moss_color = Color(0.12, 0.78, 0.92, 1.0)
	b4.metal_rust_color = Color(0.22, 0.28, 0.44, 1.0)
	b4.accent_glow_color = Color(0.15, 0.96, 1.0, 1.0)
	b4.accent_emission_energy = 1.95
	b4.bio_emission_strength = 0.65
	b4.target_seabed_depth = -56.0
	b4.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.CAVERN,
		BiomeDef.TerrainArchetype.CAVERN,
		BiomeDef.TerrainArchetype.CORAL_REEF,
	])
	b4.ambient_heat_multiplier = 1.0
	b4.current_strength = 0.15
	b4.sonar_interference = 0.38
	_fill_standard_pools(b4, false)
	list.append(b4)

	# 6. Pantano Biotoxico (Irreal Acido)
	var b5 := BiomeDef.new()
	b5.biome_id = ID_BIOTOXIC_MIRE
	b5.biome_index = 5
	b5.display_name = "Pântano Biotóxico"
	b5.subtitle = "Radioactive Acid Mire"
	b5.danger_tier_base = 3
	b5.background_color = Color(0.014, 0.036, 0.012, 1.0)
	b5.ambient_light_color = Color(0.14, 0.28, 0.09, 1.0)
	b5.ambient_light_energy = 0.17
	b5.fog_light_color = Color(0.08, 0.20, 0.04, 1.0)
	b5.fog_density = 0.040
	b5.volumetric_fog_density = 0.034
	b5.volumetric_fog_albedo = Color(0.32, 0.62, 0.16, 1.0)
	b5.volumetric_fog_emission = Color(0.022, 0.062, 0.010, 1.0)
	b5.directional_light_color = Color(0.45, 0.85, 0.22, 1.0)
	b5.directional_light_energy = 0.11
	b5.rock_primary_color = Color(0.24, 0.17, 0.30, 1.0)
	b5.rock_secondary_color = Color(0.13, 0.09, 0.18, 1.0)
	b5.bio_moss_color = Color(0.44, 0.96, 0.16, 1.0)
	b5.metal_rust_color = Color(0.28, 0.34, 0.16, 1.0)
	b5.accent_glow_color = Color(0.52, 1.0, 0.14, 1.0)
	b5.accent_emission_energy = 2.15
	b5.bio_emission_strength = 0.88
	b5.target_seabed_depth = -46.0
	b5.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.FLAT,
		BiomeDef.TerrainArchetype.CORAL_REEF,
		BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND,
	])
	b5.ambient_heat_multiplier = 1.15
	b5.current_strength = 0.55
	b5.sonar_interference = 0.24
	_fill_standard_pools(b5, false)
	list.append(b5)

	# 7. Jardim de Fungos Abissais (Irreal Organico — Cogumelos Gigantes)
	var b6 := BiomeDef.new()
	b6.biome_id = ID_FUNGAL_GARDEN
	b6.biome_index = 6
	b6.display_name = "Jardim de Fungos Abissais"
	b6.subtitle = "Giant Spore Forest"
	b6.danger_tier_base = 3
	b6.background_color = Color(0.028, 0.010, 0.036, 1.0)
	b6.ambient_light_color = Color(0.26, 0.11, 0.28, 1.0)
	b6.ambient_light_energy = 0.18
	b6.fog_light_color = Color(0.16, 0.06, 0.20, 1.0)
	b6.fog_density = 0.036
	b6.volumetric_fog_density = 0.030
	b6.volumetric_fog_albedo = Color(0.54, 0.20, 0.56, 1.0)
	b6.volumetric_fog_emission = Color(0.038, 0.012, 0.044, 1.0)
	b6.directional_light_color = Color(0.76, 0.36, 0.82, 1.0)
	b6.directional_light_energy = 0.12
	b6.rock_primary_color = Color(0.28, 0.14, 0.34, 1.0)
	b6.rock_secondary_color = Color(0.15, 0.08, 0.20, 1.0)
	b6.bio_moss_color = Color(0.86, 0.28, 0.62, 1.0)
	b6.metal_rust_color = Color(0.42, 0.20, 0.36, 1.0)
	b6.accent_glow_color = Color(1.0, 0.42, 0.78, 1.0)
	b6.accent_emission_energy = 2.05
	b6.bio_emission_strength = 0.72
	b6.target_seabed_depth = -50.0
	b6.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.CORAL_REEF,
		BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND,
		BiomeDef.TerrainArchetype.CAVERN,
	])
	b6.ambient_heat_multiplier = 1.0
	b6.current_strength = 0.25
	b6.sonar_interference = 0.18
	_fill_standard_pools(b6, false)
	list.append(b6)

	# 8. Fenda Eletromagnetica (Irreal Tempestade / Torres Eletricas)
	var b7 := BiomeDef.new()
	b7.biome_id = ID_ELECTRO_RIFT
	b7.biome_index = 7
	b7.display_name = "Fenda Eletromagnética"
	b7.subtitle = "Abyssal Volt Storm"
	b7.danger_tier_base = 4
	b7.background_color = Color(0.008, 0.014, 0.044, 1.0)
	b7.ambient_light_color = Color(0.10, 0.16, 0.42, 1.0)
	b7.ambient_light_energy = 0.17
	b7.fog_light_color = Color(0.05, 0.10, 0.28, 1.0)
	b7.fog_density = 0.038
	b7.volumetric_fog_density = 0.032
	b7.volumetric_fog_albedo = Color(0.24, 0.38, 0.88, 1.0)
	b7.volumetric_fog_emission = Color(0.018, 0.028, 0.090, 1.0)
	b7.directional_light_color = Color(0.42, 0.56, 1.0, 1.0)
	b7.directional_light_energy = 0.12
	b7.rock_primary_color = Color(0.14, 0.16, 0.26, 1.0)
	b7.rock_secondary_color = Color(0.07, 0.08, 0.15, 1.0)
	b7.bio_moss_color = Color(0.32, 0.48, 1.0, 1.0)
	b7.metal_rust_color = Color(0.56, 0.36, 0.22, 1.0)
	b7.accent_glow_color = Color(0.38, 0.62, 1.0, 1.0)
	b7.accent_emission_energy = 2.40
	b7.bio_emission_strength = 0.78
	b7.target_seabed_depth = -66.0
	b7.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.CANYON,
		BiomeDef.TerrainArchetype.ROCK_SPIRES,
		BiomeDef.TerrainArchetype.FLAT,
	])
	b7.ambient_heat_multiplier = 1.15
	b7.current_strength = 0.90
	b7.sonar_interference = 0.62
	_fill_standard_pools(b7, true)
	list.append(b7)

	# 9. Fenda de Lava & Magma
	var b8 := BiomeDef.new()
	b8.biome_id = ID_THERMAL_ABYSS
	b8.biome_index = 8
	b8.display_name = "Fenda de Lava & Magma"
	b8.subtitle = "Molten Volcanic Abyss"
	b8.danger_tier_base = 4
	b8.background_color = Color(0.042, 0.008, 0.006, 1.0)
	b8.ambient_light_color = Color(0.28, 0.07, 0.03, 1.0)
	b8.ambient_light_energy = 0.16
	b8.fog_light_color = Color(0.19, 0.042, 0.018, 1.0)
	b8.fog_density = 0.042
	b8.volumetric_fog_density = 0.034
	b8.volumetric_fog_albedo = Color(0.55, 0.16, 0.08, 1.0)
	b8.volumetric_fog_emission = Color(0.065, 0.015, 0.004, 1.0)
	b8.directional_light_color = Color(0.75, 0.24, 0.10, 1.0)
	b8.directional_light_energy = 0.10
	b8.rock_primary_color = Color(0.14, 0.09, 0.10, 1.0)
	b8.rock_secondary_color = Color(0.06, 0.04, 0.05, 1.0)
	b8.bio_moss_color = Color(0.98, 0.34, 0.06, 1.0)
	b8.metal_rust_color = Color(0.30, 0.12, 0.09, 1.0)
	b8.accent_glow_color = Color(1.0, 0.38, 0.05, 1.0)
	b8.accent_emission_energy = 2.45
	b8.bio_emission_strength = 0.95
	b8.target_seabed_depth = -76.0
	b8.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.CANYON,
		BiomeDef.TerrainArchetype.ROCK_SPIRES,
		BiomeDef.TerrainArchetype.CAVERN,
	])
	b8.ambient_heat_multiplier = 1.55
	b8.current_strength = 0.45
	b8.sonar_interference = 0.22
	_fill_standard_pools(b8, true)
	list.append(b8)

	# 10. Cordilheira dos Picos (Montanhas Colossais / Ossario)
	var b9 := BiomeDef.new()
	b9.biome_id = ID_BONE_PEAKS
	b9.biome_index = 9
	b9.display_name = "Cordilheira dos Picos"
	b9.subtitle = "Abyssal Bone Peaks"
	b9.danger_tier_base = 4
	b9.background_color = Color(0.024, 0.018, 0.036, 1.0)
	b9.ambient_light_color = Color(0.24, 0.24, 0.30, 1.0)
	b9.ambient_light_energy = 0.17
	b9.fog_light_color = Color(0.14, 0.12, 0.20, 1.0)
	b9.fog_density = 0.034
	b9.volumetric_fog_density = 0.026
	b9.volumetric_fog_albedo = Color(0.46, 0.42, 0.54, 1.0)
	b9.volumetric_fog_emission = Color(0.024, 0.014, 0.036, 1.0)
	b9.directional_light_color = Color(0.68, 0.64, 0.76, 1.0)
	b9.directional_light_energy = 0.12
	b9.rock_primary_color = Color(0.56, 0.54, 0.50, 1.0)
	b9.rock_secondary_color = Color(0.30, 0.31, 0.35, 1.0)
	b9.bio_moss_color = Color(0.68, 0.26, 0.86, 1.0)
	b9.metal_rust_color = Color(0.42, 0.36, 0.32, 1.0)
	b9.accent_glow_color = Color(0.88, 0.26, 1.0, 1.0)
	b9.accent_emission_energy = 2.0
	b9.bio_emission_strength = 0.55
	b9.target_seabed_depth = -52.0
	b9.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.ROCK_SPIRES,
		BiomeDef.TerrainArchetype.ROCK_SPIRES,
		BiomeDef.TerrainArchetype.SEAMOUNT_ISLAND,
	])
	b9.ambient_heat_multiplier = 1.0
	b9.current_strength = 0.70
	b9.sonar_interference = 0.18
	_fill_standard_pools(b9, true)
	list.append(b9)

	# 11. Monolitos do Vazio (Semi-Horror Megalitico — Fossa Ultra-Profunda + Blocos Perfeitos)
	var b10 := BiomeDef.new()
	b10.biome_id = ID_VOID_MONOLITHS
	b10.biome_index = 10
	b10.display_name = "Monólitos do Vazio"
	b10.subtitle = "Megalithic Void Trench"
	b10.danger_tier_base = 5
	b10.background_color = Color(0.004, 0.004, 0.008, 1.0)
	b10.ambient_light_color = Color(0.08, 0.07, 0.12, 1.0)
	b10.ambient_light_energy = 0.11
	b10.fog_light_color = Color(0.025, 0.022, 0.042, 1.0)
	b10.fog_density = 0.046
	b10.volumetric_fog_density = 0.038
	b10.volumetric_fog_albedo = Color(0.18, 0.15, 0.24, 1.0)
	b10.volumetric_fog_emission = Color(0.010, 0.006, 0.018, 1.0)
	b10.directional_light_color = Color(0.45, 0.38, 0.56, 1.0)
	b10.directional_light_energy = 0.07
	b10.rock_primary_color = Color(0.08, 0.08, 0.11, 1.0)
	b10.rock_secondary_color = Color(0.03, 0.03, 0.05, 1.0)
	b10.bio_moss_color = Color(0.18, 0.14, 0.24, 1.0)
	b10.metal_rust_color = Color(0.10, 0.10, 0.14, 1.0)
	b10.accent_glow_color = Color(1.0, 0.84, 0.36, 1.0)
	b10.accent_emission_energy = 2.35
	b10.bio_emission_strength = 0.45
	b10.target_seabed_depth = -104.0
	b10.terrain_archetypes = PackedInt32Array([
		BiomeDef.TerrainArchetype.VOID_MONOLITHS,
		BiomeDef.TerrainArchetype.VOID_MONOLITHS,
		BiomeDef.TerrainArchetype.CANYON,
	])
	b10.ambient_heat_multiplier = 0.90
	b10.current_strength = 0.20
	b10.sonar_interference = 0.50
	_fill_standard_pools(b10, true)
	list.append(b10)

	return list


static func _fill_standard_pools(b: BiomeDef, high_tier: bool) -> void:
	b.enemy_scene_paths = _get_biome_enemy_paths(b.biome_id)
	b.hazard_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/hazard_naval_mine.tscn",
		"res://game/submarine_coop/hazards/hazard_debris_cable.tscn",
	])
	b.loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/items/item_abyssal_crystal.tscn",
		"res://game/submarine_coop/items/item_scrap_pearl.tscn",
		"res://game/submarine_coop/items/item_hull_kit.tscn",
		"res://game/submarine_coop/items/item_coal.tscn",
		"res://game/submarine_coop/items/item_bio_amber.tscn",
		"res://game/submarine_coop/items/item_ancient_relic.tscn",
	])
	if high_tier:
		b.loot_scene_paths.append("res://game/submarine_coop/items/item_void_shard.tscn")
	b.tool_loot_scene_paths = PackedStringArray([
		"res://game/submarine_coop/stations/node_harvestable_crystal.tscn",
	])
	b.nest_scene_paths = PackedStringArray([
		"res://game/submarine_coop/hazards/creature_nest.tscn",
	])
	b.enemy_density_mult = 1.35 if high_tier else 1.0
	b.hazard_density_mult = 1.30 if high_tier else 0.95
	b.loot_density_mult = 1.45 if high_tier else 1.15
	b.has_boss_roaming = high_tier


static func _get_biome_enemy_paths(biome_id: StringName) -> PackedStringArray:
	match biome_id:
		ID_RUST_KELP:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_puffer_chomp.tscn",
				"res://game/submarine_coop/creatures/creature_slime_squid.tscn",
				"res://game/submarine_coop/creatures/creature_rust_barnacle_crawler.tscn",
			])
		ID_FOG_ARCHIPELAGO:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_boxer_crab.tscn",
				"res://game/submarine_coop/creatures/creature_puffer_chomp.tscn",
				"res://game/submarine_coop/creatures/creature_rust_barnacle_crawler.tscn",
			])
		ID_HULL_GRAVEYARD:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_rust_barnacle_crawler.tscn",
				"res://game/submarine_coop/creatures/creature_rust_barnacle_crawler.tscn",
				"res://game/submarine_coop/creatures/creature_boxer_crab.tscn",
			])
		ID_GLACIAL_SHELF:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_frost_jelly.tscn",
				"res://game/submarine_coop/creatures/creature_frost_jelly.tscn",
				"res://game/submarine_coop/creatures/creature_crystal_angler.tscn",
			])
		ID_BIOLUM_CAVERNS:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_crystal_angler.tscn",
				"res://game/submarine_coop/creatures/creature_crystal_angler.tscn",
				"res://game/submarine_coop/creatures/creature_frost_jelly.tscn",
			])
		ID_BIOTOXIC_MIRE:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_acid_leech.tscn",
				"res://game/submarine_coop/creatures/creature_acid_leech.tscn",
				"res://game/submarine_coop/creatures/creature_slime_squid.tscn",
			])
		ID_FUNGAL_GARDEN:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_spore_drifter.tscn",
				"res://game/submarine_coop/creatures/creature_spore_drifter.tscn",
				"res://game/submarine_coop/creatures/creature_acid_leech.tscn",
			])
		ID_ELECTRO_RIFT:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_volt_eel.tscn",
				"res://game/submarine_coop/creatures/creature_volt_eel.tscn",
				"res://game/submarine_coop/creatures/creature_crystal_angler.tscn",
			])
		ID_THERMAL_ABYSS:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_magma_serpent.tscn",
				"res://game/submarine_coop/creatures/creature_magma_serpent.tscn",
				"res://game/submarine_coop/creatures/creature_rust_barnacle_crawler.tscn",
			])
		ID_BONE_PEAKS:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_bone_stalker.tscn",
				"res://game/submarine_coop/creatures/creature_bone_stalker.tscn",
				"res://game/submarine_coop/creatures/creature_crystal_angler.tscn",
			])
		ID_VOID_MONOLITHS:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_void_watcher.tscn",
				"res://game/submarine_coop/creatures/creature_void_watcher.tscn",
				"res://game/submarine_coop/creatures/creature_bone_stalker.tscn",
			])
		_:
			return PackedStringArray([
				"res://game/submarine_coop/creatures/creature_slime_squid.tscn",
				"res://game/submarine_coop/creatures/creature_puffer_chomp.tscn",
				"res://game/submarine_coop/creatures/creature_boxer_crab.tscn",
			])


static func get_biome_by_id(biomes: Array[BiomeDef], target_id: StringName) -> BiomeDef:
	for b in biomes:
		if b != null and b.biome_id == target_id:
			return b
	return biomes[0] if not biomes.is_empty() else null


static func compute_progression_distance(world_pos: Vector3, world_seed: int) -> float:
	var horiz_dist: float = Vector2(world_pos.x, world_pos.z).length()
	var depth_down: float = maxf(0.0, -world_pos.y)
	var base_prog: float = horiz_dist + depth_down * 1.4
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
		secondary_biome = biomes[posmod(slot_idx + 1, count)]
		blend_w = clampf((frac - (1.0 - edge_frac)) / (edge_frac * 2.0), 0.0, 0.5)
	elif frac < edge_frac and slot_idx > 0:
		secondary_biome = biomes[posmod(slot_idx - 1, count)]
		blend_w = clampf((edge_frac - frac) / (edge_frac * 2.0), 0.0, 0.5)
	return {
		"primary": primary_biome,
		"secondary": secondary_biome,
		"blend": blend_w,
		"biome_index": primary_idx,
		"difficulty_tier": tier,
		"progression_distance": prog,
		"seabed_y": primary_biome.target_seabed_depth,
	}
