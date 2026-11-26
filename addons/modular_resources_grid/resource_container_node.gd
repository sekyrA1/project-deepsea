class_name ResourceContainerNode
extends Node
## Tanque/Bateria genérico para QUALQUER recurso numérico de qualquer jogo:
## Vapor, Energia Elétrica, Oxigênio, Água de Alagamento, Combustível, Escudo ou Calor.
## Substitui sistemas monolíticos por nós individuais combináveis.

signal value_changed(current: float, maximum: float, ratio: float)
signal depleted()
signal overflowed()

@export var resource_id: StringName = &"generic_resource"
@export var max_value: float = 100.0
@export var start_value: float = 50.0
@export var passive_delta_per_sec: float = 0.0
@export var allow_overflow_reset: bool = false
@export var overflow_reset_ratio: float = 0.35

var current_value: float = 0.0


func _ready() -> void:
	current_value = clampf(start_value, 0.0, max_value)
	value_changed.emit(current_value, max_value, get_ratio())


func get_ratio() -> float:
	return clampf(current_value / max_value, 0.0, 1.0) if max_value > 0.0 else 0.0


func add_amount(amount: float) -> void:
	if amount == 0.0:
		return
	var prev := current_value
	var raw_next := current_value + amount

	if raw_next > max_value:
		overflowed.emit()
		if allow_overflow_reset:
			current_value = max_value * overflow_reset_ratio
		else:
			current_value = max_value
	elif raw_next <= 0.0:
		current_value = 0.0
		if prev > 0.0:
			depleted.emit()
	else:
		current_value = raw_next

	if not is_equal_approx(prev, current_value):
		value_changed.emit(current_value, max_value, get_ratio())


func _process(delta: float) -> void:
	if not is_zero_approx(passive_delta_per_sec):
		add_amount(passive_delta_per_sec * delta)
