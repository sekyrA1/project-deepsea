class_name ItemDefinition
extends Resource
## Recurso de dados puro (Data-Driven) para qualquer item físico de qualquer jogo.
## Usa um sistema de TAGS (ex: &"fuel", &"tool_wrench", &"tool_sealant", &"heavy")
## para que estações nunca dependam de um item específico ("carvão"), mas sim de uma categoria!

@export var item_id: StringName = &"generic_item"
@export var display_name: String = "Item"
@export var icon: Texture2D
@export var tags: Array[StringName] = []
@export var throw_impulse: float = 11.0
@export var use_recoil_impulse: float = 0.0
@export var grip_position_offset: Vector3 = Vector3.ZERO
@export var grip_rotation_degrees: Vector3 = Vector3.ZERO
@export var hand_position_offset: Vector3 = Vector3.ZERO
@export var hand_rotation_degrees: Vector3 = Vector3.ZERO
@export var both_position_offset: Vector3 = Vector3.ZERO
@export var both_rotation_degrees: Vector3 = Vector3.ZERO

@export_group("Mão Esquerda / Empunhadura Dupla")
@export var two_handed: bool = false
@export var left_hand_position_offset: Vector3 = Vector3.ZERO
@export var left_hand_rotation_degrees: Vector3 = Vector3.ZERO

@export_group("Animações FP IK (Socket & Animation Driven)")
@export var hold_animation_clip: FPIKAnimationClip
@export var equip_animation_clip: FPIKAnimationClip
@export var use_animation_clip: FPIKAnimationClip
@export var melee_swing_clip: FPIKAnimationClip

@export_group("Economia e Fragilidade (Loot)")
@export var base_value: int = 0
@export var is_fragile_loot: bool = false
@export var max_loot_health: float = 100.0
@export var impact_speed_threshold: float = 5.8
@export var impact_damage_per_mps: float = 12.5

@export_group("Munição & Recarga")
@export var ammo_type: StringName = &""
@export var ammo_amount: int = 0
@export var max_stack_in_backpack: int = 6

@export_group("Equipamento / Roupa / Mochila / O2")
## Slots válidos: &"head", &"chest", &"legs", &"feet", &"back" (mochila ou tanque O2)
@export var equip_slot: StringName = &""
@export var wearable_rigged_scene: PackedScene
@export var backpack_slot_count: int = 0
@export var bonus_max_oxygen: float = 0.0
@export var oxygen_drain_multiplier: float = 1.0
@export var bonus_swim_speed: float = 0.0
@export var bonus_walk_speed: float = 0.0
@export var damage_reduction: float = 0.0
@export var grants_diving_mask: bool = false
@export var world_scene_path: String = ""


func has_tag(tag: StringName) -> bool:
	return tags.has(tag)
