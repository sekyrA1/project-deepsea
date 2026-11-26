class_name ProceduralSoundLibrary
extends RefCounted
## Gerador procedural em memória de efeitos sonoros WAV (PCM 16-bit, 22050 Hz) para áudio 3D imediato,
## reutilizável sem dependências externas. Pode ser sobrescrito por arquivos .wav/.ogg via custom_stream.

const SAMPLE_RATE := 22050

const PRESET_FILES: Dictionary = {
	&"steam_hiss": ["res://assets/audio/sfx/steam_hiss_loop.wav"],
	&"steam_vent": ["res://assets/audio/sfx/steam_vent_blast.wav"],
	&"boiler_fire": ["res://assets/audio/sfx/boiler_fire_loop.wav"],
	&"boiler_alarm": ["res://assets/audio/sfx/boiler_alarm_whistle.wav"],
	&"burn_sizzle": ["res://assets/audio/sfx/burn_sizzle.wav"],
	&"furnace_whoosh": [
		"res://assets/audio/sfx/furnace_whoosh.wav",
		"res://assets/audio/sfx/thruster_fire_000.ogg",
		"res://assets/audio/sfx/thruster_fire_001.ogg",
	],
	&"engine_hum": [
		"res://assets/audio/sfx/space_engine_low_000.ogg",
		"res://assets/audio/sfx/space_engine_low_001.ogg",
	],
	&"spark_crackle": ["res://assets/audio/sfx/spark_crackle_loop.wav"],
	&"water_bubbles": ["res://assets/audio/sfx/water_bubbles_loop.wav"],
	&"explosion_boom": [
		"res://assets/audio/sfx/explosion_crunch_000.ogg",
		"res://assets/audio/sfx/explosion_crunch_001.ogg",
		"res://assets/audio/sfx/low_frequency_explosion_000.ogg",
	],
	&"metal_clank": [
		"res://assets/audio/sfx/impact_metal_heavy_000.ogg",
		"res://assets/audio/sfx/impact_metal_heavy_001.ogg",
		"res://assets/audio/sfx/impact_metal_heavy_002.ogg",
		"res://assets/audio/sfx/impact_plate_heavy_000.ogg",
	],
	&"hatch_heavy": [
		"res://assets/audio/sfx/door_open_000.ogg",
		"res://assets/audio/sfx/door_close_000.ogg",
		"res://assets/audio/sfx/door_close_1.ogg",
	],
	&"lever_clunk": [
		"res://assets/audio/sfx/metal_latch.ogg",
		"res://assets/audio/sfx/metal_click.ogg",
	],
	&"fuse_snap": [
		"res://assets/audio/sfx/metal_click.ogg",
		"res://assets/audio/sfx/laser_small_000.ogg",
	],
	&"valve_turn": [
		"res://assets/audio/sfx/valve_turn_squeak.wav",
		"res://assets/audio/sfx/creak_1.ogg",
		"res://assets/audio/sfx/creak_2.ogg",
	],
	&"pump_stroke": ["res://assets/audio/sfx/pump_stroke_hydraulic.wav"],
	&"water_squirt": [
		"res://assets/audio/sfx/water_squirt.wav",
		"res://assets/audio/sfx/slime_000.ogg",
	],
	&"stapler_clack": [
		"res://assets/audio/sfx/stapler_clack.wav",
		"res://assets/audio/sfx/impact_metal_medium_000.ogg",
	],
	&"carrot_whistle": ["res://assets/audio/sfx/carrot_whistle.wav"],
	&"plunger_pop": ["res://assets/audio/sfx/plunger_pop.wav"],
	&"pan_clang": [
		"res://assets/audio/sfx/metal_pot_1.ogg",
		"res://assets/audio/sfx/metal_pot_2.ogg",
		"res://assets/audio/sfx/impact_tin_medium_000.ogg",
	],
	&"weapon_empty": ["res://assets/audio/sfx/metal_click.ogg"],
	&"creature_chirp": ["res://assets/audio/sfx/creature_chirp.wav"],
	&"creature_bonk": [
		"res://assets/audio/sfx/creature_bonk.wav",
		"res://assets/audio/sfx/impact_punch_heavy_000.ogg",
		"res://assets/audio/sfx/impact_punch_heavy_001.ogg",
	],
	&"creature_pop": [
		"res://assets/audio/sfx/creature_pop.wav",
		"res://assets/audio/sfx/slime_001.ogg",
	],
	&"sonar_ping": ["res://assets/audio/sfx/sonar_ping_abyssal.wav"],
	&"coin_deposit": [
		"res://assets/audio/sfx/handle_coins.ogg",
		"res://assets/audio/sfx/handle_coins_2.ogg",
	],
}

