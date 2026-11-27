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
@export var volumetric_fog_density: float = 0.026
@export var volumetric_fog_albedo: Color = Color(0.22, 0.36, 0.28, 1.0)
@export var volumetric_fog_emission: Color = Color(0.008, 0.022, 0.016, 1.0)
@export var directional_light_color: Color = Color(0.26, 0.44, 0.36, 1.0)
@export var directional_light_energy: float = 0.11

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


func get_tier_scaled_fog_density(difficulty_tier: int) -> float:
	var tier_step: int = maxi(0, difficulty_tier - 1)
	return clampf(fog_density + float(tier_step) * 0.004, 0.018, 0.072)


func get_tier_scaled_volumetric_density(difficulty_tier: int) -> float:
	var tier_step: int = maxi(0, difficulty_tier - 1)
	return clampf(volumetric_fog_density + float(tier_step) * 0.003, 0.014, 0.062)


func get_tier_scaled_enemy_multiplier(difficulty_tier: int) -> float:
	var tier_step: int = maxi(0, difficulty_tier - 1)
	return 1.0 + float(tier_step) * 0.35


func get_effective_danger_level(difficulty_tier: int) -> int:
	return danger_tier_base + maxi(0, difficulty_tier - 1) * 4
