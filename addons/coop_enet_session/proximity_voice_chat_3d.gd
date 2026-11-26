class_name ProximityVoiceChat3D
extends Node3D
## Componente modular de Proximity Chat (Voz 3D espacializada) para sessões co-op.
## Captura microfone via AudioEffectCapture, compacta pacotes mono PCM16 (16 kHz)
## transmitidos via RPC unreliable_ordered e reproduz em AudioStreamPlayer3D com
## atenuação espacial por distância e filtro acústico seco/subaquático.

signal voice_state_changed(is_transmitting: bool, is_open_mic: bool, voice_level: float)
signal voice_packet_received(sender_peer_id: int, sample_count: int, rms_level: float)

const GROUP_NAME := &"proximity_voice_chats"
const BUS_CAPTURE := &"VoiceMicCapture"
const BUS_SILENT_SINK := &"VoiceMicSilentSink"
const BUS_PROXIMITY := &"VoiceProximity3D"
const VOICE_MIX_RATE := 16000.0
const CHUNK_FRAMES := 320 # 20ms em 16 kHz
const MAX_PACKET_SAMPLES := 1600 # Limite seguro de 100ms por pacote RPC
const SETTINGS_PATH := "user://voice_audio_settings.cfg"

@export var enabled: bool = true
@export var ptt_mode: bool = true
@export var open_mic_enabled: bool = false
@export var voice_activation_threshold: float = 0.015
@export var voice_hangover_sec: float = 0.24
@export var mic_gain: float = 1.6
@export var noise_reduction_enabled: bool = true
@export var noise_reduction_strength: float = 0.72
@export var highpass_cutoff_hz: float = 110.0
@export var noise_gate_enabled: bool = true
@export var soft_limiter_enabled: bool = true
@export var mic_test_loopback: bool = false
@export var input_device_name: String = "Default"
@export var speaker_unit_size: float = 6.5
@export var speaker_max_distance: float = 34.0
@export var dry_filter_cutoff_hz: float = 7500.0
@export var dry_filter_db: float = -6.0
@export var wet_filter_cutoff_hz: float = 1150.0
@export var wet_filter_db: float = -18.0
@export var character: Node3D

var ptt_pressed: bool = false
var is_speaking: bool = false
var is_transmitting: bool = false
var current_voice_level: float = 0.0
var current_raw_level: float = 0.0
var current_noise_floor: float = 0.004
var last_received_rms: float = 0.0
var is_submerged_acoustics: bool = false
var submerged_override: int = -1 # -1 = auto pelo character, 0 = seco forçado, 1 = submerso forçado
var total_packets_sent: int = 0
var total_packets_received: int = 0
var total_samples_received: int = 0

var _capture_effect: AudioEffectCapture = null
var _mic_player: AudioStreamPlayer = null
var _speaker_3d: AudioStreamPlayer3D = null
var _generator: AudioStreamGenerator = null
var _playback: AudioStreamGeneratorPlayback = null
var _loopback_player: AudioStreamPlayer = null
var _loopback_playback: AudioStreamGeneratorPlayback = null

var _pending_tx_samples: PackedFloat32Array = PackedFloat32Array()
var _local_hangover_timer: float = 0.0
var _remote_hangover_timer: float = 0.0
var _last_emitted_tx: bool = false
var _last_emitted_open: bool = false
var _last_emitted_level: float = -1.0
var _hpf_prev_in: float = 0.0
var _hpf_prev_out: float = 0.0
var _rx_lpf_prev: float = 0.0
var _noise_floor_rms: float = 0.004
var _gate_gain: float = 0.0


