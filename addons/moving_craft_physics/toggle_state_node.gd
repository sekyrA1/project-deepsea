class_name ToggleStateNode
extends Node
## Micro-componente de estado booleano (Aberto/Fechado, Ligado/Desligado).
## Conecta-se a um Interactable3D para alternar portas, escotilhas, luzes ou bombas.

signal toggled(is_active: bool)
signal activated()
signal deactivated()

@export var interactable: Interactable3D
@export var start_active: bool = false
@export var prompt_when_inactive: String = "Abrir"
@export var prompt_when_active: String = "Fechar"

var is_active: bool = false


func _ready() -> void:
	is_active = start_active
	_sync_prompt()
	if interactable != null:
		interactable.interaction_completed.connect(_on_interacted)


func toggle() -> void:
	set_state(not is_active)


func set_state(active: bool) -> void:
	if is_active == active:
		return
	is_active = active
	_sync_prompt()
	toggled.emit(is_active)
	if is_active:
		activated.emit()
	else:
		deactivated.emit()


func _on_interacted(_interactor: Node) -> void:
	toggle()


func _sync_prompt() -> void:
	if interactable != null:
		interactable.action_prompt = prompt_when_active if is_active else prompt_when_inactive