static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


static func get_stream(preset_id: StringName, looping: bool = false, variant_index: int = 0) -> AudioStream:
	var files: Variant = PRESET_FILES.get(preset_id, null)
	if files is Array and not (files as Array).is_empty():
		var arr := files as Array
		var idx := posmod(variant_index, arr.size())
		var path := str(arr[idx])
		var file_stream := _load_file_stream(path, looping)
		if file_stream != null:
			return file_stream

	var key := "%s_%s" % [String(preset_id), "loop" if looping else "once"]
	if _cache.has(key):
		return _cache[key] as AudioStream

	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false

	var samples := _synthesize_preset(preset_id)
	var byte_buf := PackedByteArray()
	byte_buf.resize(samples.size() * 2)
	for i in range(samples.size()):
		var s := clampi(int(samples[i] * 32767.0), -32767, 32767)
		byte_buf.encode_s16(i * 2, s)

	stream.data = byte_buf
	if looping:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = samples.size()
	else:
		stream.loop_mode = AudioStreamWAV.LOOP_DISABLED

	_cache[key] = stream
	return stream


static func get_random_stream(preset_id: StringName, looping: bool = false) -> AudioStream:
	var files: Variant = PRESET_FILES.get(preset_id, null)
	if files is Array and (files as Array).size() > 1:
		var idx := randi() % (files as Array).size()
		return get_stream(preset_id, looping, idx)
	return get_stream(preset_id, looping, 0)


static func _load_file_stream(path: String, looping: bool) -> AudioStream:
	var key := "file:%s:%s" % [path, "loop" if looping else "once"]
	if _cache.has(key):
		return _cache[key] as AudioStream
	if not ResourceLoader.exists(path):
		return null
	var res := ResourceLoader.load(path)
	if not (res is AudioStream):
		return null
	var dup := (res as AudioStream).duplicate() as AudioStream
	if dup is AudioStreamOggVorbis:
		(dup as AudioStreamOggVorbis).loop = looping
	elif dup is AudioStreamWAV:
		var wav := dup as AudioStreamWAV
		if looping:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = maxi(1, int(round(wav.get_length() * float(wav.mix_rate))))
		else:
			wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	_cache[key] = dup
	return dup


