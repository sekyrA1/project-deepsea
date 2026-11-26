class_name CreatureDefinition
extends Resource
## Definição modular de criatura marinha / alvo de combate.
## Configura comportamento de IA, sensibilidade às armas cômicas (cenoura, jato d'água, grampo), ataque e drops.

enum BehaviorType {
	CURIOUS_GRAZER,
	CHOMP_STALKER,
	SLIME_GREMLIN,
	HEAVY_CRAB,
}

@export var creature_id: StringName = &"sea_creature"
@export var display_name: String = "Criatura Abissal"
@export var behavior_type: BehaviorType = BehaviorType.CHOMP_STALKER
@export var swim_speed: float = 3.2
@export var chase_speed: float = 5.4
@export var patrol_radius: float = 5.5
@export var detection_radius: float = 20.0
@export var lure_detection_radius: float = 28.0
@export var attack_range: float = 2.1
@export var attack_cooldown_sec: float = 1.4
@export var attack_player_jolt: float = 7.5
@export var craft_attack_severity: float = 3.5
@export var attack_camera_trauma: float = 0.25
@export var disarm_player_on_hit: bool = false
@export var prefers_lure_group: StringName = &"carrot_lure"
@export var water_clean_sensitivity: float = 0.0 # Dano extra quando atingida por cleans_surfaces (Pistola d'Água)
@export var drop_loot_scenes: Array[PackedScene] = []
@export var drop_count_min: int = 1
@export var drop_count_max: int = 2
@export var aggro_sound_preset: StringName = &"creature_chirp"
@export var hurt_sound_preset: StringName = &"creature_bonk"
@export var death_sound_preset: StringName = &"creature_pop"
