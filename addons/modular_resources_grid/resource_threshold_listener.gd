class_name ResourceThresholdListener
extends Node
## Observa qualquer ResourceContainerNode e dispara estados quando o valor cruza um limiar.
## Exemplo 1: Lâmpada ou Sonar que desliga quando o tanque "electricity" <= 0.05.
## Exemplo 2: Sirene de alarme que toca quando "flood_water" >= 0.70.

signal state_changed(is_above_threshold: bool)
signal crossed_above()
signal crossed_below()

@export var target_container: ResourceContainerNode
@export var target_resource_id: StringName = &""
@export_range(0.0, 1.0) var threshold_ratio: float = 0.1
@export var invert_output: bool = false

var is_above: bool = true


func _ready() -> void:
	if target_container != null:
		bind_container(target_container)


func bind_container(container: ResourceContainerNode) -> void:
	if target_container != null and target_container.value_changed.is_connected(_on_value_changed):
		target_container.value_changed.disconnect(_on_value_changed)
	target_container = container
	if target_container != null:
		if not target_container.value_changed.is_connected(_on_value_changed):
			target_container.value_changed.connect(_on_value_changed)
		_evaluate(target_container.get_ratio(), true)


func _on_value_changed(_current: float, _max: float, ratio: float) -> void:
	_evaluate(ratio, false)


func _evaluate(ratio: float, force_emit: bool) -> void:
	var raw_state := ratio >= threshold_ratio
	var final_state := (not raw_state) if invert_output else raw_state
	if force_emit or final_state != is_above:
		is_above = final_state
		state_changed.emit(is_above)
		if is_above:
			crossed_above.emit()
		else:
			crossed_below.emit()
