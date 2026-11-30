class_name PlayerVitals3D
extends Node
## Sistema de sobrevivência pessoal do mecânico:
## - HP com regeneração lenta apenas em ambiente seco e seguro (sem dano >= 8.0s).
## - Oxigênio EVA que drena ao nadar/submergir ou em cabine alagada (>= 75%) e recarrega no ar seco.
## - Em Solo (Singleplayer): 0 HP aciona CoopMatchManager.trigger_defeat(...).
## - Em Co-op (sem morte permanente): 0 HP derruba o mecânico (is_downed = true), habilita reanimação
##   por colegas ([E] Reanimar Mecânico -> 50% HP / 50% O2) e Cápsula de Emergência automática (~18s -> 35% HP / 60% O2).

signal hp_changed(current_hp: float, max_hp: float, ratio: float)
signal oxygen_changed(current_oxygen: float, max_oxygen: float, ratio: float)
signal damaged(amount: float, reason: String)
signal healed(amount: float)
signal downed_changed(is_downed_now: bool, reason: String)
signal revived(by_peer_id: int)
signal recovered_to_capsule(world_position: Vector3)
signal solo_defeated(reason: String)

const COL_BG_DARK := Color(0.055, 0.060, 0.058, 0.90)
const COL_BORDER_BRASS := Color(0.55, 0.42, 0.22, 0.85)
const COL_AMBER := Color(0.95, 0.64, 0.22, 1.0)
const COL_CYAN := Color(0.28, 0.82, 0.92, 1.0)
const COL_EMERALD := Color(0.36, 0.78, 0.50, 1.0)
const COL_CORAL := Color(0.90, 0.26, 0.20, 1.0)
const COL_TEXT_MAIN := Color(0.92, 0.91, 0.86, 1.0)
const COL_TEXT_MUTED := Color(0.62, 0.64, 0.60, 1.0)

const SAMPLE_RATE := 22050
const FURNACE_BURN_REASON := "Calor extremo da fornalha"

@export_group("Referências do Jogador")
@export var character: ModularFPCharacter
@export var revive_interactable: Interactable3D
@export var ray_interactor: RayInteractor3D
@export var head_camera: Camera3D
@export var camera_juice: CameraProceduralJuice3D

@export_group("Saúde e Oxigênio EVA")
@export var max_hp: float = 100.0
@export var max_oxygen: float = 100.0
@export var oxygen_drain_per_sec: float = 1.45
@export var oxygen_refill_per_sec: float = 26.0
@export var suffocation_damage_per_sec: float = 12.0
@export var hp_regen_delay_sec: float = 8.0
@export var hp_regen_rate_per_sec: float = 4.0
@export var flooded_breath_threshold: float = 0.75
@export var dry_regen_flood_threshold: float = 0.30

@export_group("Sobrevivência Co-op (Sem Morte Permanente)")
@export var emergency_recovery_duration: float = 18.0
@export var revive_hp_ratio: float = 0.50
@export var revive_oxygen_ratio: float = 0.50
@export var recovery_hp_ratio: float = 0.35
@export var recovery_oxygen_ratio: float = 0.60
@export var has_diving_mask: bool = false

const UNDERWATER_POST_SHADER: Shader = preload("res://assets/shaders/underwater_post_process.gdshader")

var current_hp: float = 100.0
var current_oxygen: float = 100.0
var armor_damage_reduction: float = 0.0
var _base_max_oxygen: float = 100.0
var _base_oxygen_drain_per_sec: float = 1.45
var is_downed: bool = false
var downed_reason: String = ""
var recovery_remaining: float = 0.0
var time_since_last_damage: float = 8.0

var _solo_defeat_triggered: bool = false
var _is_submerged_or_flooded: bool = false
var _is_safe_dry_for_regen: bool = false
var _current_flood_ratio: float = 0.0
var _in_dry_station: bool = false
var _suffocation_cue_timer: float = 0.0
var _low_o2_cue_timer: float = 0.0
var _damage_flash_alpha: float = 0.0
var _sync_timer: float = 0.0
var _ui_pulse_time: float = 0.0
var _reason_dedup_until: Dictionary = {}
var _health_proxy_node: Node = null

var _downed_beacon_root: Node3D = null
var _downed_beacon_light: OmniLight3D = null
var _downed_beacon_label: Label3D = null

var _hud_layer: CanvasLayer = null
var _vignette_rect: ColorRect = null
var _mask_panel: PanelContainer = null
var _env_badge_label: Label = null
var _hp_bar: ProgressBar = null
var _hp_value_label: Label = null
var _o2_bar: ProgressBar = null
var _o2_value_label: Label = null
var _alert_banner: PanelContainer = null
var _alert_title_label: Label = null
var _alert_sub_label: Label = null
var _recovery_progress: ProgressBar = null
var _hp_fill_style: StyleBoxFlat = null
var _o2_fill_style: StyleBoxFlat = null

var _sfx_player: AudioStreamPlayer = null
var _breath_player: AudioStreamPlayer = null
var _underwater_loop_player: AudioStreamPlayer = null
var _underwater_post_layer: CanvasLayer = null
var _underwater_post_rect: ColorRect = null
var _underwater_post_mat: ShaderMaterial = null
var _underwater_blend: float = 0.0
var _was_submerged_audio: bool = false
var _underwater_lpf: AudioEffectLowPassFilter = null
var _underwater_lpf_bus_idx: int = -1
var _underwater_lpf_effect_idx: int = -1

static var _audio_cache: Dictionary = {}
static var _health_proxy_script: GDScript = null


func _ready() -> void:
	add_to_group(&"player_vitals")
	if character == null:
		character = get_parent() as ModularFPCharacter
	if character != null:
		character.vitals = self
		if head_camera == null:
			head_camera = character.find_child("Camera3D", true, false) as Camera3D
		if ray_interactor == null:
			ray_interactor = character.find_child("RayInteractor3D", true, false) as RayInteractor3D
		if camera_juice == null:
			camera_juice = character.camera_juice

	current_hp = max_hp
	_base_max_oxygen = max_oxygen
	_base_oxygen_drain_per_sec = oxygen_drain_per_sec
	current_oxygen = max_oxygen
	time_since_last_damage = hp_regen_delay_sec

	_ensure_revive_interactable()
	call_deferred(&"_attach_character_helpers")

	if is_local_authority():
		_build_local_ui()
		_setup_local_audio()
	_connect_network_signals()

	hp_changed.emit(current_hp, max_hp, get_hp_ratio())
	oxygen_changed.emit(current_oxygen, max_oxygen, get_oxygen_ratio())


func _attach_character_helpers() -> void:
	if not is_inside_tree() or character == null or not is_instance_valid(character):
		return
	_ensure_revive_interactable()
	_ensure_health_proxy_node()
	_ensure_downed_beacon()


func _connect_network_signals() -> void:
	if not is_inside_tree() or multiplayer == null:
		return
	if not multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.connect(_on_peer_connected)


func _on_peer_connected(peer_id: int) -> void:
	if not is_local_authority() or not _has_active_enet_peer():
		return
	call_deferred(&"_send_vitals_snapshot_to_peer", peer_id)