static func ensure_audio_buses() -> Dictionary:
	# Sink mudo dedicado para evitar retorno do microfone local sem silenciar a captura
	var sink_idx := AudioServer.get_bus_index(BUS_SILENT_SINK)
	if sink_idx < 0:
		sink_idx = AudioServer.bus_count
		AudioServer.add_bus(sink_idx)
		AudioServer.set_bus_name(sink_idx, BUS_SILENT_SINK)
		AudioServer.set_bus_send(sink_idx, &"Master")
	AudioServer.set_bus_mute(sink_idx, true)

	var cap_idx := AudioServer.get_bus_index(BUS_CAPTURE)
	if cap_idx < 0:
		cap_idx = AudioServer.bus_count
		AudioServer.add_bus(cap_idx)
		AudioServer.set_bus_name(cap_idx, BUS_CAPTURE)
	AudioServer.set_bus_mute(cap_idx, false)
	AudioServer.set_bus_send(cap_idx, BUS_SILENT_SINK)

	var cap_fx: AudioEffectCapture = null
	for i in range(AudioServer.get_bus_effect_count(cap_idx)):
		var fx := AudioServer.get_bus_effect(cap_idx, i)
		if fx is AudioEffectCapture:
			cap_fx = fx as AudioEffectCapture
			break
	if cap_fx == null:
		cap_fx = AudioEffectCapture.new()
		cap_fx.buffer_length = 0.4
		AudioServer.add_bus_effect(cap_idx, cap_fx)

	var prox_idx := AudioServer.get_bus_index(BUS_PROXIMITY)
	if prox_idx < 0:
		prox_idx = AudioServer.bus_count
		AudioServer.add_bus(prox_idx)
		AudioServer.set_bus_name(prox_idx, BUS_PROXIMITY)
		AudioServer.set_bus_send(prox_idx, &"Master")

	return {
		"capture_bus_idx": cap_idx,
		"silent_sink_idx": sink_idx,
		"proximity_bus_idx": prox_idx,
		"capture_effect": cap_fx,
	}


func _ready() -> void:
	add_to_group(GROUP_NAME)
	if character == null:
		var p := get_parent()
		while p != null:
			if p is CharacterBody3D:
				character = p as Node3D
				break
			p = p.get_parent()

	var bus_info := ensure_audio_buses()
	_capture_effect = bus_info.get("capture_effect", null) as AudioEffectCapture

	_setup_spatial_speaker()
	if _is_local_authority():
		load_audio_settings()
		_setup_local_microphone()


func _is_local_authority() -> bool:
	if not multiplayer.has_multiplayer_peer() or multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	if character != null:
		return character.is_multiplayer_authority()
	return is_multiplayer_authority()


func _setup_spatial_speaker() -> void:
	_generator = AudioStreamGenerator.new()
	_generator.mix_rate = VOICE_MIX_RATE
	_generator.buffer_length = 0.28

	_speaker_3d = AudioStreamPlayer3D.new()
	_speaker_3d.name = "VoiceSpeaker3D"
	_speaker_3d.stream = _generator
	_speaker_3d.bus = BUS_PROXIMITY
	_speaker_3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_speaker_3d.unit_size = speaker_unit_size
	_speaker_3d.max_distance = speaker_max_distance
	_speaker_3d.panning_strength = 1.0
	_speaker_3d.attenuation_filter_cutoff_hz = dry_filter_cutoff_hz
	_speaker_3d.attenuation_filter_db = dry_filter_db
	add_child(_speaker_3d)
	_speaker_3d.play()
	_playback = _speaker_3d.get_stream_playback() as AudioStreamGeneratorPlayback


func _setup_local_microphone() -> void:
	# Em modo headless não inicializa AudioStreamMicrophone para evitar erro de driver Dummy
	if DisplayServer.get_name() == "headless":
		return
	var inputs := AudioServer.get_input_device_list()
	if inputs.is_empty():
		return
	if not input_device_name.is_empty() and input_device_name in inputs:
		AudioServer.input_device = input_device_name
	_mic_player = AudioStreamPlayer.new()
	_mic_player.name = "VoiceMicInput"
	_mic_player.stream = AudioStreamMicrophone.new()
	_mic_player.bus = BUS_CAPTURE
	add_child(_mic_player)
	_mic_player.play()


func get_input_devices() -> PackedStringArray:
	if DisplayServer.get_name() == "headless":
		return PackedStringArray(["Default"])
	return AudioServer.get_input_device_list()


