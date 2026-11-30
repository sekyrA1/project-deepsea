class_name WeaponDefinition
extends Resource
## Definição modular e reutilizável de arma (Resource).
## Configura modo de disparo, dano, recuo, munição, efeitos especiais (grampo, isca, desentupidor, limpeza) e áudio.

enum FireMode {
	PROJECTILE,
	RAYCAST_TETHER,
	MELEE_SWEEP,
	STREAM_SPRAY,
}

@export var weapon_id: StringName = &"generic_weapon"
@export var display_name: String = "Arma"
@export var fire_mode: FireMode = FireMode.PROJECTILE
@export var damage: float = 12.0
@export var knockback_force: float = 14.0
@export var recoil_impulse: float = 1.6
@export var recoil_only_in_fluid_mode: bool = false
@export var cooldown_sec: float = 0.35
@export var max_range: float = 28.0
@export var melee_radius: float = 0.72
@export var projectile_scene: PackedScene
@export var projectile_speed: float = 24.0
@export var projectile_gravity_scale: float = 0.18
@export var projectile_spread_deg: float = 1.5
@export var pellets_per_shot: int = 1
@export var max_ammo: int = -1 # -1 = munição infinita
@export var ammo_per_shot: int = 1
@export var reload_ammo_type: StringName = &"" # Ex: &"staples", &"carrots" (consome item real da mochila/hotbar)
@export var reload_duration_sec: float = 1.2
@export var reload_sound_preset: StringName = &"lever_clunk"
@export var refill_in_water_rate: float = 0.0 # Unidades/s recarregadas passivamente ao estar submerso (ex: Pistola d'Água)
@export var water_manual_refill_rate: float = 0.0 # Unidades/s recarregadas ativamente ao apertar [R] na água
@export var pin_duration_sec: float = 0.0 # Duração de imobilização/grampo no alvo
@export var tether_pull_impulse: float = 0.0 # Força do cabo/desentupidor para puxar itens ou rebocar jogador
@export var lure_group: StringName = &"" # Grupo de isca opcional para projéteis (ex: &"carrot_lure")
@export var cleans_surfaces: bool = false # Se true, chama clean_surface/extinguish em alvos compatíveis
@export var damage_craft_hull: bool = false # Mantém paredes do próprio submarino protegidas por padrão
@export var fire_sound_preset: StringName = &"lever_clunk"
@export var hit_sound_preset: StringName = &"metal_clank"
@export var empty_sound_preset: StringName = &"weapon_empty"
@export var camera_trauma: float = 0.15