func _send_vitals_snapshot_to_peer(peer_id: int) -> void:
	if not is_inside_tree() or not is_local_authority() or not _has_active_enet_peer():
		return
	if multiplayer.get_peers().has(peer_id):
		_rpc_sync_vitals.rpc_id(peer_id, current_hp, current_oxygen, is_downed, downed_reason, recovery_remaining)


func is_local_authority() -> bool:
	if not is_inside_tree() or multiplayer == null:
		return true
	if not multiplayer.has_multiplayer_peer() or multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	if character != null:
		return character.is_multiplayer_authority()
	return is_multiplayer_authority()


func _has_active_enet_peer() -> bool:
	if not is_inside_tree() or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return false
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	return peer != null and not (peer is OfflineMultiplayerPeer)


func is_coop_session() -> bool:
	if _has_active_enet_peer():
		return true
	if is_inside_tree():
		var tree_root: Window = get_tree().root
		if tree_root != null and tree_root.has_meta(&"is_coop_session"):
			var flag: Variant = tree_root.get_meta(&"is_coop_session", false)
			return bool(flag)
	return false


func get_hp_ratio() -> float:
	return clampf(current_hp / max_hp, 0.0, 1.0) if max_hp > 0.0 else 0.0


func get_oxygen_ratio() -> float:
	return clampf(current_oxygen / max_oxygen, 0.0, 1.0) if max_oxygen > 0.0 else 0.0


func set_diving_mask(enabled: bool) -> void:
	has_diving_mask = enabled


func apply_equipment_modifiers(bonus_o2: float, drain_mult: float, armor_red: float, diving_mask: bool) -> void:
	var prev_ratio: float = get_oxygen_ratio()
	max_oxygen = maxf(25.0, _base_max_oxygen + maxf(0.0, bonus_o2))
	oxygen_drain_per_sec = maxf(0.25, _base_oxygen_drain_per_sec * clampf(drain_mult, 0.25, 2.0))
	armor_damage_reduction = clampf(armor_red, 0.0, 0.75)
	has_diving_mask = diving_mask
	current_oxygen = clampf(prev_ratio * max_oxygen, 0.0, max_oxygen)
	oxygen_changed.emit(current_oxygen, max_oxygen, get_oxygen_ratio())


func is_submerged() -> bool:
	return _is_submerged_or_flooded


func has_clear_ocean_vision() -> bool:
	return not _is_submerged_or_flooded or has_diving_mask


func _process(delta: float) -> void:
	_ui_pulse_time += delta
	_damage_flash_alpha = maxf(0.0, _damage_flash_alpha - delta * 2.2)

	_update_downed_beacon(delta)

	if not is_local_authority():
		if _hud_layer != null:
			_hud_layer.visible = false
		return

	if _is_match_ended():
		if _hud_layer != null:
			_hud_layer.visible = false
		return

	if _hud_layer != null and not _hud_layer.visible:
		_hud_layer.visible = true

	if is_downed:
		if recovery_remaining > 0.0:
			recovery_remaining = maxf(0.0, recovery_remaining - delta)
			if recovery_remaining <= 0.0:
				_trigger_capsule_recovery()
	else:
		_step_active_vitals(delta)

	_update_local_ui(delta)
	_update_underwater_effects(delta)

	if _has_active_enet_peer():
		_sync_timer += delta
		if _sync_timer >= 0.15:
			_sync_timer = 0.0
			if not multiplayer.get_peers().is_empty():
				_rpc_sync_vitals.rpc(current_hp, current_oxygen, is_downed, downed_reason, recovery_remaining)


func _step_active_vitals(delta: float) -> void:
	time_since_last_damage += delta
	_evaluate_environment_state()

	if _is_submerged_or_flooded:
		if current_oxygen > 0.0:
			var prev_o2: float = current_oxygen
			current_oxygen = maxf(0.0, current_oxygen - oxygen_drain_per_sec * delta)
			if not is_equal_approx(prev_o2, current_oxygen):
				oxygen_changed.emit(current_oxygen, max_oxygen, get_oxygen_ratio())

		if current_oxygen <= 0.0:
			time_since_last_damage = 0.0
			_suffocation_cue_timer -= delta
			var emit_cue: bool = _suffocation_cue_timer <= 0.0
			if emit_cue:
				_suffocation_cue_timer = 0.85
				_damage_flash_alpha = maxf(_damage_flash_alpha, 0.42)
				_play_local_breath(&"gasp", -2.0)
				_play_local_sfx(&"heartbeat", -3.0)
			_apply_damage_local(suffocation_damage_per_sec * delta, "Asfixia sem oxigênio EVA", true)
		elif current_oxygen <= max_oxygen * 0.28:
			_low_o2_cue_timer -= delta
			if _low_o2_cue_timer <= 0.0:
				var urgency: float = 1.0 - clampf(current_oxygen / maxf(max_oxygen * 0.28, 0.01), 0.0, 1.0)
				_low_o2_cue_timer = lerpf(1.9, 0.9, urgency)
				_play_local_breath(&"heartbeat", lerpf(-8.0, -3.0, urgency))
	else:
		_suffocation_cue_timer = 0.0
		_low_o2_cue_timer = 0.0
		if current_oxygen < max_oxygen:
			var prev_o2: float = current_oxygen
			current_oxygen = minf(max_oxygen, current_oxygen + oxygen_refill_per_sec * delta)
			if not is_equal_approx(prev_o2, current_oxygen):
				oxygen_changed.emit(current_oxygen, max_oxygen, get_oxygen_ratio())

		if (
			_is_safe_dry_for_regen
			and time_since_last_damage >= hp_regen_delay_sec
			and current_hp < max_hp
			and current_oxygen >= max_oxygen * 0.20
		):
			heal(hp_regen_rate_per_sec * delta)


func _evaluate_environment_state() -> void:
	_in_dry_station = false
	_current_flood_ratio = 0.0
	var in_craft_zone: bool = false
	var craft_flood_container: ResourceContainerNode = null

	if is_inside_tree() and character != null:
		for raw_zone: Node in get_tree().get_nodes_in_group(&"craft_environment_zones"):
			if not (raw_zone is PhysicsEnvironmentZone3D):
				continue
			var zone: PhysicsEnvironmentZone3D = raw_zone as PhysicsEnvironmentZone3D
			if not zone.occupants.has(character):
				continue
			var parent_node: Node = zone.get_parent()
			var flood_rc: ResourceContainerNode = _find_flood_container_in_subtree(parent_node)
			if flood_rc != null or (parent_node != null and parent_node.is_in_group(&"craft_bodies")):
				in_craft_zone = true
				if flood_rc != null:
					craft_flood_container = flood_rc
			else:
				_in_dry_station = true

	var walk_mode: bool = character == null or character.current_locomotion_mode == &"walk"
	if not walk_mode:
		# Acima da superficie real do oceano (ilhas do Arquipelago / topo d'agua): ar livre!
		if character != null and character.global_position.y >= 119.4:
			_current_flood_ratio = 0.0
			_is_submerged_or_flooded = false
			_is_safe_dry_for_regen = true
			return
		_is_submerged_or_flooded = true
		_is_safe_dry_for_regen = false
		return

	if _in_dry_station:
		_current_flood_ratio = 0.0
		_is_submerged_or_flooded = false
		_is_safe_dry_for_regen = true
		return

	if craft_flood_container == null and not in_craft_zone and is_inside_tree():
		craft_flood_container = _find_global_flood_container()

	if craft_flood_container != null:
		_current_flood_ratio = craft_flood_container.get_ratio()

	_is_submerged_or_flooded = _current_flood_ratio >= flooded_breath_threshold
	_is_safe_dry_for_regen = not _is_submerged_or_flooded and _current_flood_ratio < dry_regen_flood_threshold