func set_input_device(device_name: String) -> void:
	input_device_name = device_name
	if DisplayServer.get_name() == "headless":
		return
	var inputs := AudioServer.get_input_device_list()
	if device_name in inputs:
		AudioServer.input_device = device_name


func set_mic_test_loopback(active: bool) -> void:
	mic_test_loopback = active
	if not active and _loopback_player != null:
		_loopback_player.stop()


func load_audio_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	open_mic_enabled = bool(cfg.get_value("voice", "open_mic_enabled", open_mic_enabled))
	ptt_mode = not open_mic_enabled
	voice_activation_threshold = clampf(float(cfg.get_value("voice", "voice_activation_threshold", voice_activation_threshold)), 0.001, 0.25)
	voice_hangover_sec = clampf(float(cfg.get_value("voice", "voice_hangover_sec", voice_hangover_sec)), 0.05, 1.0)
	mic_gain = clampf(float(cfg.get_value("voice", "mic_gain", mic_gain)), 0.1, 5.0)
	noise_reduction_enabled = bool(cfg.get_value("voice", "noise_reduction_enabled", noise_reduction_enabled))
	noise_reduction_strength = clampf(float(cfg.get_value("voice", "noise_reduction_strength", noise_reduction_strength)), 0.0, 1.0)
	highpass_cutoff_hz = clampf(float(cfg.get_value("voice", "highpass_cutoff_hz", highpass_cutoff_hz)), 0.0, 350.0)
	noise_gate_enabled = bool(cfg.get_value("voice", "noise_gate_enabled", noise_gate_enabled))
	soft_limiter_enabled = bool(cfg.get_value("voice", "soft_limiter_enabled", soft_limiter_enabled))
	input_device_name = str(cfg.get_value("voice", "input_device_name", input_device_name))
	_emit_voice_state_if_changed()


func save_audio_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("voice", "open_mic_enabled", open_mic_enabled)
	cfg.set_value("voice", "voice_activation_threshold", voice_activation_threshold)
	cfg.set_value("voice", "voice_hangover_sec", voice_hangover_sec)
	cfg.set_value("voice", "mic_gain", mic_gain)
	cfg.set_value("voice", "noise_reduction_enabled", noise_reduction_enabled)
	cfg.set_value("voice", "noise_reduction_strength", noise_reduction_strength)
	cfg.set_value("voice", "highpass_cutoff_hz", highpass_cutoff_hz)
	cfg.set_value("voice", "noise_gate_enabled", noise_gate_enabled)
	cfg.set_value("voice", "soft_limiter_enabled", soft_limiter_enabled)
	cfg.set_value("voice", "input_device_name", input_device_name)
	cfg.save(SETTINGS_PATH)


func reset_audio_settings_to_default() -> void:
	open_mic_enabled = false
	ptt_mode = true
	voice_activation_threshold = 0.015
	voice_hangover_sec = 0.24
	mic_gain = 1.6
	noise_reduction_enabled = true
	noise_reduction_strength = 0.72
	highpass_cutoff_hz = 110.0
	noise_gate_enabled = true
	soft_limiter_enabled = true
	input_device_name = "Default"
	set_input_device(input_device_name)
	save_audio_settings()
	_emit_voice_state_if_changed()


func set_ptt_pressed(pressed: bool) -> void:
	if ptt_pressed == pressed:
		return
	ptt_pressed = pressed
	if not pressed and not open_mic_enabled:
		_local_hangover_timer = 0.0
		is_transmitting = false
		_emit_voice_state_if_changed()


func toggle_open_mic() -> bool:
	open_mic_enabled = not open_mic_enabled
	ptt_mode = not open_mic_enabled
	if not open_mic_enabled and not ptt_pressed:
		is_transmitting = false
	_emit_voice_state_if_changed()
	return open_mic_enabled


func set_open_mic(active: bool) -> void:
	open_mic_enabled = active
	ptt_mode = not active
	if not active and not ptt_pressed:
		is_transmitting = false
	_emit_voice_state_if_changed()


