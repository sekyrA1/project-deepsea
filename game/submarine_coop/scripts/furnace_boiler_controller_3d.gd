class_name FurnaceBoilerController3D
extends Node3D
## Controlador completo da Fornalha / Caldeira a Vapor do submarino:
## - Ligar / Desligar a fornalha via alavanca de ignição
## - Combustível (carvão) alimentando geração contínua de vapor e calor
## - Sistema de refrigeração / alívio de pressão por válvula com VFX de vapor
## - Consequências de superaquecimento e superpressão (vazamentos, dano ao casco, desligamento de emergência)
## - Ponteiros analógicos reais (Pressão, Temperatura e Combustível)
## - Áudio procedural 3D, VFX, queimadura de proximidade e sincronização Host-autoritativa Co-op

enum OverheatStage {
	NORMAL = 0,
	OVERHEATING = 1,
	CRITICAL = 2,
}

enum FurnaceEvent {
	COAL_FED = 0,
	COOLING = 1,
	OVERHEAT_SURGE = 2,
}

@export_group("Referências da Máquina")
@export var ignition_interactable: Interactable3D
@export var cooling_interactable: Interactable3D
@export var feed_interactable: Interactable3D
@export var drop_receptor: DropReceptorArea3D
@export var ignition_lever_pivot: Node3D
@export var cooling_valve_pivot: Node3D
@export var temperature_gauge: Node3D
@export var fuel_gauge: Node3D
@export var firebox_glow_mesh: MeshInstance3D
@export var fire_light: OmniLight3D
@export var warning_light: OmniLight3D
@export var embers_particles: GPUParticles3D
@export var flame_particles: GPUParticles3D
@export var cooling_steam_particles: GPUParticles3D
@export var overheat_steam_particles: GPUParticles3D
@export var overheat_sparks_particles: GPUParticles3D
@export var coal_feed_burst_particles: GPUParticles3D
@export var burn_shock_particles: GPUParticles3D
@export var proximity_heat_area: Area3D

@export_group("Áudio 3D")
@export var hum_sound: SpatialSoundEmitter3D
@export var overheat_hiss_sound: SpatialSoundEmitter3D
@export var alarm_sound: SpatialSoundEmitter3D
@export var ignition_sound: SpatialSoundEmitter3D
@export var valve_sound: SpatialSoundEmitter3D
@export var cooling_hiss_sound: SpatialSoundEmitter3D
@export var burn_sound: SpatialSoundEmitter3D

@export_group("Parâmetros Térmicos e Pressão")
@export var start_ignited: bool = true
@export var start_fuel_ratio: float = 0.70
@export var start_temperature_ratio: float = 0.06
@export var start_cooling_timer: float = 5.0
@export var fuel_burn_per_sec: float = 0.008
@export var coal_feed_fuel_gain: float = 0.42
@export var steam_gen_per_sec: float = 1.15
@export var heat_rise_per_sec: float = 0.011
@export var passive_cool_per_sec: float = 0.045
@export var cooling_duration_sec: float = 7.0
@export var cooling_temp_drop_per_sec: float = 0.28
@export var cooling_steam_vent_per_sec: float = 11.5
@export var overheat_threshold: float = 0.80
@export var critical_threshold: float = 0.94
@export var proximity_burn_cooldown: float = 0.85
@export var sync_interval: float = 0.08