func _find_flood_container_in_subtree(root_node: Node) -> ResourceContainerNode:
	if root_node == null:
		return null
	for child: Node in root_node.get_children():
		if child is ResourceContainerNode:
			var rc: ResourceContainerNode = child as ResourceContainerNode
			if rc.resource_id == &"flood_water":
				return rc
	return null


func _find_global_flood_container() -> ResourceContainerNode:
	if not is_inside_tree():
		return null
	for raw_rc: Node in get_tree().get_nodes_in_group(&"resource_containers"):
		if raw_rc is ResourceContainerNode:
			var rc: ResourceContainerNode = raw_rc as ResourceContainerNode
			if rc.resource_id == &"flood_water":
				return rc
	return null


func take_damage(amount: float, reason: String = "", server_authoritative: bool = false) -> void:
	if amount <= 0.0 or is_downed or _solo_defeat_triggered:
		return
	if _is_match_ended():
		return

	if is_local_authority():
		_apply_damage_local(amount, reason, false)
		return

	if _has_active_enet_peer() and multiplayer.is_server():
		var target_peer: int = character.get_multiplayer_authority() if character != null else get_multiplayer_authority()
		if target_peer <= 0:
			return
		if server_authoritative or reason == FURNACE_BURN_REASON:
			_rpc_apply_remote_damage.rpc_id(target_peer, amount, reason, server_authoritative)


func apply_damage(amount: float, reason: String = "", server_authoritative: bool = false) -> void:
	take_damage(amount, reason, server_authoritative)


@rpc("any_peer", "call_local", "reliable")
func _rpc_apply_remote_damage(amount: float, reason: String, server_authoritative: bool) -> void:
	var sender_id: int = multiplayer.get_remote_sender_id()
	var auth_id: int = character.get_multiplayer_authority() if character != null else get_multiplayer_authority()
	if sender_id != 0 and sender_id != 1 and sender_id != auth_id:
		return
	if not is_local_authority():
		return
	if not server_authoritative and not reason.is_empty():
		var now: float = Time.get_ticks_msec() * 0.001
		var dedup_until: float = float(_reason_dedup_until.get(reason, 0.0))
		if now < dedup_until:
			return
		_reason_dedup_until[reason] = now + 0.50
	_apply_damage_local(amount, reason, false)


func _apply_damage_local(amount: float, reason: String, continuous_tick: bool) -> void:
	if amount <= 0.0 or is_downed or _solo_defeat_triggered:
		return
	if _is_match_ended():
		return

	time_since_last_damage = 0.0
	if not continuous_tick and not reason.is_empty():
		var now: float = Time.get_ticks_msec() * 0.001
		_reason_dedup_until[reason] = now + 0.50

	var eff_amount: float = amount
	if not continuous_tick and armor_damage_reduction > 0.0:
		eff_amount = amount * (1.0 - clampf(armor_damage_reduction, 0.0, 0.75))

	var prev_hp: float = current_hp
	current_hp = maxf(0.0, current_hp - eff_amount)

	if not continuous_tick:
		_damage_flash_alpha = clampf(_damage_flash_alpha + clampf(amount / 35.0, 0.25, 0.85), 0.0, 0.95)
		_play_local_sfx(&"hurt", -2.0)
		if camera_juice != null and is_local_authority():
			camera_juice.add_trauma(clampf(amount / 55.0, 0.14, 0.65))

	if not is_equal_approx(prev_hp, current_hp):
		damaged.emit(amount, reason)
		hp_changed.emit(current_hp, max_hp, get_hp_ratio())

	if current_hp <= 0.0:
		_handle_zero_hp(reason)


func heal(amount: float) -> void:
	if amount <= 0.0 or is_downed or current_hp >= max_hp:
		return
	var prev_hp: float = current_hp
	current_hp = minf(max_hp, current_hp + amount)
	var gained: float = current_hp - prev_hp
	if gained > 0.0001:
		healed.emit(gained)
		hp_changed.emit(current_hp, max_hp, get_hp_ratio())


func _handle_zero_hp(reason: String) -> void:
	var resolved_reason: String = reason.strip_edges()
	if resolved_reason.is_empty():
		resolved_reason = "Ferimentos graves"

	if is_coop_session():
		_enter_downed_state(resolved_reason)
		if _has_active_enet_peer() and not multiplayer.get_peers().is_empty():
			_rpc_set_downed_state.rpc(true, resolved_reason, recovery_remaining)
	else:
		_trigger_solo_defeat(resolved_reason)


func _enter_downed_state(reason: String) -> void:
	if is_downed:
		return
	is_downed = true
	downed_reason = reason
	recovery_remaining = emergency_recovery_duration

	if character != null:
		character.set_downed(true)

	if revive_interactable != null:
		revive_interactable.action_prompt = "[E] Reanimar Mecânico"
		revive_interactable.is_enabled = true

	if is_local_authority():
		_force_exit_stations()
		if ray_interactor != null:
			ray_interactor.end_primary_interact()
			ray_interactor.enabled = false
		_play_local_sfx(&"downed", 0.0)
		_damage_flash_alpha = 0.85

	downed_changed.emit(true, downed_reason)


func _trigger_solo_defeat(reason: String) -> void:
	if _solo_defeat_triggered:
		return
	_solo_defeat_triggered = true
	if character != null:
		character.set_downed(true)
	if ray_interactor != null and is_local_authority():
		ray_interactor.end_primary_interact()
		ray_interactor.enabled = false
	_play_local_sfx(&"downed", 0.0)

	var defeat_msg: String = "Mecânico incapacitado em expedição solo! (" + reason + ")"
	var match_mgr: Node = _find_match_manager()
	if match_mgr != null and match_mgr.has_method(&"trigger_defeat"):
		match_mgr.call(&"trigger_defeat", defeat_msg)
	solo_defeated.emit(defeat_msg)


func _force_exit_stations() -> void:
	if not is_inside_tree() or character == null:
		return
	var fp_ctrl: Node = character.get_node_or_null("PlayerFPController")
	if fp_ctrl != null:
		var seat_var: Variant = fp_ctrl.get(&"bound_pilot_seat")
		if seat_var is CraftPilotSeat3D and is_instance_valid(seat_var):
			(seat_var as CraftPilotSeat3D).exit_seat()
		var scope_var: Variant = fp_ctrl.get(&"bound_periscope")
		if scope_var is CraftPeriscope3D and is_instance_valid(scope_var):
			(scope_var as CraftPeriscope3D).exit_periscope()