func get_speaker_player() -> AudioStreamPlayer3D:
	return _speaker_3d


func inject_test_voice_samples(samples: PackedFloat32Array, sample_rate: float = VOICE_MIX_RATE) -> void:
	if samples.is_empty():
		return
	var resampled := _resample_mono(samples, sample_rate, VOICE_MIX_RATE)
	var old_len := _pending_tx_samples.size()
	_pending_tx_samples.resize(old_len + resampled.size())
	for i in range(resampled.size()):
		_pending_tx_samples[old_len + i] = resampled[i]
	_flush_pending_tx_chunks()


func simulate_voice_tone(freq_hz: float = 220.0, duration_sec: float = 0.08, amplitude: float = 0.35) -> void:
	var count := maxi(CHUNK_FRAMES, int(round(duration_sec * VOICE_MIX_RATE)))
	var buf := PackedFloat32Array()
	buf.resize(count)
	for i in range(count):
		var t := float(i) / VOICE_MIX_RATE
		buf[i] = sin(TAU * freq_hz * t) * amplitude
	inject_test_voice_samples(buf, VOICE_MIX_RATE)


func compute_spatial_audibility_to(listener_pos: Vector3, listener_in_water: bool = false) -> Dictionary:
	var speaker_wet := _is_character_submerged(character)
	var underwater_pair := speaker_wet or listener_in_water
	var eff_max_dist := speaker_max_distance * 0.65 if underwater_pair else speaker_max_distance
	var eff_cutoff := wet_filter_cutoff_hz if underwater_pair else dry_filter_cutoff_hz
	var eff_db := wet_filter_db if underwater_pair else dry_filter_db
	var dist := global_position.distance_to(listener_pos)
	var audible := dist <= eff_max_dist
	var gain := 0.0
	if audible:
		gain = clampf(speaker_unit_size / maxf(dist, speaker_unit_size), 0.0, 1.0)
	return {
		"distance": dist,
		"audible": audible,
		"gain": gain,
		"submerged_acoustics": underwater_pair,
		"cutoff_hz": eff_cutoff,
		"filter_db": eff_db,
		"max_distance": eff_max_dist,
	}


func _process(delta: float) -> void:
	_update_spatial_acoustics()

	if _is_local_authority():
		_process_local_capture(delta)
	else:
		if _remote_hangover_timer > 0.0:
			_remote_hangover_timer = maxf(0.0, _remote_hangover_timer - delta)
			if _remote_hangover_timer <= 0.0:
				is_speaking = false
				current_voice_level = lerpf(current_voice_level, 0.0, clampf(delta * 12.0, 0.0, 1.0))
		else:
			current_voice_level = lerpf(current_voice_level, 0.0, clampf(delta * 12.0, 0.0, 1.0))
			if current_voice_level < 0.01:
				current_voice_level = 0.0


func _process_local_capture(delta: float) -> void:
	if _capture_effect != null and _mic_player != null and _mic_player.playing:
		var avail := _capture_effect.get_frames_available()
		if avail > 0:
			var stereo_buf := _capture_effect.get_buffer(avail)
			var mono := PackedFloat32Array()
			mono.resize(stereo_buf.size())
			for i in range(stereo_buf.size()):
				var v := stereo_buf[i]
				mono[i] = clampf((v.x + v.y) * 0.5 * mic_gain, -1.0, 1.0)
			var resampled := _resample_mono(mono, AudioServer.get_mix_rate(), VOICE_MIX_RATE)
			if not resampled.is_empty():
				var old_len := _pending_tx_samples.size()
				_pending_tx_samples.resize(old_len + resampled.size())
				for i in range(resampled.size()):
					_pending_tx_samples[old_len + i] = resampled[i]

	_flush_pending_tx_chunks()

	if _local_hangover_timer > 0.0:
		_local_hangover_timer = maxf(0.0, _local_hangover_timer - delta)
	else:
		current_voice_level = lerpf(current_voice_level, 0.0, clampf(delta * 12.0, 0.0, 1.0))

	var gate_open := _local_hangover_timer > 0.0
	var active_now := enabled and ((ptt_pressed and (not noise_gate_enabled or gate_open)) or (open_mic_enabled and gate_open))
	is_transmitting = active_now
	is_speaking = active_now and (current_voice_level > 0.012 or (ptt_pressed and not noise_gate_enabled))
	_emit_voice_state_if_changed()