var is_ignited: bool = true
var fuel_ratio: float = 0.65
var temperature_ratio: float = 0.25
var ambient_heat_multiplier: float = 1.0
var _cooling_timer: float = 0.0
var _overheat_damage_timer: float = 0.0
var _burn_cooldowns: Dictionary = {} # int instance_id -> float remaining
var _time: float = 0.0
var _steam_container: ResourceContainerNode = null
var _impact_propagator: CraftImpactPropagator3D = null
var _temp_needle_anim: ProceduralPartAnimator3D = null
var _fuel_needle_anim: ProceduralPartAnimator3D = null
var _steam_boost_modifier: ResourceModifierNode = null
var _whoosh_sound: SpatialSoundEmitter3D = null
var _fire_mat: StandardMaterial3D = null
var _fire_shader_mat: ShaderMaterial = null
var _is_hissing: bool = false
var _is_humming: bool = false
var _is_alarming: bool = false
var _fire_shader_ignited: float = 1.0
var _overheat_stage: int = OverheatStage.NORMAL
var _synced_steam_ratio: float = 0.0
var _sync_timer: float = 0.0
var _local_whoosh_until: float = -1.0
var _requested_initial_sync: bool = false


func _ready() -> void:
	add_to_group(&"furnace_controllers")
	is_ignited = start_ignited
	fuel_ratio = clampf(start_fuel_ratio, 0.0, 1.0)
	temperature_ratio = clampf(start_temperature_ratio, 0.02, 0.20)
	_cooling_timer = maxf(0.0, start_cooling_timer)
	_fire_shader_ignited = 1.0 if (is_ignited and fuel_ratio > 0.005) else 0.0
	_overheat_stage = _compute_overheat_stage(0.0)

	if firebox_glow_mesh != null:
		if firebox_glow_mesh.material_override is ShaderMaterial:
			_fire_shader_mat = (firebox_glow_mesh.material_override as ShaderMaterial).duplicate() as ShaderMaterial
			firebox_glow_mesh.material_override = _fire_shader_mat
		elif firebox_glow_mesh.material_override is StandardMaterial3D:
			_fire_mat = (firebox_glow_mesh.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
			firebox_glow_mesh.material_override = _fire_mat

	_steam_boost_modifier = get_node_or_null("SteamBoostModifier") as ResourceModifierNode
	_whoosh_sound = get_node_or_null("FurnaceWhooshSound") as SpatialSoundEmitter3D

	_setup_gauge_animators()
	_connect_interactions()
	_sync_receptor_authority()
	_update_prompts()
	_update_visuals(0.016)
	call_deferred(&"_request_initial_sync_if_client")


func _setup_gauge_animators() -> void:
	if temperature_gauge != null:
		_temp_needle_anim = temperature_gauge.get_node_or_null("NeedleAnimator") as ProceduralPartAnimator3D
		if _temp_needle_anim != null:
			_temp_needle_anim.bind_resource_id = &""
	if fuel_gauge != null:
		_fuel_needle_anim = fuel_gauge.get_node_or_null("NeedleAnimator") as ProceduralPartAnimator3D
		if _fuel_needle_anim != null:
			_fuel_needle_anim.bind_resource_id = &""


func _connect_interactions() -> void:
	if ignition_interactable != null:
		ignition_interactable.set_meta(&"_custom_coop_rpc", true)
		if not ignition_interactable.interaction_completed.is_connected(_on_ignition_toggled):
			ignition_interactable.interaction_completed.connect(_on_ignition_toggled)
	if cooling_interactable != null:
		cooling_interactable.set_meta(&"_custom_coop_rpc", true)
		if not cooling_interactable.interaction_completed.is_connected(_on_cooling_triggered):
			cooling_interactable.interaction_completed.connect(_on_cooling_triggered)
	if feed_interactable != null:
		feed_interactable.set_meta(&"_custom_coop_rpc", true)
		if not feed_interactable.interaction_completed.is_connected(_on_coal_fed):
			feed_interactable.interaction_completed.connect(_on_coal_fed)
	if drop_receptor != null and not drop_receptor.item_received.is_connected(_on_coal_fed):
		drop_receptor.item_received.connect(_on_coal_fed)


func _sync_receptor_authority() -> void:
	var is_auth: bool = _is_server_authority()
	if drop_receptor != null and drop_receptor.monitoring != is_auth:
		drop_receptor.monitoring = is_auth


func _request_initial_sync_if_client() -> void:
	if _requested_initial_sync:
		return
	if _can_send_rpc_to_server():
		_requested_initial_sync = true
		_rpc_request_furnace_sync.rpc_id(1)


func _resolve_craft_nodes() -> void:
	if _steam_container != null and is_instance_valid(_steam_container):
		return
	if not is_inside_tree():
		return
	for n: Node in get_tree().get_nodes_in_group(&"resource_containers"):
		if n is ResourceContainerNode and (n as ResourceContainerNode).resource_id == &"steam":
			_steam_container = n as ResourceContainerNode
			break
	var parent_body: Node = _find_parent_craft_body()
	if parent_body != null:
		var prop: Node = parent_body.find_child("CraftImpactPropagator3D", true, false)
		if prop is CraftImpactPropagator3D:
			_impact_propagator = prop as CraftImpactPropagator3D


func _find_parent_craft_body() -> Node:
	var cur: Node = get_parent()
	while cur != null:
		if cur.is_in_group(&"craft_bodies"):
			return cur
		cur = cur.get_parent()
	return null


func _is_server_authority() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()


func _has_network_peers() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return false
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return false
	return not multiplayer.get_peers().is_empty()


func _can_send_rpc_to_server() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return false
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return false
	if multiplayer.is_server():
		return false
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func _on_ignition_toggled(_interactor: Node = null) -> void:
	if not _is_server_authority():
		if _can_send_rpc_to_server():
			_rpc_request_toggle_ignition.rpc_id(1)
		return
	_rpc_request_toggle_ignition()


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_toggle_ignition() -> void:
	if not _is_server_authority():
		return
	set_ignited(not is_ignited)


func set_ignited(enabled: bool) -> void:
	if not _is_server_authority():
		if _can_send_rpc_to_server() and is_ignited != enabled:
			_rpc_request_toggle_ignition.rpc_id(1)
		return
	if is_ignited == enabled:
		return
	is_ignited = enabled
	if ignition_sound != null:
		ignition_sound.play_sfx()
	if is_ignited and fuel_ratio > 0.02 and _temp_needle_anim != null:
		temperature_ratio = maxf(temperature_ratio, 0.16)
	_overheat_stage = _compute_overheat_stage(_get_steam_ratio_authoritative())
	_update_prompts()
	_broadcast_state_reliable(false)


func _on_cooling_triggered(_interactor: Node = null) -> void:
	if not _is_server_authority():
		if _can_send_rpc_to_server():
			_rpc_request_activate_cooling.rpc_id(1)
		return
	_rpc_request_activate_cooling()


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_activate_cooling() -> void:
	if not _is_server_authority():
		return
	activate_cooling()


func activate_cooling() -> void:
	if not _is_server_authority():
		if _can_send_rpc_to_server():
			_rpc_request_activate_cooling.rpc_id(1)
		return
	_cooling_timer = cooling_duration_sec
	if valve_sound != null:
		valve_sound.play_sfx()
	if cooling_hiss_sound != null:
		cooling_hiss_sound.play_sfx()
	_broadcast_state_reliable(false)
	if _has_network_peers():
		_rpc_notify_furnace_event.rpc(FurnaceEvent.COOLING, multiplayer.get_unique_id())


func _on_coal_fed(arg: Variant = null) -> void:
	if arg is Grabbable3D:
		if not _is_server_authority():
			return
		_apply_coal_feed_authoritative(false, 0)
		return

	if not _is_server_authority():
		_local_whoosh_until = _time + 0.35
		if arg is Node:
			var hand: PhysicsHandHolder3D = _extract_hand_holder(arg as Node)
			if hand != null:
				_sync_client_active_slot(hand.active_slot)
		if _can_send_rpc_to_server():
			_rpc_request_feed_coal.rpc_id(1)
		return
	_apply_coal_feed_authoritative(false, 0)


func _sync_client_active_slot(slot_idx: int) -> void:
	if not is_inside_tree():
		return
	for sync_node: Node in get_tree().get_nodes_in_group(&"coop_item_syncs"):
		if sync_node.has_method(&"client_request_select_slot"):
			sync_node.call(&"client_request_select_slot", slot_idx)
			break


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_feed_coal() -> void:
	if not _is_server_authority():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var my_id: int = multiplayer.get_unique_id()
	if sender_id > 0 and sender_id != my_id:
		var sender_player: Node = _find_player_by_peer_id(sender_id)
		if sender_player != null:
			var sender_hand: PhysicsHandHolder3D = _extract_hand_holder(sender_player)
			if sender_hand == null or not sender_hand.has_held_tag(&"fuel"):
				return
			sender_hand.consume_current_item()
			call_deferred(&"_flush_item_sync")
		elif not get_tree().get_nodes_in_group(&"players").is_empty():
			return
	_apply_coal_feed_authoritative(true, sender_id)


func _apply_coal_feed_authoritative(trigger_scene_extras: bool, origin_peer_id: int) -> void:
	fuel_ratio = clampf(fuel_ratio + coal_feed_fuel_gain, 0.0, 1.0)
	if is_ignited:
		temperature_ratio = clampf(temperature_ratio + 0.09, 0.0, 1.0)
		if coal_feed_burst_particles != null:
			coal_feed_burst_particles.restart()
			coal_feed_burst_particles.emitting = true
	if trigger_scene_extras:
		if _steam_boost_modifier != null:
			_steam_boost_modifier.trigger_instant_burst()
		if _whoosh_sound != null:
			_whoosh_sound.play_sfx_arg()
	_overheat_stage = _compute_overheat_stage(_get_steam_ratio_authoritative())
	_update_prompts()
	_broadcast_state_reliable(false)
	if _has_network_peers():
		_rpc_notify_furnace_event.rpc(FurnaceEvent.COAL_FED, origin_peer_id)


func _flush_item_sync() -> void:
	if not is_inside_tree():
		return
	for sync_node: Node in get_tree().get_nodes_in_group(&"coop_item_syncs"):
		if sync_node.has_method(&"_broadcast_items_state"):
			sync_node.call(&"_broadcast_items_state")


func _find_player_by_peer_id(peer_id: int) -> Node:
	if not is_inside_tree() or peer_id <= 0:
		return null
	var expected_name: String = "Player_%d" % peer_id
	for p: Node in get_tree().get_nodes_in_group(&"players"):
		if not is_instance_valid(p):
			continue
		if p.name == expected_name or p.get_multiplayer_authority() == peer_id:
			return p
	return null


func _extract_hand_holder(interactor: Node) -> PhysicsHandHolder3D:
	if interactor == null:
		return null
	if "hand_holder" in interactor:
		var hh: Variant = interactor.get("hand_holder")
		if hh is PhysicsHandHolder3D:
			return hh as PhysicsHandHolder3D
	for child: Node in interactor.find_children("*", "PhysicsHandHolder3D", true, false):
		if child is PhysicsHandHolder3D:
			return child as PhysicsHandHolder3D
	return null


func _process(delta: float) -> void:
	_time += delta
	_resolve_craft_nodes()
	_sync_receptor_authority()

	if _is_server_authority():
		_step_thermal_and_pressure(delta)
		_step_periodic_network_sync(delta)
	else:
		if _cooling_timer > 0.0:
			_cooling_timer = maxf(0.0, _cooling_timer - delta)

	_step_proximity_burn(delta)
	_update_visuals(delta)
	_update_audio()


func set_ambient_heat_multiplier(mult: float) -> void:
	ambient_heat_multiplier = clampf(mult, 0.5, 2.5)


func _step_thermal_and_pressure(delta: float) -> void:
	var active_fire: bool = is_ignited and fuel_ratio > 0.005

	if active_fire:
		fuel_ratio = maxf(0.0, fuel_ratio - fuel_burn_per_sec * delta)
		# Calor sobe proporcional à queima e ao calor ambiental do bioma (ex: Fossa Termovulcânica)
		temperature_ratio = clampf(temperature_ratio + heat_rise_per_sec * ambient_heat_multiplier * delta, 0.0, 1.0)
		# Gera vapor contínuo no tanque do submarino (menos eficiente se superaquecida)
		if _steam_container != null:
			var efficiency: float = 1.0 if temperature_ratio < critical_threshold else 0.55
			_steam_container.add_amount(steam_gen_per_sec * efficiency * delta)
	else:
		# Esfriamento natural quando desligada ou sem carvão
		temperature_ratio = maxf(0.02, temperature_ratio - passive_cool_per_sec * delta)

	if _cooling_timer > 0.0:
		_cooling_timer = maxf(0.0, _cooling_timer - delta)
		temperature_ratio = maxf(0.05, temperature_ratio - cooling_temp_drop_per_sec * delta)
		if _steam_container != null and _steam_container.get_ratio() > 0.25:
			_steam_container.add_amount(-cooling_steam_vent_per_sec * delta)

	# Consequências de superaquecimento / superpressão
	var steam_ratio: float = _get_steam_ratio_authoritative()
	var prev_stage: int = _overheat_stage
	_overheat_stage = _compute_overheat_stage(steam_ratio)
	var is_critical: bool = (_overheat_stage == OverheatStage.CRITICAL)
	if is_critical and is_ignited:
		_overheat_damage_timer += delta
		if _overheat_damage_timer >= 8.0:
			_overheat_damage_timer = 0.0
			_apply_overheat_consequence()
	else:
		_overheat_damage_timer = maxf(0.0, _overheat_damage_timer - delta * 1.5)

	if _overheat_stage != prev_stage:
		_broadcast_state_reliable(false)


func _apply_overheat_consequence() -> void:
	if _impact_propagator != null:
		_impact_propagator.trigger_impact(Vector3.UP, 1.5)
	if cooling_hiss_sound != null:
		cooling_hiss_sound.play_sfx()
	if overheat_sparks_particles != null:
		overheat_sparks_particles.restart()
		overheat_sparks_particles.emitting = true
	if burn_shock_particles != null:
		burn_shock_particles.restart()
		burn_shock_particles.emitting = true
	# Alívio violento de válvula de segurança ao estourar junta
	temperature_ratio = maxf(0.68, temperature_ratio - 0.16)
	if _steam_container != null:
		_steam_container.add_amount(-12.0)
	_overheat_stage = _compute_overheat_stage(_get_steam_ratio_authoritative())
	_broadcast_state_reliable(false)
	if _has_network_peers():
		_rpc_notify_furnace_event.rpc(FurnaceEvent.OVERHEAT_SURGE, multiplayer.get_unique_id())


func _step_periodic_network_sync(delta: float) -> void:
	if not _has_network_peers():
		_sync_timer = 0.0
		return
	_sync_timer += delta
	if _sync_timer >= sync_interval:
		_sync_timer = 0.0
		var steam_ratio: float = _get_steam_ratio_authoritative()
		_rpc_sync_furnace_state.rpc(
			is_ignited,
			fuel_ratio,
			temperature_ratio,
			_cooling_timer,
			_overheat_stage,
			steam_ratio
		)


func _broadcast_state_reliable(is_initial: bool) -> void:
	if not _is_server_authority() or not _has_network_peers():
		return
	var steam_ratio: float = _get_steam_ratio_authoritative()
	_rpc_apply_furnace_state.rpc(
		is_ignited,
		fuel_ratio,
		temperature_ratio,
		_cooling_timer,
		_overheat_stage,
		steam_ratio,
		is_initial
	)


func sync_to_peer(peer_id: int) -> void:
	if not _is_server_authority() or not _has_network_peers() or peer_id <= 0:
		return
	var steam_ratio: float = _get_steam_ratio_authoritative()
	_overheat_stage = _compute_overheat_stage(steam_ratio)
	_rpc_apply_furnace_state.rpc_id(
		peer_id,
		is_ignited,
		fuel_ratio,
		temperature_ratio,
		_cooling_timer,
		_overheat_stage,
		steam_ratio,
		true
	)


func get_sync_state() -> Dictionary:
	var steam_ratio: float = _get_steam_ratio_authoritative()
	return {
		"is_ignited": is_ignited,
		"fuel_ratio": fuel_ratio,
		"temperature_ratio": temperature_ratio,
		"cooling_timer": _cooling_timer,
		"overheat_stage": _compute_overheat_stage(steam_ratio),
		"steam_ratio": steam_ratio,
	}


func apply_sync_state(state: Dictionary, is_initial: bool = false) -> void:
	_apply_replicated_state(
		bool(state.get("is_ignited", is_ignited)),
		float(state.get("fuel_ratio", fuel_ratio)),
		float(state.get("temperature_ratio", temperature_ratio)),
		float(state.get("cooling_timer", _cooling_timer)),
		int(state.get("overheat_stage", _overheat_stage)),
		float(state.get("steam_ratio", _synced_steam_ratio)),
		is_initial
	)


@rpc("any_peer", "reliable")
func _rpc_request_furnace_sync() -> void:
	if not _is_server_authority():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id > 0:
		sync_to_peer(sender_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_furnace_state(
	ignited: bool,
	fuel: float,
	temp: float,
	cool_rem: float,
	stage: int,
	steam_ratio: float,
	is_initial: bool
) -> void:
	if _is_server_authority():
		return
	_apply_replicated_state(ignited, fuel, temp, cool_rem, stage, steam_ratio, is_initial)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_furnace_state(
	ignited: bool,
	fuel: float,
	temp: float,
	cool_rem: float,
	stage: int,
	steam_ratio: float
) -> void:
	if _is_server_authority():
		return
	_apply_replicated_state(ignited, fuel, temp, cool_rem, stage, steam_ratio, false)


@rpc("authority", "call_remote", "reliable")
func _rpc_notify_furnace_event(event_type: int, origin_peer_id: int) -> void:
	if _is_server_authority():
		return
	match event_type:
		FurnaceEvent.COAL_FED:
			if is_ignited and coal_feed_burst_particles != null:
				coal_feed_burst_particles.restart()
				coal_feed_burst_particles.emitting = true
			var my_id: int = multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 0
			if _whoosh_sound != null and (origin_peer_id != my_id or _time > _local_whoosh_until):
				_whoosh_sound.play_sfx_arg()
		FurnaceEvent.COOLING:
			_cooling_timer = cooling_duration_sec
			if valve_sound != null:
				valve_sound.play_sfx()
			if cooling_hiss_sound != null:
				cooling_hiss_sound.play_sfx()
		FurnaceEvent.OVERHEAT_SURGE:
			if cooling_hiss_sound != null:
				cooling_hiss_sound.play_sfx()
			if overheat_sparks_particles != null:
				overheat_sparks_particles.restart()
				overheat_sparks_particles.emitting = true
			if burn_shock_particles != null:
				burn_shock_particles.restart()
				burn_shock_particles.emitting = true


func _apply_replicated_state(
	ignited: bool,
	fuel: float,
	temp: float,
	cool_rem: float,
	stage: int,
	steam_ratio: float,
	is_initial: bool
) -> void:
	var prev_ignited: bool = is_ignited
	is_ignited = ignited
	fuel_ratio = clampf(fuel, 0.0, 1.0)
	temperature_ratio = clampf(temp, 0.0, 1.0)
	_cooling_timer = maxf(0.0, cool_rem)
	_overheat_stage = clampi(stage, OverheatStage.NORMAL, OverheatStage.CRITICAL)
	_synced_steam_ratio = clampf(steam_ratio, 0.0, 1.0)
	if is_initial:
		_fire_shader_ignited = 1.0 if (is_ignited and fuel_ratio > 0.005) else 0.0
	if prev_ignited != is_ignited:
		if not is_initial and ignition_sound != null:
			ignition_sound.play_sfx()
		_update_prompts()
	_update_visuals(0.016)
	_update_audio()


func _get_steam_ratio_authoritative() -> float:
	if _steam_container != null and is_instance_valid(_steam_container):
		return _steam_container.get_ratio()
	return _synced_steam_ratio


func _compute_overheat_stage(steam_ratio: float) -> int:
	if not is_ignited:
		return OverheatStage.NORMAL
	if temperature_ratio >= critical_threshold or steam_ratio >= 0.90:
		return OverheatStage.CRITICAL
	if temperature_ratio >= overheat_threshold or steam_ratio >= 0.78:
		return OverheatStage.OVERHEATING
	return OverheatStage.NORMAL


func _step_proximity_burn(delta: float) -> void:
	for pid: Variant in _burn_cooldowns.keys():
		var rem: float = float(_burn_cooldowns[pid]) - delta
		if rem <= 0.0:
			_burn_cooldowns.erase(pid)
		else:
			_burn_cooldowns[pid] = rem

	if proximity_heat_area == null or temperature_ratio < 0.25 or not is_ignited:
		return

	for body: Node3D in proximity_heat_area.get_overlapping_bodies():
		if not is_instance_valid(body) or not (body is Node3D):
			continue
		if not body.is_in_group(&"players") and not body.has_method(&"apply_external_jolt"):
			continue
		var bid: int = body.get_instance_id()
		if _burn_cooldowns.has(bid):
			continue
		_burn_cooldowns[bid] = proximity_burn_cooldown

		var body_node: Node3D = body as Node3D
		var away: Vector3 = body_node.global_position - global_position
		away.y = 0.0
		if away.length_squared() < 0.0001:
			away = -global_transform.basis.z
		away = away.normalized()

		var heat_scale: float = clampf(0.5 + temperature_ratio * 0.85, 0.5, 1.35)
		var is_local_player_auth: bool = (
			not multiplayer.has_multiplayer_peer()
			or multiplayer.multiplayer_peer is OfflineMultiplayerPeer
			or body.is_multiplayer_authority()
		)
		if is_local_player_auth:
			if body.has_method(&"apply_external_jolt"):
				body.call(&"apply_external_jolt", (away * 4.4 + Vector3.UP * 1.45) * heat_scale, 0.52 * heat_scale, false)
			var hc: Node = body.get_node_or_null("HealthComponent")
			if hc != null and hc.has_method(&"take_damage"):
				hc.call(&"take_damage", 12.0 * heat_scale)
			elif body.has_method(&"take_damage"):
				body.call(&"take_damage", 12.0 * heat_scale, "Calor da Fornalha")
		if burn_sound != null:
			burn_sound.play_sfx()
		if burn_shock_particles != null:
			burn_shock_particles.restart()
			burn_shock_particles.emitting = true


func _update_visuals(delta: float) -> void:
	var active_fire: bool = is_ignited and fuel_ratio > 0.005
	var steam_ratio: float = _get_steam_ratio_authoritative()
	var flicker: float = 0.88 + 0.12 * sin(_time * 17.0) * cos(_time * 11.3)

	if fire_light != null:
		var target_energy: float = (1.4 + temperature_ratio * 2.2) * flicker if active_fire else 0.0
		fire_light.light_energy = lerpf(fire_light.light_energy, target_energy, clampf(delta * 10.0, 0.0, 1.0))

	if _fire_shader_mat != null:
		var target_ig: float = 1.0 if active_fire else 0.0
		_fire_shader_ignited = lerpf(_fire_shader_ignited, target_ig, clampf(delta * 7.0, 0.0, 1.0))
		_fire_shader_mat.set_shader_parameter(&"heat_intensity", clampf(0.35 + temperature_ratio * 1.15, 0.2, 1.5))
		_fire_shader_mat.set_shader_parameter(&"ignited", _fire_shader_ignited)
	elif _fire_mat != null:
		var target_em: float = (1.8 + temperature_ratio * 2.8) * flicker if active_fire else 0.05
		_fire_mat.emission_energy_multiplier = lerpf(_fire_mat.emission_energy_multiplier, target_em, clampf(delta * 10.0, 0.0, 1.0))

	if flame_particles != null:
		flame_particles.emitting = active_fire
		flame_particles.amount_ratio = clampf(0.45 + temperature_ratio * 0.55, 0.35, 1.0) if active_fire else 0.0

	if embers_particles != null:
		embers_particles.emitting = active_fire
		embers_particles.amount_ratio = clampf(0.35 + temperature_ratio * 0.65, 0.25, 1.0) if active_fire else 0.0

	if cooling_steam_particles != null:
		cooling_steam_particles.emitting = _cooling_timer > 0.0

	var stage: int = _compute_overheat_stage(steam_ratio) if _is_server_authority() else _overheat_stage
	var is_overheating: bool = stage >= OverheatStage.OVERHEATING
	var is_critical: bool = stage >= OverheatStage.CRITICAL
	if overheat_steam_particles != null:
		overheat_steam_particles.emitting = is_overheating and is_ignited
	if overheat_sparks_particles != null:
		overheat_sparks_particles.emitting = is_critical and is_ignited

	if warning_light != null:
		if is_overheating and is_ignited:
			var blink_speed: float = 14.0 if is_critical else 6.5
			warning_light.light_energy = 2.8 if sin(_time * blink_speed) > 0.0 else 0.15
		else:
			warning_light.light_energy = 0.0

	if ignition_lever_pivot != null:
		var target_lever_x: float = -34.0 if is_ignited else 34.0
		ignition_lever_pivot.rotation_degrees.x = lerpf(
			ignition_lever_pivot.rotation_degrees.x,
			target_lever_x,
			clampf(delta * 12.0, 0.0, 1.0)
		)

	if cooling_valve_pivot != null and _cooling_timer > 0.0:
		cooling_valve_pivot.rotate_z(280.0 * delta)

	if _temp_needle_anim != null:
		_temp_needle_anim.set_ratio(temperature_ratio)
	if _fuel_needle_anim != null:
		_fuel_needle_anim.set_ratio(fuel_ratio)


func _update_audio() -> void:
	var active_fire: bool = is_ignited and fuel_ratio > 0.005
	if hum_sound != null:
		if active_fire and not _is_humming:
			hum_sound.start_loop()
			_is_humming = true
		elif not active_fire and _is_humming:
			hum_sound.stop_loop()
			_is_humming = false
		if _is_humming:
			hum_sound.pitch_scale = 0.85 + temperature_ratio * 0.45

	var steam_ratio: float = _get_steam_ratio_authoritative()
	var stage: int = _compute_overheat_stage(steam_ratio) if _is_server_authority() else _overheat_stage
	var need_hiss: bool = is_ignited and stage >= OverheatStage.OVERHEATING
	if overheat_hiss_sound != null:
		if need_hiss and not _is_hissing:
			overheat_hiss_sound.start_loop()
			_is_hissing = true
		elif not need_hiss and _is_hissing:
			overheat_hiss_sound.stop_loop()
			_is_hissing = false

	var need_alarm: bool = is_ignited and stage >= OverheatStage.CRITICAL
	if alarm_sound != null:
		if need_alarm and not _is_alarming:
			alarm_sound.start_loop()
			_is_alarming = true
		elif not need_alarm and _is_alarming:
			alarm_sound.stop_loop()
			_is_alarming = false


func _update_prompts() -> void:
	if ignition_interactable != null:
		ignition_interactable.action_prompt = "Desligar Fornalha" if is_ignited else "Ligar Fornalha"
	if cooling_interactable != null:
		cooling_interactable.action_prompt = "Refrigerar Caldeira (Aliviar Pressão)"
