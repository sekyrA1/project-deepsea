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

@export_group("Economia e Fragilidade (Loot)")
@export var base_value: int = 0
@export var is_fragile_loot: bool = false
@export var max_loot_health: float = 100.0
@export var impact_speed_threshold: float = 5.8
@export var impact_damage_per_mps: float = 12.5


func has_tag(tag: StringName) -> bool:
	return tags.has(tag)
