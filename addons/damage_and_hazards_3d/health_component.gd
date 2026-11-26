class_name HealthComponent
extends Node
## Componente de integridade/vida 100% puro e reutilizável para objetos, módulos de veículos,
## portas destrutíveis ou inimigos.

signal health_changed(current: float, maximum: float, ratio: float)
signal damaged(amount: float)
signal depleted()
signal restored_full()

@export var max_health: float = 300.0
@export var start_broken: bool = false

var current_health: float = 300.0


func _ready() -> void:
	current_health = 0.0 if start_broken else max_health
	health_changed.emit(current_health, max_health, get_ratio())
	if start_broken:
		depleted.emit()


func is_depleted() -> bool:
	return current_health <= 0.0


func is_damaged() -> bool:
	return current_health < max_health - 0.001


func get_ratio() -> float:
	return clampf(current_health / max_health, 0.0, 1.0) if max_health > 0.0 else 0.0


func take_damage(amount: float) -> void:
	if amount <= 0.0 or is_depleted():
		return
	current_health = maxf(0.0, current_health - amount)
	damaged.emit(amount)
	health_changed.emit(current_health, max_health, get_ratio())
	if current_health <= 0.0:
		depleted.emit()


func break_instantly() -> void:
	take_damage(current_health)


func heal(amount: float) -> void:
	if amount <= 0.0 or current_health >= max_health:
		return
	var was_damaged := current_health < max_health - 0.001
	current_health = minf(max_health, current_health + amount)
	health_changed.emit(current_health, max_health, get_ratio())
	if current_health >= max_health - 0.001 and was_damaged:
		current_health = max_health
		restored_full.emit()


func restore_instantly(_optional_interactor: Variant = null) -> void:
	heal(max_health)
