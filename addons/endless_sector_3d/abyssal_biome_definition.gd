@tool
class_name AbyssalBiomeDefinition
extends Resource
## Definicao modular de bioma abissal-industrial para streaming infinito 3D.
## Armazena atmosfera (WorldEnvironment), paleta de materiais, modificadores de relevo Voronoi,
## efeitos ambientais e pools de encontros.

enum TerrainArchetype {
	FLAT = 0,
	CANYON = 1,
	CAVERN = 2,
	CORAL_REEF = 3,
	ROCK_SPIRES = 4,
	SEAMOUNT_ISLAND = 5,
	SURFACE_ARCHIPELAGO = 6,
	VOID_MONOLITHS = 7,
}

@export var biome_id: StringName = &"rust_kelp_shallows"
@export var biome_index: int = 0
@export var display_name: String = "Fenda de Algas Enferrujadas"
@export var subtitle: String = "Rust-Kelp Shallows"
@export var danger_tier_base: int = 1

@export_group("Atmosfera e Iluminacao")
@export var background_color: Color = Color(0.012, 0.032, 0.028, 1.0)
@export var ambient_light_color: Color = Color(0.06, 0.13, 0.10, 1.0)
@export var ambient_light_energy: float = 0.14
@export var fog_light_color: Color = Color(0.035, 0.085, 0.068, 1.0)
@export var fog_density: float = 0.034
@export var directional_light_color: Color = Color(0.26, 0.44, 0.36, 1.0)
@export var directional_light_energy: float = 0.11

@export_group("Volumetric Fog e Luz Volumetrica Low-Cost")
@export var use_volumetric_fog: bool = true
@export var volumetric_fog_density: float = 0.026
@export var volumetric_fog_albedo: Color = Color(0.22, 0.36, 0.28, 1.0)
@export var volumetric_fog_emission: Color = Color(0.008, 0.022, 0.016, 1.0)
@export_range(-0.9, 0.9, 0.02) var volumetric_fog_anisotropy: float = 0.45
@export_range(24.0, 160.0, 2.0) var volumetric_fog_length: float = 72.0
@export_range(0.5, 6.0, 0.1) var volumetric_fog_detail_spread: float = 2.0
@export_range(0.0, 2.0, 0.05) var volumetric_fog_ambient_inject: float = 0.35
@export_range(0.0, 1.0, 0.05) var volumetric_fog_sky_affect: float = 0.25
@export var use_low_cost_god_rays: bool = true
@export var god_ray_color: Color = Color(0.45, 0.88, 0.92, 1.0)
@export_range(0.0, 1.2, 0.02) var god_ray_intensity: float = 0.28
@export_range(0, 16, 1) var god_ray_count: int = 8

@export_group("Paleta e Terreno")
@export var rock_primary_color: Color = Color(0.09, 0.125, 0.105, 1.0)
@export var rock_secondary_color: Color = Color(0.045, 0.065, 0.058, 1.0)
@export var bio_moss_color: Color = Color(0.11, 0.22, 0.12, 1.0)
@export var metal_rust_color: Color = Color(0.32, 0.18, 0.11, 1.0)
@export var accent_glow_color: Color = Color(0.76, 0.58, 0.18, 1.0)
@export var accent_emission_energy: float = 1.15
@export var bio_emission_strength: float = 0.08
@export var target_seabed_depth: float = -20.0
@export var preferred_chunk_indices: PackedInt32Array = PackedInt32Array([0])
@export var terrain_archetypes: PackedInt32Array = PackedInt32Array([0, 3, 5])

@export_group("Efeitos Ambientais do Bioma")
@export var ambient_heat_multiplier: float = 1.0
@export var current_strength: float = 0.0
@export var sonar_interference: float = 0.0

@export_group("Encontros e Densidade")
@export var enemy_scene_paths: PackedStringArray = PackedStringArray()
@export var hazard_scene_paths: PackedStringArray = PackedStringArray()
@export var loot_scene_paths: PackedStringArray = PackedStringArray()
@export var tool_loot_scene_paths: PackedStringArray = PackedStringArray()
@export var nest_scene_paths: PackedStringArray = PackedStringArray()
@export var enemy_density_mult: float = 1.0
@export var hazard_density_mult: float = 1.0
@export var loot_density_mult: float = 1.0
@export var has_boss_roaming: bool = false

@export_group("Distribuicao Voronoi no Mundo")
@export var min_distance_from_bunker: float = 0.0
@export var max_distance_from_bunker: float = 0.0 # 0 = sem limite maximo
@export var spawn_weight: float = 1.0
@export var is_starter_biome: bool = false

@export_group("Pipeline Modular (.tres Strategy Stack)")
@export var terrain_modifiers: Array[BiomeTerrainModifier] = []
@export var surface_rules: Array[BiomeSurfaceRule] = []
@export var prop_layers: Array[BiomePropLayer] = []
@export var feature_spawners: Array[BiomeFeatureSpawner] = []
@export var environment_modules: Array[BiomeEnvironmentModule] = []


func prepare_modules_for_seed(world_seed: int) -> void:
	for mod in terrain_modifiers:
		if mod != null:
			mod.prepare_for_seed(world_seed)


func get_tier_scaled_fog_density(difficulty_tier: int) -> float:
	var tier_step: int = maxi(0, difficulty_tier - 1)
	return clampf(fog_density + float(tier_step) * 0.004, 0.018, 0.072)


func get_tier_scaled_volumetric_density(difficulty_tier: int) -> float:
	if not use_volumetric_fog:
		return 0.0
	var tier_step: int = maxi(0, difficulty_tier - 1)
	return clampf(volumetric_fog_density + float(tier_step) * 0.003, 0.004, 0.068)


func get_tier_scaled_enemy_multiplier(difficulty_tier: int) -> float:
	var tier_step: int = maxi(0, difficulty_tier - 1)
	return 1.0 + float(tier_step) * 0.35


func get_effective_danger_level(difficulty_tier: int) -> int:
	return danger_tier_base + maxi(0, difficulty_tier - 1) * 4