func _flush_pending_tx_chunks() -> void:
	if not enabled:
		_pending_tx_samples.clear()
		return

	while _pending_tx_samples.size() >= CHUNK_FRAMES:
		var raw_chunk := _pending_tx_samples.slice(0, CHUNK_FRAMES)
		_pending_tx_samples = _pending_tx_samples.slice(CHUNK_FRAMES)
		var treated := _apply_audio_treatment(raw_chunk)
		var chunk: PackedFloat32Array = treated["samples"]
		var rms: float = treated["rms"]
		current_raw_level = clampf(rms * 2.5, 0.0, 1.0)
		current_noise_floor = _noise_floor_rms

		var above_threshold := rms >= voice_activation_threshold
		if above_threshold:
			_local_hangover_timer = voice_hangover_sec

		var gate_open := above_threshold or _local_hangover_timer > 0.0
		var ptt_allows := ptt_pressed and (not noise_gate_enabled or gate_open)
		var open_allows := open_mic_enabled and gate_open
		var wants_tx := ptt_allows or open_allows

		# Envelope suave de gate para evitar estalos ao abrir/fechar
		var target_gate := 1.0 if (wants_tx or (mic_test_loopback and gate_open)) else 0.0
		var processed_chunk := _apply_smooth_gate(chunk, target_gate)

		if mic_test_loopback and target_gate > 0.0:
			_push_loopback_samples(processed_chunk)

		if wants_tx:
			current_voice_level = clampf(rms * 2.5, 0.0, 1.0)
			is_transmitting = true
			is_speaking = true
			_send_voice_chunk(processed_chunk, rms)
		else:
			if _local_hangover_timer <= 0.0:
				current_voice_level = lerpf(current_voice_level, clampf(rms * 1.5, 0.0, 1.0), 0.35)


func _apply_audio_treatment(samples: PackedFloat32Array) -> Dictionary:
	var out := PackedFloat32Array()
	out.resize(samples.size())

	var use_hpf := highpass_cutoff_hz > 1.0
	var alpha := 0.0
	if use_hpf:
		var rc := 1.0 / (TAU * highpass_cutoff_hz)
		var dt := 1.0 / VOICE_MIX_RATE
		alpha = rc / (rc + dt)

	for i in range(samples.size()):
		var x := samples[i]
		if use_hpf:
			var y := alpha * (_hpf_prev_out + x - _hpf_prev_in)
			_hpf_prev_in = x
			_hpf_prev_out = y
			x = y
		if soft_limiter_enabled:
			var ax := absf(x)
			if ax > 0.75:
				var excess := ax - 0.75
				x = signf(x) * (0.75 + excess / (1.0 + excess * 4.0))
		out[i] = clampf(x, -1.0, 1.0)

	var rms := _compute_rms(out)
	# Rastreamento adaptativo do piso de ruído ambiente
	if rms < _noise_floor_rms:
		_noise_floor_rms = lerpf(_noise_floor_rms, rms, 0.14)
	elif rms < _noise_floor_rms * 2.0 and rms < voice_activation_threshold:
		_noise_floor_rms = lerpf(_noise_floor_rms, rms, 0.02)
	_noise_floor_rms = clampf(_noise_floor_rms, 0.0005, 0.05)

	if noise_reduction_enabled and noise_reduction_strength > 0.001:
		var speech_ref := maxf(_noise_floor_rms * 2.4, voice_activation_threshold * 0.85)
		if rms < speech_ref:
			var ratio := clampf(rms / maxf(speech_ref, 0.0001), 0.0, 1.0)
			var quiet_factor := 1.0 - ratio * ratio
			var atten := lerpf(1.0, 1.0 - noise_reduction_strength * 0.92, quiet_factor)
			for i in range(out.size()):
				out[i] *= atten
			rms *= atten

	return {"samples": out, "rms": rms}