func _on_revive_interaction_completed(interactor: Node) -> void:
	if not is_downed:
		return
	var reviver_body: Node = _resolve_interactor_body(interactor)
	if reviver_body == character:
		return
	var reviver_peer_id: int = 1
	if reviver_body != null and reviver_body.has_method(&"get_multiplayer_authority"):
		reviver_peer_id = reviver_body.get_multiplayer_authority()
	elif is_inside_tree() and multiplayer != null:
		reviver_peer_id = multiplayer.get_unique_id()

	revive_by_teammate(reviver_peer_id)


func revive_by_teammate(reviver_peer_id: int = 1) -> void:
	if not is_downed:
		return
	if _has_active_enet_peer():
		_rpc_revive_player.rpc(reviver_peer_id)
	else:
		_apply_revive_local(reviver_peer_id)


@rpc("any_peer", "call_local", "reliable")
func _rpc_revive_player(reviver_peer_id: int) -> void:
	var sender_id: int = multiplayer.get_remote_sender_id()
	var resolved_reviver: int = sender_id if sender_id > 0 else reviver_peer_id
	_apply_revive_local(resolved_reviver)


func _apply_revive_local(reviver_peer_id: int) -> void:
	if not is_downed:
		return
	is_downed = false
	downed_reason = ""
	recovery_remaining = 0.0
	time_since_last_damage = 0.0

	current_hp = clampf(max_hp * revive_hp_ratio, 1.0, max_hp)
	current_oxygen = maxf(current_oxygen, max_oxygen * revive_oxygen_ratio)

	if character != null:
		character.set_downed(false)

	if revive_interactable != null:
		revive_interactable.is_enabled = false

	if is_local_authority():
		if ray_interactor != null:
			ray_interactor.enabled = true
		_damage_flash_alpha = 0.0
		_play_local_sfx(&"revive", -1.0)

	hp_changed.emit(current_hp, max_hp, get_hp_ratio())
	oxygen_changed.emit(current_oxygen, max_oxygen, get_oxygen_ratio())
	downed_changed.emit(false, "")
	revived.emit(reviver_peer_id)


func force_capsule_recovery() -> void:
	if not is_downed:
		return
	_trigger_capsule_recovery()


func _trigger_capsule_recovery() -> void:
	if not is_downed:
		return
	var target_pos: Vector3 = _find_capsule_recovery_position()
	if _has_active_enet_peer():
		_rpc_recover_to_capsule.rpc(target_pos)
	else:
		_apply_capsule_recovery_local(target_pos)


@rpc("authority", "call_local", "reliable")
func _rpc_recover_to_capsule(target_pos: Vector3) -> void:
	_apply_capsule_recovery_local(target_pos)


func _apply_capsule_recovery_local(target_pos: Vector3) -> void:
	if not is_downed:
		return
	is_downed = false
	downed_reason = ""
	recovery_remaining = 0.0
	time_since_last_damage = 0.0

	current_hp = clampf(max_hp * recovery_hp_ratio, 1.0, max_hp)
	current_oxygen = maxf(current_oxygen, max_oxygen * recovery_oxygen_ratio)

	if revive_interactable != null:
		revive_interactable.is_enabled = false

	if character != null:
		character.set_downed(false)
		character.velocity = Vector3.ZERO
		character.global_position = target_pos
		character.reset_physics_interpolation()
		character.set_locomotion_environment(&"walk", 1.0)

	if is_local_authority():
		if ray_interactor != null:
			ray_interactor.enabled = true
		_damage_flash_alpha = 0.0
		_play_local_sfx(&"revive", -1.0)

	hp_changed.emit(current_hp, max_hp, get_hp_ratio())
	oxygen_changed.emit(current_oxygen, max_oxygen, get_oxygen_ratio())
	downed_changed.emit(false, "")
	recovered_to_capsule.emit(target_pos)


func _find_capsule_recovery_position() -> Vector3:
	if not is_inside_tree():
		return Vector3(0.0, 2.25, 0.0)

	var flood_rc: ResourceContainerNode = _find_global_flood_container()
	var sub_flooded: bool = flood_rc != null and flood_rc.get_ratio() >= flooded_breath_threshold

	# 1. Piso interno do Submarino (quando não estiver criticamente alagado)
	if not sub_flooded:
		for raw_sess: Node in get_tree().get_nodes_in_group(&"session_managers"):
			if raw_sess is CoopSessionManager:
				var sess: CoopSessionManager = raw_sess as CoopSessionManager
				if not sess.spawn_points.is_empty():
					var auth_id: int = character.get_multiplayer_authority() if character != null else 1
					var idx: int = posmod(maxi(0, auth_id - 1), sess.spawn_points.size())
					var marker: Marker3D = sess.spawn_points[idx]
					if marker != null and is_instance_valid(marker):
						return marker.global_position

		for raw_asm: Node in get_tree().get_nodes_in_group(&"craft_grid_assemblers"):
			if raw_asm is GridCraftAssembler3D:
				var asm: GridCraftAssembler3D = raw_asm as GridCraftAssembler3D
				if asm.craft_body != null and is_instance_valid(asm.craft_body):
					var coords: Array[Vector3i] = asm.get_all_coords()
					if not coords.is_empty():
						var pick: Vector3i = Vector3i(0, 0, 0) if coords.has(Vector3i(0, 0, 0)) else coords[0]
						var local_floor: Vector3 = asm.grid_coord_to_local_pos(pick) + Vector3(0.0, -0.95, 0.0)
						return asm.craft_body.to_global(local_floor)

		for raw_craft: Node in get_tree().get_nodes_in_group(&"craft_bodies"):
			if raw_craft is Node3D and is_instance_valid(raw_craft):
				var craft_n3d: Node3D = raw_craft as Node3D
				var spawn0: Node3D = craft_n3d.find_child("Spawn0", true, false) as Node3D
				if spawn0 != null:
					return spawn0.global_position
				return craft_n3d.to_global(Vector3(0.0, 0.3, 0.0))

	# 2. Cápsula Seca da Doca (StationCapsule) se existir
	var scene_root: Node = get_tree().current_scene
	if scene_root == null:
		scene_root = get_tree().root
	if scene_root != null:
		var capsule: Node3D = scene_root.find_child("StationCapsule", true, false) as Node3D
		if capsule != null and is_instance_valid(capsule):
			return capsule.to_global(Vector3(0.0, 0.25, 0.0))

	# 3. Fallback absoluto para o submarino mesmo alagado
	for raw_craft: Node in get_tree().get_nodes_in_group(&"craft_bodies"):
		if raw_craft is Node3D and is_instance_valid(raw_craft):
			return (raw_craft as Node3D).to_global(Vector3(0.0, 0.3, 0.0))

	return Vector3(0.0, 2.25, 0.0)


