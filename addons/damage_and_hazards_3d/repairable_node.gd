class_name RepairableNode
extends Node
## Ponte desacoplada (Mediator) entre um HealthComponent e um Interactable3D.
## Torna qualquer peça quebrável consertável usando tags de ferramenta (ex: &"tool_wrench", &"tool_sealant"),
## com suporte a reparo preventivo quando parcialmente danificada.

@export var health_component: HealthComponent
@export var interactable: Interactable3D
@export var required_tool_tag: StringName = &"tool_wrench"
@export var accepted_tool_tags: Array[StringName] = []
@export var allow_partial_repair: bool = true
@export var heal_amount_per_use: float = 0.0
@export var repair_hold_time: float = 2.0
@export var repair_prompt: String = "Reparar"
@export var damaged_prompt: String = "Soldar/Reforçar"
@export var show_health_percent_in_prompt: bool = true
@export var consume_tool: bool = false
@export var is_repair_enabled: bool = true


func _ready() -> void:
	if interactable != null:
		interactable.required_item_tag = required_tool_tag
		interactable.accepted_item_tags = accepted_tool_tags
		interactable.hold_duration = repair_hold_time
		interactable.action_prompt = repair_prompt
		interactable.consume_item_on_complete = consume_tool
		interactable.interaction_completed.connect(_on_repair_completed)

	if health_component != null:
		health_component.depleted.connect(_on_broken)
		health_component.restored_full.connect(_on_restored)
		health_component.health_changed.connect(_on_health_changed)

	_refresh_state()


func set_repair_enabled(enabled: bool) -> void:
	is_repair_enabled = enabled
	_refresh_state()


func _on_broken() -> void:
	_refresh_state()


func _on_restored() -> void:
	_refresh_state()


func _on_health_changed(_current: float, _maximum: float, _ratio: float) -> void:
	_refresh_state()


func _on_repair_completed(_interactor: Node) -> void:
	if health_component == null:
		return
	if heal_amount_per_use > 0.0:
		health_component.heal(heal_amount_per_use)
	else:
		health_component.restore_instantly()
	_refresh_state()


func _refresh_state() -> void:
	if interactable == null or health_component == null:
		return
	if not is_repair_enabled:
		interactable.is_enabled = false
		return

	var broken := health_component.is_depleted()
	var damaged := health_component.is_damaged()
	var should_enable := broken or (allow_partial_repair and damaged)

	if broken:
		interactable.action_prompt = repair_prompt
	elif damaged:
		var base_p := damaged_prompt if not damaged_prompt.is_empty() else repair_prompt
		var pct := int(round(health_component.get_ratio() * 100.0))
		interactable.action_prompt = ("%s (%d%%)" % [base_p, pct]) if show_health_percent_in_prompt else base_p

	interactable.is_enabled = should_enable