func _apply_smooth_gate(samples: PackedFloat32Array, target_gate: float) -> PackedFloat32Array:
	if is_equal_approx(_gate_gain, target_gate):
		if target_gate <= 0.0:
			var silenced := PackedFloat32Array()
			silenced.resize(samples.size())
			return silenced
		return samples
	var out := PackedFloat32Array()
	out.resize(samples.size())
	var step := (target_gate - _gate_gain) / float(maxi(1, samples.size()))
	for i in range(samples.size()):
		_gate_gain += step
		out[i] = samples[i] * clampf(_gate_gain, 0.0, 1.0)
	_gate_gain = target_gate
	return out


func _push_loopback_samples(samples: PackedFloat32Array) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _loopback_player == null:
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = VOICE_MIX_RATE
		gen.buffer_length = 0.25
		_loopback_player = AudioStreamPlayer.new()
		_loopback_player.name = "VoiceMicLoopback"
		_loopback_player.stream = gen
		_loopback_player.bus = &"Master"
		add_child(_loopback_player)
		_loopback_player.play()
		_loopback_playback = _loopback_player.get_stream_playback() as AudioStreamGeneratorPlayback
	elif not _loopback_player.playing:
		_loopback_player.play()
		_loopback_playback = _loopback_player.get_stream_playback() as AudioStreamGeneratorPlayback

	if _loopback_playback == null:
		return
	var avail := _loopback_playback.get_frames_available()
	if avail <= 0:
		return
	var count := mini(samples.size(), avail)
	var frames := PackedVector2Array()
	frames.resize(count)
	for i in range(count):
		var s := samples[i]
		frames[i] = Vector2(s, s)
	_loopback_playback.push_buffer(frames)


func _send_voice_chunk(chunk: PackedFloat32Array, rms: float) -> void:
	var pcm := encode_pcm16(chunk)
	total_packets_sent += 1
	if _can_send_remote_rpc():
		_rpc_receive_voice_packet.rpc(pcm, rms)


func _can_send_remote_rpc() -> bool:
	if not is_inside_tree():
		return false
	if not multiplayer.has_multiplayer_peer():
		return false
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return false
	return not multiplayer.get_peers().is_empty()


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_receive_voice_packet(pcm16_bytes: PackedByteArray, rms_level: float) -> void:
	if not enabled or pcm16_bytes.is_empty():
		return
	var sender := multiplayer.get_remote_sender_id()
	var expected_auth := character.get_multiplayer_authority() if character != null else get_multiplayer_authority()
	if sender != 0 and sender != expected_auth:
		return

	var samples := decode_pcm16(pcm16_bytes)
	if samples.is_empty():
		return
	if samples.size() > MAX_PACKET_SAMPLES:
		samples = samples.slice(0, MAX_PACKET_SAMPLES)

	total_packets_received += 1
	total_samples_received += samples.size()
	last_received_rms = rms_level
	current_voice_level = clampf(rms_level * 2.5, 0.0, 1.0)
	is_speaking = true
	_remote_hangover_timer = 0.26

	_push_samples_to_speaker(samples)
	voice_packet_received.emit(sender, samples.size(), rms_level)


func _push_samples_to_speaker(samples: PackedFloat32Array) -> void:
	if _speaker_3d == null:
		return
	if not _speaker_3d.playing:
		_speaker_3d.play()
	if _playback == null:
		_playback = _speaker_3d.get_stream_playback() as AudioStreamGeneratorPlayback
	if _playback == null:
		return

	var avail := _playback.get_frames_available()
	if avail <= 0:
		return
	var count := mini(samples.size(), avail)
	var frames := PackedVector2Array()
	frames.resize(count)
	var use_wet_lpf := is_submerged_acoustics and wet_filter_cutoff_hz > 10.0
	var lpf_alpha := 1.0
	if use_wet_lpf:
		var dt := 1.0 / VOICE_MIX_RATE
		var rc := 1.0 / (TAU * wet_filter_cutoff_hz)
		lpf_alpha = dt / (rc + dt)
	for i in range(count):
		var s := samples[i]
		if use_wet_lpf:
			_rx_lpf_prev += lpf_alpha * (s - _rx_lpf_prev)
			s = _rx_lpf_prev
		frames[i] = Vector2(s, s)
	_playback.push_buffer(frames)