@rpc("authority", "call_remote", "reliable")
func _rpc_set_downed_state(downed_now: bool, reason: String, rec_remaining: float) -> void:
	if is_local_authority():
		return
	is_downed = downed_now
	downed_reason = reason
	recovery_remaining = rec_remaining
	if character != null:
		character.set_downed(downed_now)
	if revive_interactable != null:
		revive_interactable.action_prompt = "[E] Reanimar Mecânico"
		revive_interactable.is_enabled = downed_now
	downed_changed.emit(downed_now, reason)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_vitals(hp_val: float, o2_val: float, downed_now: bool, reason: String, rec_remaining: float) -> void:
	if is_local_authority():
		return
	var prev_downed: bool = is_downed
	current_hp = hp_val
	current_oxygen = o2_val
	is_downed = downed_now
	downed_reason = reason
	recovery_remaining = rec_remaining
	if prev_downed != downed_now:
		if character != null:
			character.set_downed(downed_now)
		if revive_interactable != null:
			revive_interactable.action_prompt = "[E] Reanimar Mecânico"
			revive_interactable.is_enabled = downed_now
		downed_changed.emit(downed_now, reason)


func _resolve_interactor_body(interactor: Node) -> Node:
	if interactor == null:
		return null
	if "owner_body" in interactor:
		var ob: Variant = interactor.get("owner_body")
		if ob is Node:
			return ob as Node
	return interactor


func _find_match_manager() -> Node:
	if not is_inside_tree():
		return null
	for group_name: StringName in [&"coop_match_manager", &"match_managers"]:
		var nodes: Array[Node] = get_tree().get_nodes_in_group(group_name)
		for n: Node in nodes:
			if is_instance_valid(n) and n.has_method(&"trigger_defeat"):
				return n
	var root_search: Node = get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	if root_search != null:
		for child: Node in root_search.find_children("*", "Node", true, false):
			if child.has_method(&"trigger_defeat"):
				return child
	return null


func _is_match_ended() -> bool:
	var mgr: Node = _find_match_manager()
	if mgr == null or not ("current_state" in mgr):
		return false
	var state_val: int = int(mgr.get("current_state"))
	return state_val == CoopMatchManager.MatchState.VICTORY or state_val == CoopMatchManager.MatchState.DEFEAT


func _ensure_revive_interactable() -> void:
	if revive_interactable == null and character != null:
		revive_interactable = character.get_node_or_null("ReviveInteractable") as Interactable3D
	if revive_interactable == null and character != null:
		revive_interactable = Interactable3D.new()
		revive_interactable.name = "ReviveInteractable"
		revive_interactable.collision_layer = 16
		revive_interactable.collision_mask = 0
		var col := CollisionShape3D.new()
		col.name = "Shape"
		col.position = Vector3(0.0, 0.85, 0.0)
		var cap := CapsuleShape3D.new()
		cap.radius = 0.55
		cap.height = 1.6
		col.shape = cap
		revive_interactable.add_child(col)
		character.add_child.call_deferred(revive_interactable)

	if revive_interactable != null:
		revive_interactable.action_prompt = "[E] Reanimar Mecânico"
		revive_interactable.hold_duration = 0.0
		revive_interactable.require_empty_hand = false
		revive_interactable.required_item_tag = &""
		revive_interactable.is_enabled = is_downed
		if not revive_interactable.interaction_completed.is_connected(_on_revive_interaction_completed):
			revive_interactable.interaction_completed.connect(_on_revive_interaction_completed)


func _ensure_health_proxy_node() -> void:
	if character == null:
		return
	if _health_proxy_node != null and is_instance_valid(_health_proxy_node):
		return
	var existing: Node = character.get_node_or_null("HealthComponent")
	if existing != null:
		_health_proxy_node = existing
		return
	if _health_proxy_script == null:
		var scr := GDScript.new()
		scr.source_code = (
			"extends Node\n"
			+ "var vitals: Node = null\n"
			+ "func take_damage(amount: float) -> void:\n"
			+ "\tif vitals != null and vitals.has_method(&\"take_damage\"):\n"
			+ "\t\tvitals.call(&\"take_damage\", amount, \"" + FURNACE_BURN_REASON + "\", false)\n"
		)
		var err: Error = scr.reload()
		if err == OK:
			_health_proxy_script = scr
	if _health_proxy_script != null:
		var proxy := Node.new()
		proxy.name = "HealthComponent"
		proxy.set_script(_health_proxy_script)
		proxy.set(&"vitals", self)
		character.add_child(proxy)
		_health_proxy_node = proxy


func _ensure_downed_beacon() -> void:
	if character == null:
		return
	if _downed_beacon_root != null and is_instance_valid(_downed_beacon_root):
		return
	_downed_beacon_root = Node3D.new()
	_downed_beacon_root.name = "DownedDistressBeacon"
	_downed_beacon_root.position = Vector3(0.0, 1.55, 0.0)
	_downed_beacon_root.visible = false
	character.add_child(_downed_beacon_root)

	_downed_beacon_light = OmniLight3D.new()
	_downed_beacon_light.light_color = Color(1.0, 0.25, 0.12, 1.0)
	_downed_beacon_light.light_energy = 2.4
	_downed_beacon_light.omni_range = 6.5
	_downed_beacon_root.add_child(_downed_beacon_light)

	_downed_beacon_label = Label3D.new()
	_downed_beacon_label.text = "SOS — [E] REANIMAR"
	_downed_beacon_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_downed_beacon_label.no_depth_test = true
	_downed_beacon_label.pixel_size = 0.0045
	_downed_beacon_label.font_size = 34
	_downed_beacon_label.outline_size = 8
	_downed_beacon_label.modulate = Color(1.0, 0.42, 0.24, 1.0)
	_downed_beacon_root.add_child(_downed_beacon_label)


func _update_downed_beacon(_delta: float) -> void:
	if _downed_beacon_root == null:
		return
	var show_beacon: bool = is_downed and not is_local_authority()
	_downed_beacon_root.visible = show_beacon
	if show_beacon:
		var pulse: float = 0.5 + 0.5 * sin(_ui_pulse_time * 7.0)
		if _downed_beacon_light != null:
			_downed_beacon_light.light_energy = 1.0 + pulse * 2.5
		if _downed_beacon_label != null:
			_downed_beacon_label.text = "SOS (%ds) — [E] REANIMAR" % ceili(recovery_remaining)