static func _synthesize_preset(preset_id: StringName) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(preset_id))

	match preset_id:
		&"steam_hiss":
			var n := SAMPLE_RATE * 1
			var out := PackedFloat32Array()
			out.resize(n)
			var prev := 0.0
			for i in range(n):
				var white := rng.randf_range(-1.0, 1.0)
				# Filtro passa-alta simples para chiado de vapor + modulação suave
				var hp := white - prev * 0.72
				prev = white
				var t := float(i) / float(SAMPLE_RATE)
				var mod := 0.85 + 0.15 * sin(TAU * 4.0 * t)
				out[i] = clampf(hp * 0.28 * mod, -1.0, 1.0)
			return out

		&"spark_crackle":
			var n := int(SAMPLE_RATE * 1.2)
			var out := PackedFloat32Array()
			out.resize(n)
			var burst := 0.0
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				if rng.randf() < 0.012:
					burst = rng.randf_range(0.5, 1.0)
				burst *= 0.92
				var hum := sin(TAU * 120.0 * t) * 0.08
				var snap := rng.randf_range(-1.0, 1.0) * burst * 0.65
				out[i] = clampf(hum + snap, -1.0, 1.0)
			return out

		&"water_bubbles":
			var n := int(SAMPLE_RATE * 1.2)
			var out := PackedFloat32Array()
			out.resize(n)
			var lp := 0.0
			var bubble_phase := 0.0
			var bubble_freq := 320.0
			var bubble_amp := 0.0
			for i in range(n):
				if rng.randf() < 0.0045:
					bubble_freq = rng.randf_range(260.0, 520.0)
					bubble_amp = 0.45
				bubble_freq += 180.0 / float(SAMPLE_RATE) * 18.0
				bubble_phase += TAU * bubble_freq / float(SAMPLE_RATE)
				bubble_amp *= 0.9965
				lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.05)
				out[i] = clampf(lp * 0.22 + sin(bubble_phase) * bubble_amp * 0.35, -1.0, 1.0)
			return out

		&"engine_hum":
			var n := SAMPLE_RATE # exato 1s = múltiplo perfeito de 55Hz e 110Hz para loop contínuo
			var out := PackedFloat32Array()
			out.resize(n)
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var fundamental := sin(TAU * 55.0 * t) * 0.32
				var harmonic := sin(TAU * 110.0 * t) * 0.16
				var rattle := sin(TAU * 165.0 * t) * 0.06
				var pulse := 0.8 + 0.2 * sin(TAU * 6.0 * t)
				out[i] = clampf((fundamental + harmonic + rattle) * pulse, -1.0, 1.0)
			return out

		&"explosion_boom":
			var n := int(SAMPLE_RATE * 0.95)
			var out := PackedFloat32Array()
			out.resize(n)
			var lp := 0.0
			var phase := 0.0
			for i in range(n):
				var t := float(i) / float(n)
				var env := exp(-t * 4.5)
				var freq := lerpf(92.0, 26.0, clampf(t * 2.2, 0.0, 1.0))
				phase += TAU * freq / float(SAMPLE_RATE)
				lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.12)
				out[i] = clampf((sin(phase) * 0.65 + lp * 0.6) * env, -1.0, 1.0)
			return out

		&"metal_clank":
			var n := int(SAMPLE_RATE * 0.45)
			var out := PackedFloat32Array()
			out.resize(n)
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var env := exp(-t * 11.0)
				var ring := sin(TAU * 185.0 * t) * 0.45 + sin(TAU * 317.0 * t) * 0.3 + sin(TAU * 523.0 * t) * 0.18
				var hit := rng.randf_range(-1.0, 1.0) * exp(-t * 45.0) * 0.5
				out[i] = clampf(ring * env + hit, -1.0, 1.0)
			return out

		&"hatch_heavy":
			var n := int(SAMPLE_RATE * 0.4)
			var out := PackedFloat32Array()
			out.resize(n)
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var env := exp(-t * 9.0)
				var thud := sin(TAU * 105.0 * t) * 0.55 + sin(TAU * 238.0 * t) * 0.25
				var scrape := rng.randf_range(-1.0, 1.0) * exp(-t * 20.0) * 0.25
				out[i] = clampf((thud * env) + scrape, -1.0, 1.0)
			return out

		&"valve_turn":
			var n := int(SAMPLE_RATE * 0.28)
			var out := PackedFloat32Array()
			out.resize(n)
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var env := sin(PI * clampf(t / 0.28, 0.0, 1.0))
				var squeak := sin(TAU * lerpf(620.0, 480.0, t / 0.28) * t) * 0.22
				var ratchet := sin(TAU * 28.0 * t) * rng.randf_range(-0.3, 0.3)
				out[i] = clampf((squeak + ratchet) * env, -1.0, 1.0)
			return out

		&"pump_stroke":
			var n := int(SAMPLE_RATE * 0.35)
			var out := PackedFloat32Array()
			out.resize(n)
			var lp := 0.0
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var env := sin(PI * clampf(t / 0.35, 0.0, 1.0))
				lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.14)
				var clunk := sin(TAU * 140.0 * t) * exp(-t * 18.0) * 0.45
				out[i] = clampf((lp * 0.42 * env) + clunk, -1.0, 1.0)
			return out

		&"furnace_whoosh":
			var n := int(SAMPLE_RATE * 0.55)
			var out := PackedFloat32Array()
			out.resize(n)
			var lp := 0.0
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var env := sin(PI * clampf(t / 0.55, 0.0, 1.0))
				lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.18)
				var roar := sin(TAU * 85.0 * t) * 0.22
				out[i] = clampf((lp * 0.55 + roar) * env, -1.0, 1.0)
			return out

		&"water_squirt":
			var n := int(SAMPLE_RATE * 0.26)
			var out := PackedFloat32Array()
			out.resize(n)
			var lp := 0.0
			var phase := 0.0
			for i in range(n):
				var u := float(i) / float(n)
				var env := sin(PI * clampf(u * 1.1, 0.0, 1.0)) * exp(-u * 2.2)
				var freq := lerpf(640.0, 260.0, u) + sin(TAU * 28.0 * float(i) / float(SAMPLE_RATE)) * 45.0
				phase += TAU * freq / float(SAMPLE_RATE)
				lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.24)
				out[i] = clampf((lp * 0.58 + sin(phase) * 0.34) * env, -1.0, 1.0)
			return out

		&"stapler_clack":
			var n := int(SAMPLE_RATE * 0.18)
			var out := PackedFloat32Array()
			out.resize(n)
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var env_hit := exp(-t * 38.0)
				var env_spring := exp(-t * 14.0)
				var snap := rng.randf_range(-1.0, 1.0) * env_hit * 0.72
				var spring := (sin(TAU * 420.0 * t) * 0.42 + sin(TAU * 890.0 * t) * 0.26) * env_spring
				out[i] = clampf(snap + spring, -1.0, 1.0)
			return out

		&"carrot_whistle":
			var n := int(SAMPLE_RATE * 0.32)
			var out := PackedFloat32Array()
			out.resize(n)
			var phase := 0.0
			for i in range(n):
				var u := float(i) / float(n)
				var env := sin(PI * clampf(u, 0.0, 1.0))
				var freq := lerpf(540.0, 980.0, clampf(u * 1.6, 0.0, 1.0)) if u < 0.55 else lerpf(980.0, 380.0, (u - 0.55) / 0.45)
				phase += TAU * freq / float(SAMPLE_RATE)
				var pop := rng.randf_range(-0.35, 0.35) * exp(-u * 14.0)
				out[i] = clampf(sin(phase) * 0.48 * env + pop, -1.0, 1.0)
			return out

		&"plunger_pop":
			var n := int(SAMPLE_RATE * 0.24)
			var out := PackedFloat32Array()
			out.resize(n)
			var phase := 0.0
			for i in range(n):
				var u := float(i) / float(n)
				var env := exp(-u * 8.5) * sin(PI * clampf(u * 2.4, 0.0, 1.0))
				var freq := lerpf(150.0, 560.0, pow(u, 0.65))
				phase += TAU * freq / float(SAMPLE_RATE)
				var squelch := rng.randf_range(-0.2, 0.2) * exp(-u * 16.0)
				out[i] = clampf(sin(phase) * 0.68 * env + squelch, -1.0, 1.0)
			return out

		&"pan_clang":
			var n := int(SAMPLE_RATE * 0.52)
			var out := PackedFloat32Array()
			out.resize(n)
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var env := exp(-t * 8.0)
				var bell := sin(TAU * 412.0 * t) * 0.46 + sin(TAU * 786.0 * t) * 0.34 + sin(TAU * 1190.0 * t) * 0.22
				var impact := rng.randf_range(-1.0, 1.0) * exp(-t * 52.0) * 0.65
				out[i] = clampf(bell * env + impact, -1.0, 1.0)
			return out

		&"weapon_empty":
			var n := int(SAMPLE_RATE * 0.1)
			var out := PackedFloat32Array()
			out.resize(n)
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var click := sin(TAU * 920.0 * t) * exp(-t * 55.0) * 0.42
				out[i] = clampf(click, -1.0, 1.0)
			return out

		&"creature_chirp":
			var n := int(SAMPLE_RATE * 0.24)
			var out := PackedFloat32Array()
			out.resize(n)
			var phase := 0.0
			for i in range(n):
				var u := float(i) / float(n)
				var env := sin(PI * u) * exp(-u * 2.5)
				var freq := lerpf(320.0, 880.0, sin(PI * clampf(u * 1.4, 0.0, 1.0)))
				phase += TAU * freq / float(SAMPLE_RATE)
				out[i] = clampf(sin(phase) * 0.52 * env, -1.0, 1.0)
			return out

		&"creature_bonk":
			var n := int(SAMPLE_RATE * 0.22)
			var out := PackedFloat32Array()
			out.resize(n)
			var phase := 0.0
			for i in range(n):
				var u := float(i) / float(n)
				var env := exp(-u * 11.0)
				var freq := lerpf(260.0, 95.0, u)
				phase += TAU * freq / float(SAMPLE_RATE)
				var squish := sin(phase) * 0.65 + rng.randf_range(-0.22, 0.22) * exp(-u * 18.0)
				out[i] = clampf(squish * env, -1.0, 1.0)
			return out

		&"creature_pop":
			var n := int(SAMPLE_RATE * 0.3)
			var out := PackedFloat32Array()
			out.resize(n)
			var phase := 0.0
			for i in range(n):
				var u := float(i) / float(n)
				var env := exp(-u * 8.0)
				var freq := lerpf(180.0, 740.0, pow(u, 0.5))
				phase += TAU * freq / float(SAMPLE_RATE)
				var bubble := sin(phase) * 0.6 * env + rng.randf_range(-0.35, 0.35) * exp(-u * 22.0)
				out[i] = clampf(bubble, -1.0, 1.0)
			return out

		&"sonar_ping":
			var n := int(SAMPLE_RATE * 0.48)
			var out := PackedFloat32Array()
			out.resize(n)
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var env := exp(-t * 6.5) * clampf(t * 90.0, 0.0, 1.0)
				var tone := sin(TAU * 1180.0 * t) * 0.5 + sin(TAU * 2360.0 * t) * 0.14
				out[i] = clampf(tone * env, -1.0, 1.0)
			return out

		&"coin_deposit":
			var n := int(SAMPLE_RATE * 0.28)
			var out := PackedFloat32Array()
			out.resize(n)
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var freq := 880.0 if t < 0.085 else 1318.5
				var env := exp(-maxf(0.0, t - (0.0 if t < 0.085 else 0.085)) * 14.0)
				out[i] = clampf((sin(TAU * freq * t) * 0.45 + sin(TAU * freq * 2.0 * t) * 0.15) * env, -1.0, 1.0)
			return out

		_:
			# &"lever_clunk" e fallback genérico
			var n := int(SAMPLE_RATE * 0.16)
			var out := PackedFloat32Array()
			out.resize(n)
			for i in range(n):
				var t := float(i) / float(SAMPLE_RATE)
				var env := exp(-t * 28.0)
				out[i] = clampf((sin(TAU * 220.0 * t) * 0.55 + rng.randf_range(-0.3, 0.3)) * env, -1.0, 1.0)
			return out
