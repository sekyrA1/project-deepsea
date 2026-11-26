class_name StateVisualSwitcher3D
extends Node
## Alternador visual/áudio sem código para estados Intacto vs. Danificado vs. Quebrado.
## Pode se conectar automaticamente a um HealthComponent ou ser controlado por sinais.

@export var health_component: HealthComponent
@export var active_when_broken_meshes: Array[Node3D] = []
@export var active_when_damaged_meshes: Array[Node3D] = []
@export var active_when_intact_meshes: Array[Node3D] = []
@export var broken_particles: Array[GPUParticles3D] = []
@export var damaged_particles: Array[GPUParticles3D] = []
@export var intact_particles: Array[GPUParticles3D] = []
@export var broken_lights: Array[Light3D] = []
@export var broken_audio_players: Array[AudioStreamPlayer3D] = []
@export var intact_audio_players: Array[AudioStreamPlayer3D] = []


func _ready() -> void:
	if health_component != null:
		health_component.depleted.connect(activate_broken_visuals)
		health_component.restored_full.connect(activate_intact_visuals)
		health_component.health_changed.connect(_on_health_changed)
		_apply_health_ratio(health_component.get_ratio())


func activate_broken_visuals() -> void:
	_apply_health_ratio(0.0)


func activate_intact_visuals() -> void:
	_apply_health_ratio(1.0)


func set_broken_visuals(is_broken: bool) -> void:
	for node in active_when_broken_meshes:
		if is_instance_valid(node):
			node.visible = is_broken
	for node in active_when_intact_meshes:
		if is_instance_valid(node):
			node.visible = not is_broken
	for p in broken_particles:
		if is_instance_valid(p):
			p.emitting = is_broken
	for p in intact_particles:
		if is_instance_valid(p):
			p.emitting = not is_broken
	for l in broken_lights:
		if is_instance_valid(l):
			l.visible = is_broken
	for audio in broken_audio_players:
		if is_instance_valid(audio):
			if is_broken and not audio.playing:
				audio.play()
			elif not is_broken and audio.playing:
				audio.stop()
	for audio in intact_audio_players:
		if is_instance_valid(audio):
			if not is_broken and not audio.playing:
				audio.play()
			elif is_broken and audio.playing:
				audio.stop()


func _on_health_changed(_current: float, _maximum: float, ratio: float) -> void:
	_apply_health_ratio(ratio)


func _apply_health_ratio(ratio: float) -> void:
	if ratio <= 0.001:
		set_broken_visuals(true)
		_set_damaged_visuals(false)
	elif ratio < 0.999 and not active_when_damaged_meshes.is_empty():
		for node in active_when_intact_meshes:
			if is_instance_valid(node):
				node.visible = false
		for node in active_when_broken_meshes:
			if is_instance_valid(node):
				node.visible = false
		for p in broken_particles:
			if is_instance_valid(p):
				p.emitting = false
		for l in broken_lights:
			if is_instance_valid(l):
				l.visible = false
		for audio in broken_audio_players:
			if is_instance_valid(audio) and audio.playing:
				audio.stop()
		_set_damaged_visuals(true)
	else:
		set_broken_visuals(false)
		_set_damaged_visuals(false)


func _set_damaged_visuals(is_damaged: bool) -> void:
	for node in active_when_damaged_meshes:
		if is_instance_valid(node):
			node.visible = is_damaged
	for p in damaged_particles:
		if is_instance_valid(p):
			p.emitting = is_damaged
