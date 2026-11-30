class_name WeaponVisualAnimator3D
extends Node
## Controlador modular de animações visuais para armas 3D (.glb) acopladas ao ModularWeapon3D.
## Dispara automaticamente clipes de AnimationPlayer (tiro, recarga, bomba) e atualiza
## indicadores diegéticos de munição (ex: nível de água 3D no reservatório da Pistola d'Água).

@export var weapon: ModularWeapon3D
@export var model_root: Node3D
@export var fire_animation: StringName = &"Fire_Shot"
@export var empty_animation: StringName = &""
@export var idle_animation: StringName = &""

@export_group("Indicador Diegético de Munição / Líquido")
@export var ammo_scale_node_name: StringName = &""
@export var ammo_min_scale_y: float = 0.10
@export var ammo_max_scale_y: float = 1.00
@export var ammo_lerp_speed: float = 10.0

@export_group("Efeitos Secundários de Recarga / Bomba")
@export var refill_animation: StringName = &""
@export var pump_animation: StringName = &""

var _anim_player: AnimationPlayer = null
var _ammo_scale_node: Node3D = null
var _target_ammo_ratio: float = 1.0
var _current_ammo_ratio: float = 1.0
var _last_ammo_value: int = -1
var _was_empty: bool = false


func _ready() -> void:
	process_priority = 10

	if weapon == null and get_parent() != null:
		weapon = get_parent().get_node_or_null("ModularWeapon3D") as ModularWeapon3D
	if model_root == null and get_parent() != null:
		model_root = get_parent().get_node_or_null("Model") as Node3D
		if model_root == null:
			model_root = get_parent().get_node_or_null("LowPolyModel") as Node3D

	if model_root != null:
		_anim_player = _find_animation_player(model_root)
		if ammo_scale_node_name != &"":
			_ammo_scale_node = model_root.find_child(String(ammo_scale_node_name), true, false) as Node3D

	if weapon != null:
		if not weapon.fired.is_connected(_on_weapon_fired):
			weapon.fired.connect(_on_weapon_fired)
		if not weapon.ammo_changed.is_connected(_on_ammo_changed):
			weapon.ammo_changed.connect(_on_ammo_changed)
		if weapon.has_signal(&"reload_started") and not weapon.reload_started.is_connected(_on_reload_started):
			weapon.reload_started.connect(_on_reload_started)
		_target_ammo_ratio = weapon.get_ammo_ratio()
		_current_ammo_ratio = _target_ammo_ratio
		_last_ammo_value = weapon.get_current_ammo()

	if _anim_player != null and idle_animation != &"" and _anim_player.has_animation(idle_animation):
		_anim_player.play(idle_animation)

	_apply_ammo_scale_immediate()


func _process(delta: float) -> void:
	if _ammo_scale_node == null:
		return
	_current_ammo_ratio = lerpf(_current_ammo_ratio, _target_ammo_ratio, clampf(delta * ammo_lerp_speed, 0.0, 1.0))
	var s := _ammo_scale_node.scale
	s.y = lerpf(ammo_min_scale_y, ammo_max_scale_y, _current_ammo_ratio)
	_ammo_scale_node.scale = s


func _on_weapon_fired(_weapon_def: WeaponDefinition, _holder: Node3D) -> void:
	if _anim_player == null:
		return
	if fire_animation != &"" and _anim_player.has_animation(fire_animation):
		_anim_player.stop()
		_anim_player.play(fire_animation)


func _on_reload_started(_duration_sec: float) -> void:
	if _anim_player == null:
		return
	if pump_animation != &"" and _anim_player.has_animation(pump_animation):
		_anim_player.stop()
		_anim_player.play(pump_animation)
	elif refill_animation != &"" and _anim_player.has_animation(refill_animation):
		_anim_player.stop()
		_anim_player.play(refill_animation)


func _on_ammo_changed(current: int, maximum: int) -> void:
	if maximum <= 0:
		_target_ammo_ratio = 1.0
		return
	_target_ammo_ratio = clampf(float(current) / float(maximum), 0.0, 1.0)
	if _last_ammo_value >= 0 and current > _last_ammo_value:
		if _was_empty and refill_animation != &"" and _anim_player != null and _anim_player.has_animation(refill_animation):
			_anim_player.play(refill_animation)
		elif current >= maximum and pump_animation != &"" and _anim_player != null and _anim_player.has_animation(pump_animation):
			_anim_player.play(pump_animation)
	_was_empty = (current <= 0)
	_last_ammo_value = current


func play_clip(clip_name: StringName, restart: bool = true) -> void:
	if _anim_player == null or not _anim_player.has_animation(clip_name):
		return
	if restart:
		_anim_player.stop()
	_anim_player.play(clip_name)


func _apply_ammo_scale_immediate() -> void:
	if _ammo_scale_node == null:
		return
	var s := _ammo_scale_node.scale
	s.y = lerpf(ammo_min_scale_y, ammo_max_scale_y, _current_ammo_ratio)
	_ammo_scale_node.scale = s


func _find_animation_player(root_node: Node) -> AnimationPlayer:
	if root_node is AnimationPlayer:
		return root_node as AnimationPlayer
	var found := root_node.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if found != null:
		return found
	for child in root_node.get_children():
		var res := _find_animation_player(child)
		if res != null:
			return res
	return null
