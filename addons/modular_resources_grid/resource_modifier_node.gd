class_name ResourceModifierNode
extends Node
## Modificador modular que injeta ou drena um ResourceContainerNode.
## Serve para:
## - Vazamento de vapor (drena "steam" quando ativo)
## - Rachadura no casco ou Escotilha aberta (injeta "flood_water" quando ativo)
## - Fornalha / Reator (injeta "steam" quando recebe item via sinal)
## - Bomba de drenagem (remove "flood_water" ao ser acionada)

@export var target_container: ResourceContainerNode
@export var target_resource_id: StringName = &""
@export var is_active: bool = false
@export var continuous_rate_per_sec: float = -5.0
@export var instant_burst_amount: float = 25.0


func set_active(active: bool) -> void:
	is_active = active


func activate_modifier() -> void:
	is_active = true


func deactivate_modifier() -> void:
	is_active = false


func trigger_instant_burst(_optional_arg: Variant = null) -> void:
	if target_container != null:
		target_container.add_amount(instant_burst_amount)


func _process(delta: float) -> void:
	if is_active and target_container != null and not is_zero_approx(continuous_rate_per_sec):
		target_container.add_amount(continuous_rate_per_sec * delta)
