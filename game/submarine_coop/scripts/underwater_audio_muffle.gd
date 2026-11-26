class_name UnderwaterAudioMuffle
extends Node
## Controla o efeito abafado subaquático (Low-Pass Filter + Reverb sutil) no bus Master
## quando o jogador local está submerso (modo de locomoção diferente de &"walk").

@export var character: ModularFPCharacter
@export var dry_cutoff_hz: float = 20500.0
@export var wet_cutoff_hz: float = 650.0
@export var wet_resonance: float = 0.65
@export var wet_reverb_mix: float = 0.18
@export var transition_speed: float = 8.0

var _submerged_blend: float = 0.0
var _lpf_fx: AudioEffectLowPassFilter
var _reverb_fx: AudioEffectReverb
var _lpf_idx: int = -1
var _reverb_idx: int = -1


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_ensure_master_effects()
	_apply_blend(0.0)


func _exit_tree() -> void:
	_apply_blend(0.0)


func _process(delta: float) -> void:
	if DisplayServer.get_name() == "headless" or character == null:
		return
	if not character.is_multiplayer_authority():
		return
	var is_wet := character.current_locomotion_mode != &"walk"
	var target := 1.0 if is_wet else 0.0
	if not is_equal_approx(_submerged_blend, target):
		_submerged_blend = move_toward(_submerged_blend, target, delta * transition_speed)
		_apply_blend(_submerged_blend)


func _ensure_master_effects() -> void:
	var master_idx := AudioServer.get_bus_index(&"Master")
	if master_idx < 0:
		return
	for i in range(AudioServer.get_bus_effect_count(master_idx)):
		var fx := AudioServer.get_bus_effect(master_idx, i)
		if fx is AudioEffectLowPassFilter and _lpf_fx == null:
			_lpf_fx = fx as AudioEffectLowPassFilter
			_lpf_idx = i
		elif fx is AudioEffectReverb and _reverb_fx == null:
			_reverb_fx = fx as AudioEffectReverb
			_reverb_idx = i

	if _lpf_fx == null:
		_lpf_fx = AudioEffectLowPassFilter.new()
		_lpf_fx.resonance = wet_resonance
		_lpf_fx.db = AudioEffectFilter.FILTER_12DB
		_lpf_idx = AudioServer.get_bus_effect_count(master_idx)
		AudioServer.add_bus_effect(master_idx, _lpf_fx)

	if _reverb_fx == null:
		_reverb_fx = AudioEffectReverb.new()
		_reverb_fx.room_size = 0.45
		_reverb_fx.damping = 0.85
		_reverb_fx.spread = 0.65
		_reverb_fx.dry = 1.0
		_reverb_idx = AudioServer.get_bus_effect_count(master_idx)
		AudioServer.add_bus_effect(master_idx, _reverb_fx)


func _apply_blend(blend: float) -> void:
	var master_idx := AudioServer.get_bus_index(&"Master")
	if master_idx < 0:
		return
	var b := clampf(blend, 0.0, 1.0)
	if _lpf_fx != null and _lpf_idx >= 0:
		# Escala logarítmica para soar natural ao ouvido humano
		var cutoff := exp(lerpf(log(dry_cutoff_hz), log(wet_cutoff_hz), b))
		_lpf_fx.cutoff_hz = cutoff
		_lpf_fx.resonance = lerpf(0.5, wet_resonance, b)
		AudioServer.set_bus_effect_enabled(master_idx, _lpf_idx, b > 0.01)
	if _reverb_fx != null and _reverb_idx >= 0:
		_reverb_fx.wet = lerpf(0.0, wet_reverb_mix, b)
		AudioServer.set_bus_effect_enabled(master_idx, _reverb_idx, b > 0.01)