func _build_local_ui() -> void:
	if _hud_layer != null:
		return

	if _underwater_post_layer == null and DisplayServer.get_name() != "headless":
		_underwater_post_layer = CanvasLayer.new()
		_underwater_post_layer.name = "UnderwaterPostLayer"
		_underwater_post_layer.layer = 0
		add_child(_underwater_post_layer)

		_underwater_post_rect = ColorRect.new()
		_underwater_post_rect.name = "UnderwaterPostRect"
		_underwater_post_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_underwater_post_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_underwater_post_rect.visible = false
		_underwater_post_mat = ShaderMaterial.new()
		_underwater_post_mat.shader = UNDERWATER_POST_SHADER
		_underwater_post_mat.set_shader_parameter(&"intensity", 0.0)
		_underwater_post_rect.material = _underwater_post_mat
		_underwater_post_layer.add_child(_underwater_post_rect)

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "VitalsHUDLayer"
	_hud_layer.layer = 2
	add_child(_hud_layer)

	var root_ctrl := Control.new()
	root_ctrl.name = "VitalsRoot"
	root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(root_ctrl)

	_vignette_rect = ColorRect.new()
	_vignette_rect.name = "VitalsScreenTint"
	_vignette_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	root_ctrl.add_child(_vignette_rect)

	# Placa diegética do visor EVA (canto inferior esquerdo, sem colidir com a hotbar central)
	_mask_panel = PanelContainer.new()
	_mask_panel.name = "DiveMaskVitalsPanel"
	_mask_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mask_panel.anchor_left = 0.0
	_mask_panel.anchor_top = 1.0
	_mask_panel.anchor_right = 0.0
	_mask_panel.anchor_bottom = 1.0
	_mask_panel.offset_left = 22.0
	_mask_panel.offset_top = -124.0
	_mask_panel.offset_right = 282.0
	_mask_panel.offset_bottom = -20.0

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = COL_BG_DARK
	panel_style.border_color = COL_BORDER_BRASS
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(8)
	panel_style.content_margin_left = 12
	panel_style.content_margin_right = 12
	panel_style.content_margin_top = 8
	panel_style.content_margin_bottom = 8
	_mask_panel.add_theme_stylebox_override(&"panel", panel_style)
	root_ctrl.add_child(_mask_panel)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override(&"separation", 6)
	_mask_panel.add_child(vbox)

	var header_row := HBoxContainer.new()
	header_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(header_row)

	var suit_title := Label.new()
	suit_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	suit_title.text = "VISOR EVA"
	suit_title.add_theme_font_size_override(&"font_size", 11)
	suit_title.modulate = COL_AMBER
	suit_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(suit_title)

	_env_badge_label = Label.new()
	_env_badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_env_badge_label.text = "AR SECO"
	_env_badge_label.add_theme_font_size_override(&"font_size", 11)
	_env_badge_label.modulate = COL_EMERALD
	header_row.add_child(_env_badge_label)

	# Barra de HP
	var hp_row := HBoxContainer.new()
	hp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_row.add_theme_constant_override(&"separation", 8)
	vbox.add_child(hp_row)

	var hp_tag := Label.new()
	hp_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_tag.text = "HP"
	hp_tag.custom_minimum_size = Vector2(24.0, 0.0)
	hp_tag.add_theme_font_size_override(&"font_size", 12)
	hp_tag.modulate = COL_TEXT_MAIN
	hp_row.add_child(hp_tag)

	_hp_bar = ProgressBar.new()
	_hp_bar.name = "HPBar"
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_bar.min_value = 0.0
	_hp_bar.max_value = max_hp
	_hp_bar.value = current_hp
	_hp_bar.show_percentage = false
	_hp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hp_bar.custom_minimum_size = Vector2(120.0, 14.0)
	_hp_fill_style = _make_bar_fill_style(COL_EMERALD)
	_hp_bar.add_theme_stylebox_override(&"background", _make_bar_bg_style())
	_hp_bar.add_theme_stylebox_override(&"fill", _hp_fill_style)
	hp_row.add_child(_hp_bar)

	_hp_value_label = Label.new()
	_hp_value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_value_label.text = "100"
	_hp_value_label.custom_minimum_size = Vector2(36.0, 0.0)
	_hp_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hp_value_label.add_theme_font_size_override(&"font_size", 12)
	hp_row.add_child(_hp_value_label)

	# Barra de O2 EVA
	var o2_row := HBoxContainer.new()
	o2_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	o2_row.add_theme_constant_override(&"separation", 8)
	vbox.add_child(o2_row)

	var o2_tag := Label.new()
	o2_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	o2_tag.text = "O2"
	o2_tag.custom_minimum_size = Vector2(24.0, 0.0)
	o2_tag.add_theme_font_size_override(&"font_size", 12)
	o2_tag.modulate = COL_TEXT_MAIN
	o2_row.add_child(o2_tag)

	_o2_bar = ProgressBar.new()
	_o2_bar.name = "OxygenBar"
	_o2_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_o2_bar.min_value = 0.0
	_o2_bar.max_value = max_oxygen
	_o2_bar.value = current_oxygen
	_o2_bar.show_percentage = false
	_o2_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_o2_bar.custom_minimum_size = Vector2(120.0, 14.0)
	_o2_fill_style = _make_bar_fill_style(COL_CYAN)
	_o2_bar.add_theme_stylebox_override(&"background", _make_bar_bg_style())
	_o2_bar.add_theme_stylebox_override(&"fill", _o2_fill_style)
	o2_row.add_child(_o2_bar)

	_o2_value_label = Label.new()
	_o2_value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_o2_value_label.text = "100%"
	_o2_value_label.custom_minimum_size = Vector2(36.0, 0.0)
	_o2_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_o2_value_label.add_theme_font_size_override(&"font_size", 12)
	o2_row.add_child(_o2_value_label)

	# Banner superior de alerta (Baixo O2 / Asfixia / Incapacitado + Cápsula de Emergência)
	var banner_center := CenterContainer.new()
	banner_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_center.anchor_left = 0.5
	banner_center.anchor_top = 0.0
	banner_center.anchor_right = 0.5
	banner_center.anchor_bottom = 0.0
	banner_center.offset_left = -240.0
	banner_center.offset_top = 24.0
	banner_center.offset_right = 240.0
	banner_center.offset_bottom = 128.0
	root_ctrl.add_child(banner_center)

	_alert_banner = PanelContainer.new()
	_alert_banner.name = "AlertRescueBanner"
	_alert_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_banner.visible = false
	_alert_banner.custom_minimum_size = Vector2(420.0, 0.0)
	var alert_style := StyleBoxFlat.new()
	alert_style.bg_color = Color(0.14, 0.04, 0.03, 0.90)
	alert_style.border_color = COL_CORAL
	alert_style.set_border_width_all(2)
	alert_style.set_corner_radius_all(8)
	alert_style.content_margin_left = 14
	alert_style.content_margin_right = 14
	alert_style.content_margin_top = 8
	alert_style.content_margin_bottom = 8
	_alert_banner.add_theme_stylebox_override(&"panel", alert_style)
	banner_center.add_child(_alert_banner)

	var alert_vbox := VBoxContainer.new()
	alert_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	alert_vbox.add_theme_constant_override(&"separation", 4)
	_alert_banner.add_child(alert_vbox)

	_alert_title_label = Label.new()
	_alert_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_title_label.add_theme_font_size_override(&"font_size", 15)
	_alert_title_label.modulate = COL_CORAL
	alert_vbox.add_child(_alert_title_label)

	_alert_sub_label = Label.new()
	_alert_sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_sub_label.add_theme_font_size_override(&"font_size", 12)
	_alert_sub_label.modulate = COL_TEXT_MAIN
	alert_vbox.add_child(_alert_sub_label)

	_recovery_progress = ProgressBar.new()
	_recovery_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_recovery_progress.min_value = 0.0
	_recovery_progress.max_value = emergency_recovery_duration
	_recovery_progress.value = 0.0
	_recovery_progress.show_percentage = false
	_recovery_progress.custom_minimum_size = Vector2(0.0, 8.0)
	_recovery_progress.visible = false
	_recovery_progress.add_theme_stylebox_override(&"background", _make_bar_bg_style())
	_recovery_progress.add_theme_stylebox_override(&"fill", _make_bar_fill_style(COL_AMBER))
	alert_vbox.add_child(_recovery_progress)