func _update_spatial_acoustics() -> void:
	var speaker_wet := _is_character_submerged(character)
	var listener_wet := false
	var listener_node := _find_local_listener()
	if listener_node != null and listener_node != self:
		listener_wet = _is_character_submerged(listener_node.character)

	var submerged := speaker_wet or listener_wet
	is_submerged_acoustics = submerged
	if _speaker_3d != null:
		_speaker_3d.attenuation_filter_cutoff_hz = wet_filter_cutoff_hz if submerged else dry_filter_cutoff_hz
		_speaker_3d.attenuation_filter_db = wet_filter_db if submerged else dry_filter_db
		_speaker_3d.max_distance = speaker_max_distance * 0.65 if submerged else speaker_max_distance


func _find_local_listener() -> ProximityVoiceChat3D:
	if not is_inside_tree():
		return null
	for node in get_tree().get_nodes_in_group(GROUP_NAME):
		var vc := node as ProximityVoiceChat3D
		if vc != null and vc._is_local_authority():
			return vc
	return null


func _is_character_submerged(target_char: Node) -> bool:
	if target_char == character:
		if submerged_override == 1:
			return true
		elif submerged_override == 0:
			return false
	if target_char == null:
		return false
	if &"current_locomotion_mode" in target_char:
		return target_char.get(&"current_locomotion_mode") != &"walk"
	if target_char.has_method(&"is_submerged"):
		return bool(target_char.call(&"is_submerged"))
	return false


func _emit_voice_state_if_changed() -> void:
	if (
		is_transmitting != _last_emitted_tx
		or open_mic_enabled != _last_emitted_open
		or absf(current_voice_level - _last_emitted_level) >= 0.08
	):
		_last_emitted_tx = is_transmitting
		_last_emitted_open = open_mic_enabled
		_last_emitted_level = current_voice_level
		voice_state_changed.emit(is_transmitting, open_mic_enabled, current_voice_level)


static func encode_pcm16(samples: PackedFloat32Array) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in range(samples.size()):
		var s := clampf(samples[i], -1.0, 1.0)
		var q := clampi(int(round(s * 32767.0)), -32768, 32767)
		bytes.encode_s16(i * 2, q)
	return bytes


static func decode_pcm16(bytes: PackedByteArray) -> PackedFloat32Array:
	var count := int(bytes.size() / 2)
	var out := PackedFloat32Array()
	out.resize(count)
	for i in range(count):
		var q := bytes.decode_s16(i * 2)
		out[i] = clampf(float(q) / 32767.0, -1.0, 1.0)
	return out


static func _compute_rms(samples: PackedFloat32Array) -> float:
	if samples.is_empty():
		return 0.0
	var sum_sq := 0.0
	for s in samples:
		sum_sq += s * s
	return sqrt(sum_sq / float(samples.size()))


static func _resample_mono(samples: PackedFloat32Array, from_rate: float, to_rate: float) -> PackedFloat32Array:
	if samples.is_empty() or is_equal_approx(from_rate, to_rate) or from_rate <= 1.0:
		return samples
	var ratio := from_rate / to_rate
	var out_count := maxi(1, int(floor(float(samples.size()) / ratio)))
	var out := PackedFloat32Array()
	out.resize(out_count)
	var max_src := samples.size() - 1
	for i in range(out_count):
		var src_pos := float(i) * ratio
		var idx0 := mini(int(floor(src_pos)), max_src)
		var idx1 := mini(idx0 + 1, max_src)
		var frac := src_pos - float(idx0)
		out[i] = lerpf(samples[idx0], samples[idx1], frac)
	return out
