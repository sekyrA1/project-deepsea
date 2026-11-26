class_name SpatialSoundEmitter3D
extends AudioStreamPlayer3D
## Emissor de áudio 3D espacial modular que utiliza ProceduralSoundLibrary por padrão
## e aceita qualquer AudioStream externo (custom_stream). Ideal para acoplar a sinais via editor.

@export var preset_id: StringName = &"metal_clank"
@export var custom_stream: AudioStream
@export var loop_preset: bool = false
@export var autoplay_on_ready: bool = false
@export var base_volume_db: float = -4.0
@export var base_pitch_scale: float = 1.0
@export var min_pitch_for_modulation: float = 0.72
@export var max_pitch_for_modulation: float = 1.48


static var _active_count: int = 0


func _ready() -> void:
	_active_count += 1
	if stream == null:
		stream = custom_stream if custom_stream != null else ProceduralSoundLibrary.get_stream(preset_id, loop_preset)
	volume_db = base_volume_db
	pitch_scale = base_pitch_scale
	if max_distance <= 0.01:
		max_distance = 22.0
	if autoplay_on_ready and not playing:
		play()


func _exit_tree() -> void:
	stop()
	stream = null
	_active_count = maxi(0, _active_count - 1)
	if _active_count == 0:
		ProceduralSoundLibrary.clear_cache()


func play_sfx() -> void:
	if custom_stream == null and not loop_preset:
		stream = ProceduralSoundLibrary.get_random_stream(preset_id, false)
	if stream == null:
		return
	pitch_scale = base_pitch_scale * randf_range(0.94, 1.06)
	play()


func play_sfx_arg(_arg1: Variant = null, _arg2: Variant = null) -> void:
	play_sfx()


func start_loop() -> void:
	if custom_stream == null and not loop_preset:
		loop_preset = true
		stream = ProceduralSoundLibrary.get_stream(preset_id, true)
	if stream == null:
		return
	if not playing:
		play()


func stop_loop() -> void:
	if playing:
		stop()


func set_loop_active(active: bool) -> void:
	if active:
		start_loop()
	else:
		stop_loop()


func set_modulated_intensity(ratio: float) -> void:
	var r := clampf(ratio, 0.0, 1.0)
	pitch_scale = lerpf(min_pitch_for_modulation, max_pitch_for_modulation, r)
	volume_db = lerpf(base_volume_db - 10.0, base_volume_db + 2.0, r)
	if r > 0.04 and not playing:
		play()
	elif r <= 0.01 and not autoplay_on_ready and playing:
		stop()