func _make_bar_bg_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.03, 0.04, 0.92)
	sb.set_corner_radius_all(4)
	return sb


func _make_bar_fill_style(col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(4)
	return sb


func _update_local_ui(_delta: float) -> void:
	if _hud_layer == null:
		return

	var hp_ratio: float = get_hp_ratio()
	var o2_ratio: float = get_oxygen_ratio()

	if _hp_bar != null:
		_hp_bar.max_value = max_hp
		_hp_bar.value = current_hp
	if _hp_value_label != null:
		_hp_value_label.text = "%d" % ceili(current_hp)
	if _hp_fill_style != null:
		_hp_fill_style.bg_color = COL_CORAL if hp_ratio <= 0.30 else (COL_AMBER if hp_ratio <= 0.60 else COL_EMERALD)

	if _o2_bar != null:
		_o2_bar.max_value = max_oxygen
		_o2_bar.value = current_oxygen
	if _o2_value_label != null:
		_o2_value_label.text = "%d%%" % ceili(o2_ratio * 100.0)
	if _o2_fill_style != null:
		_o2_fill_style.bg_color = COL_CORAL if o2_ratio <= 0.25 else (COL_AMBER if o2_ratio <= 0.45 else COL_CYAN)

	if _env_badge_label != null:
		if is_downed:
			_env_badge_label.text = "INCAPACITADO"
			_env_badge_label.modulate = COL_CORAL
		elif _is_submerged_or_flooded:
			_env_badge_label.text = "CABINE ALAGADA" if _current_flood_ratio >= flooded_breath_threshold and (character == null or character.current_locomotion_mode == &"walk") else "EVA SUBMERSO"
			_env_badge_label.modulate = COL_CORAL if o2_ratio <= 0.25 else COL_AMBER
		else:
			_env_badge_label.text = "AR SECO"
			_env_badge_label.modulate = COL_EMERALD

	if _alert_banner != null:
		if is_downed:
			_alert_banner.visible = true
			if _alert_title_label != null:
				_alert_title_label.text = "INCAPACITADO — AGUARDANDO RESGATE [E]"
				_alert_title_label.modulate = COL_AMBER if fmod(_ui_pulse_time, 1.0) < 0.5 else COL_CORAL
			if _alert_sub_label != null:
				_alert_sub_label.text = "%s | Cápsula de Emergência em %.1fs" % [downed_reason, recovery_remaining]
			if _recovery_progress != null:
				_recovery_progress.visible = true
				_recovery_progress.max_value = maxf(0.1, emergency_recovery_duration)
				_recovery_progress.value = recovery_remaining
		elif o2_ratio <= 0.001:
			_alert_banner.visible = true
			if _alert_title_label != null:
				_alert_title_label.text = "ASFIXIA — OXIGÊNIO ESGOTADO!"
				_alert_title_label.modulate = COL_CORAL
			if _alert_sub_label != null:
				_alert_sub_label.text = "Retorne imediatamente ao submarino ou doca seca!"
			if _recovery_progress != null:
				_recovery_progress.visible = false
		elif o2_ratio <= 0.25 and _is_submerged_or_flooded:
			_alert_banner.visible = true
			if _alert_title_label != null:
				_alert_title_label.text = "OXIGÊNIO EVA CRÍTICO (%d%%)" % ceili(o2_ratio * 100.0)
				_alert_title_label.modulate = COL_AMBER
			if _alert_sub_label != null:
				_alert_sub_label.text = "Volte para o ar respirável antes que o tanque zere."
			if _recovery_progress != null:
				_recovery_progress.visible = false
		else:
			_alert_banner.visible = false

	if _vignette_rect != null:
		var tint_col := Color(0.0, 0.0, 0.0, 0.0)
		if is_downed:
			var pulse: float = 0.26 + 0.14 * (0.5 + 0.5 * sin(_ui_pulse_time * 4.5))
			tint_col = Color(0.68, 0.14, 0.06, pulse)
		elif _damage_flash_alpha > 0.01:
			tint_col = Color(0.82, 0.10, 0.06, _damage_flash_alpha * 0.45)
		elif _is_submerged_or_flooded and o2_ratio <= 0.25:
			var o2_pulse: float = (1.0 - o2_ratio / 0.25) * (0.14 + 0.12 * sin(_ui_pulse_time * 6.0))
			tint_col = Color(0.60, 0.12, 0.08, maxf(0.0, o2_pulse))
		elif _is_submerged_or_flooded:
			tint_col = Color(0.02, 0.12, 0.16, 0.08)
		_vignette_rect.color = tint_col


func _setup_local_audio() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.name = "VitalsSfxPlayer"
	add_child(_sfx_player)
	_breath_player = AudioStreamPlayer.new()
	_breath_player.name = "VitalsBreathPlayer"
	add_child(_breath_player)
	_underwater_loop_player = AudioStreamPlayer.new()
	_underwater_loop_player.name = "UnderwaterAmbienceLoop"
	_underwater_loop_player.volume_db = -48.0
	var loop_stream: AudioStream = null
	if ResourceLoader.exists("res://assets/audio/sfx/water_bubbles_loop.wav"):
		loop_stream = load("res://assets/audio/sfx/water_bubbles_loop.wav") as AudioStream
	if loop_stream == null:
		var fallback_wav: AudioStreamWAV = _get_or_build_audio(&"underwater_hum")
		fallback_wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		fallback_wav.loop_end = int(SAMPLE_RATE * 1.2)
		loop_stream = fallback_wav
	_underwater_loop_player.stream = loop_stream
	add_child(_underwater_loop_player)
	_setup_underwater_bus_filter()


func _setup_underwater_bus_filter() -> void:
	var bus_idx: int = AudioServer.get_bus_index(&"SFX")
	if bus_idx < 0:
		bus_idx = 0
	for i: int in range(AudioServer.get_bus_effect_count(bus_idx)):
		var fx: AudioEffect = AudioServer.get_bus_effect(bus_idx, i)
		if fx is AudioEffectLowPassFilter and fx.resource_name == "UnderwaterLPF":
			_underwater_lpf = fx as AudioEffectLowPassFilter
			_underwater_lpf_bus_idx = bus_idx
			_underwater_lpf_effect_idx = i
			return
	var lpf := AudioEffectLowPassFilter.new()
	lpf.resource_name = "UnderwaterLPF"
	lpf.cutoff_hz = 20500.0
	lpf.resonance = 0.55
	AudioServer.add_bus_effect(bus_idx, lpf)
	_underwater_lpf = lpf
	_underwater_lpf_bus_idx = bus_idx
	_underwater_lpf_effect_idx = AudioServer.get_bus_effect_count(bus_idx) - 1
	AudioServer.set_bus_effect_enabled(bus_idx, _underwater_lpf_effect_idx, false)


func _update_underwater_effects(delta: float) -> void:
	if not is_local_authority():
		return
	var submerged_now: bool = _is_submerged_or_flooded and not is_downed
	if submerged_now != _was_submerged_audio:
		_was_submerged_audio = submerged_now
		if submerged_now:
			_play_local_sfx(&"water_enter", -4.0)
		else:
			_play_local_sfx(&"water_exit", -6.0)

	var target_blend: float = 1.0 if submerged_now else 0.0
	var rate: float = 4.2 if submerged_now else 5.5
	_underwater_blend = move_toward(_underwater_blend, target_blend, delta * rate)

	if _underwater_post_rect != null and _underwater_post_mat != null:
		_underwater_post_rect.visible = _underwater_blend > 0.005
		_underwater_post_mat.set_shader_parameter(&"intensity", _underwater_blend)

	if _underwater_loop_player != null and DisplayServer.get_name() != "headless":
		if _underwater_blend > 0.02:
			if not _underwater_loop_player.playing:
				_underwater_loop_player.play()
			_underwater_loop_player.volume_db = lerpf(-42.0, -13.5, _underwater_blend)
		elif _underwater_loop_player.playing:
			_underwater_loop_player.stop()

	if _underwater_lpf != null and _underwater_lpf_bus_idx >= 0 and _underwater_lpf_effect_idx >= 0:
		var enabled: bool = _underwater_blend > 0.02
		AudioServer.set_bus_effect_enabled(_underwater_lpf_bus_idx, _underwater_lpf_effect_idx, enabled)
		if enabled:
			_underwater_lpf.cutoff_hz = lerpf(16000.0, 760.0, _underwater_blend)


func _play_local_sfx(cue_id: StringName, volume_db: float) -> void:
	if _sfx_player == null or not is_local_authority() or DisplayServer.get_name() == "headless":
		return
	_sfx_player.stream = _get_or_build_audio(cue_id)
	_sfx_player.volume_db = volume_db
	_sfx_player.play()


func _play_local_breath(cue_id: StringName, volume_db: float) -> void:
	if _breath_player == null or not is_local_authority() or DisplayServer.get_name() == "headless":
		return
	if _breath_player.playing:
		return
	_breath_player.stream = _get_or_build_audio(cue_id)
	_breath_player.volume_db = volume_db
	_breath_player.play()


static func _get_or_build_audio(cue_id: StringName) -> AudioStreamWAV:
	if _audio_cache.has(cue_id):
		return _audio_cache[cue_id] as AudioStreamWAV

	var samples: PackedFloat32Array = _synthesize_cue(cue_id)
	var byte_buf := PackedByteArray()
	byte_buf.resize(samples.size() * 2)
	for i: int in range(samples.size()):
		var s: int = clampi(int(samples[i] * 32767.0), -32767, 32767)
		byte_buf.encode_s16(i * 2, s)

	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.data = byte_buf
	_audio_cache[cue_id] = stream
	return stream


static func _synthesize_cue(cue_id: StringName) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(cue_id))
	var out := PackedFloat32Array()

	match cue_id:
		&"heartbeat":
			var n: int = int(SAMPLE_RATE * 0.44)
			out.resize(n)
			for i: int in range(n):
				var t: float = float(i) / float(SAMPLE_RATE)
				var lub: float = exp(-pow((t - 0.06) / 0.028, 2.0)) * sin(TAU * 56.0 * t)
				var dub: float = exp(-pow((t - 0.22) / 0.025, 2.0)) * sin(TAU * 48.0 * t) * 0.78
				out[i] = clampf((lub + dub) * 0.85, -1.0, 1.0)
		&"gasp":
			var n: int = int(SAMPLE_RATE * 0.36)
			out.resize(n)
			var lp: float = 0.0
			for i: int in range(n):
				var t: float = float(i) / float(SAMPLE_RATE)
				var env: float = sin(PI * clampf(t / 0.36, 0.0, 1.0)) * exp(-t * 2.2)
				lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.22)
				var tone: float = sin(TAU * lerpf(320.0, 180.0, t / 0.36) * t) * 0.16
				out[i] = clampf((lp * 0.65 + tone) * env, -1.0, 1.0)
		&"hurt":
			var n: int = int(SAMPLE_RATE * 0.22)
			out.resize(n)
			for i: int in range(n):
				var t: float = float(i) / float(SAMPLE_RATE)
				var env: float = exp(-t * 15.0)
				var thud: float = sin(TAU * lerpf(160.0, 62.0, minf(1.0, t * 5.0)) * t) * 0.72
				var grit: float = rng.randf_range(-0.35, 0.35) * exp(-t * 28.0)
				out[i] = clampf((thud + grit) * env, -1.0, 1.0)
		&"downed":
			var n: int = int(SAMPLE_RATE * 0.48)
			out.resize(n)
			for i: int in range(n):
				var t: float = float(i) / float(SAMPLE_RATE)
				var freq: float = 510.0 if t < 0.20 else 300.0
				var env: float = exp(-fmod(t, 0.24) * 9.0)
				out[i] = clampf(sin(TAU * freq * t) * 0.45 * env, -1.0, 1.0)
		&"water_enter":
			var n: int = int(SAMPLE_RATE * 0.55)
			out.resize(n)
			var lp: float = 0.0
			for i: int in range(n):
				var t: float = float(i) / float(SAMPLE_RATE)
				var env: float = sin(PI * minf(1.0, t / 0.14)) * exp(-t * 4.5)
				lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.14)
				var thump: float = sin(TAU * lerpf(190.0, 52.0, minf(1.0, t * 4.0)) * t) * 0.45 * exp(-t * 10.0)
				var bubble: float = sin(TAU * (360.0 + 180.0 * sin(t * 28.0)) * t) * 0.18 * exp(-t * 5.0)
				out[i] = clampf((lp * 0.72 + thump + bubble) * env, -1.0, 1.0)
		&"water_exit":
			var n: int = int(SAMPLE_RATE * 0.36)
			out.resize(n)
			var lp: float = 0.0
			for i: int in range(n):
				var t: float = float(i) / float(SAMPLE_RATE)
				var env: float = exp(-t * 7.0)
				lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.28)
				var swoosh: float = sin(TAU * lerpf(160.0, 420.0, t / 0.36) * t) * 0.22
				out[i] = clampf((lp * 0.65 + swoosh) * env, -1.0, 1.0)
		&"underwater_hum":
			var n: int = int(SAMPLE_RATE * 1.2)
			out.resize(n)
			var lp: float = 0.0
			for i: int in range(n):
				var t: float = float(i) / float(SAMPLE_RATE)
				lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.05)
				var sub_rumble: float = sin(TAU * 42.0 * t) * 0.22 + sin(TAU * 63.0 * t) * 0.12
				out[i] = clampf((lp * 0.55 + sub_rumble) * 0.65, -1.0, 1.0)
		_:
			# &"revive"
			var n: int = int(SAMPLE_RATE * 0.44)
			out.resize(n)
			for i: int in range(n):
				var t: float = float(i) / float(SAMPLE_RATE)
				var freq: float = 440.0 if t < 0.14 else (660.0 if t < 0.28 else 880.0)
				var env: float = exp(-fmod(t, 0.15) * 10.0)
				out[i] = clampf(sin(TAU * freq * t) * 0.42 * env, -1.0, 1.0)
	return out
