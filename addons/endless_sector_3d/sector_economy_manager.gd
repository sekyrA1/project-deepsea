class_name SectorEconomyManager
extends Node
## Gerencia economia da tripulação, progresso de estação/setor e upgrades de armas e veículo.

signal credits_changed(total_credits: int, delta: int, reason: String)
signal sector_changed(new_sector: int)
signal upgrade_purchased(upgrade_id: StringName, level: int)

@export var starting_credits: int = 30
@export var session_manager: CoopSessionManager

var scrap_credits: int = 30
var sector_index: int = 1
var bosses_defeated: int = 0
var radar_range_bonus: float = 0.0
var cannon_damage_bonus: float = 0.0
var weapon_damage_bonus: float = 0.0
var radar_upgrade_level: int = 0
var cannon_upgrade_level: int = 0
var weapon_upgrade_level: int = 0
var hull_upgrade_level: int = 0


func _ready() -> void:
	add_to_group(&"economy_managers")
	scrap_credits = maxi(0, starting_credits)
	if session_manager == null:
		var sm_list := get_tree().get_nodes_in_group(&"session_managers")
		if not sm_list.is_empty():
			session_manager = sm_list[0] as CoopSessionManager
	if session_manager != null and not session_manager.peer_joined.is_connected(_on_peer_joined):
		session_manager.peer_joined.connect(_on_peer_joined)


func _on_peer_joined(peer_id: int) -> void:
	if not _is_authoritative() or not _has_network_peers():
		return
	_rpc_sync_economy_state.rpc_id(
		peer_id,
		scrap_credits,
		sector_index,
		bosses_defeated,
		radar_range_bonus,
		cannon_damage_bonus,
		weapon_damage_bonus,
		radar_upgrade_level,
		cannon_upgrade_level,
		weapon_upgrade_level,
		hull_upgrade_level,
		0,
		""
	)


func add_credits(amount: int, reason: String = "") -> void:
	if amount == 0 or not _is_authoritative():
		return
	scrap_credits = maxi(0, scrap_credits + amount)
	credits_changed.emit(scrap_credits, amount, reason)
	_broadcast_state(amount, reason)


func try_spend(cost: int, reason: String = "") -> bool:
	if not _is_authoritative() or cost < 0 or scrap_credits < cost:
		return false
	scrap_credits -= cost
	credits_changed.emit(scrap_credits, -cost, reason)
	_broadcast_state(-cost, reason)
	return true


func evaluate_grabbable_value(grabbable: Grabbable3D) -> int:
	if grabbable == null:
		return 0
	if grabbable.has_method(&"is_fragile") and grabbable.is_fragile() and grabbable.current_loot_health <= 0.0:
		return 0

	var base_val := 0
	if grabbable.definition != null and grabbable.definition.base_value > 0:
		base_val = grabbable.definition.base_value
	elif "fallback_base_value" in grabbable and int(grabbable.get("fallback_base_value")) > 0:
		base_val = int(grabbable.get("fallback_base_value"))
	elif grabbable.has_tag(&"boss_trophy"):
		base_val = 45
	elif grabbable.has_tag(&"abyssal_crystal"):
		base_val = 40
	elif grabbable.has_tag(&"currency_scrap"):
		base_val = 25
	elif grabbable.has_tag(&"fish"):
		base_val = 20
	elif grabbable.has_tag(&"material") or grabbable.has_tag(&"loot"):
		base_val = 15
	elif grabbable.has_tag(&"hull_repair_kit"):
		base_val = 10
	elif grabbable.has_tag(&"fuel"):
		base_val = 5

	if base_val <= 0:
		return 0
	if grabbable.has_method(&"is_fragile") and grabbable.is_fragile():
		var mult := grabbable.get_value_multiplier()
		return maxi(1, roundi(float(base_val) * mult))
	return base_val


func deposit_grabbable(grabbable: Grabbable3D) -> int:
	var val := evaluate_grabbable_value(grabbable)
	if val > 0:
		var item_name := grabbable.get_display_name()
		add_credits(val, "Venda: %s" % item_name)
	return val


func advance_sector(boss_bonus: int = 0) -> void:
	if not _is_authoritative():
		return
	sector_index += 1
	bosses_defeated += 1
	if boss_bonus > 0:
		scrap_credits = maxi(0, scrap_credits + boss_bonus)
		credits_changed.emit(scrap_credits, boss_bonus, "Estação %02d alcançada!" % sector_index)
	sector_changed.emit(sector_index)
	_broadcast_state(boss_bonus, "Estação %02d" % sector_index)


func apply_sonar_cannon_upgrade() -> void:
	apply_weapon_upgrade(8.0, 25.0)
	radar_upgrade_level += 1
	radar_range_bonus += 40.0
	for sc in get_tree().get_nodes_in_group(&"sonar_scanners"):
		if sc is SonarScanner3D:
			(sc as SonarScanner3D).range_changed.emit((sc as SonarScanner3D).get_effective_range())
	upgrade_purchased.emit(&"sonar_cannon", radar_upgrade_level)
	_broadcast_state(0, "")


func apply_weapon_upgrade(weapon_dmg_step: float = 8.0, cannon_dmg_step: float = 25.0) -> void:
	if not _is_authoritative():
		return
	weapon_upgrade_level += 1
	cannon_upgrade_level += 1
	weapon_damage_bonus += weapon_dmg_step
	cannon_damage_bonus += cannon_dmg_step
	upgrade_purchased.emit(&"weapons", weapon_upgrade_level)
	_broadcast_state(0, "")


func apply_hull_upgrade(extra_module_hp: float = 25.0, extra_radar_range: float = 40.0) -> void:
	if not _is_authoritative():
		return
	hull_upgrade_level += 1
	radar_upgrade_level += 1
	radar_range_bonus += extra_radar_range
	for th in get_tree().get_nodes_in_group(&"craft_thrusters"):
		if th is CraftThruster3D and (th as CraftThruster3D).impact_propagator != null:
			for hc in (th as CraftThruster3D).impact_propagator.breakable_modules:
				if is_instance_valid(hc):
					hc.max_health += extra_module_hp
					hc.current_health = minf(hc.max_health, hc.current_health + extra_module_hp)
					hc.health_changed.emit(hc.current_health, hc.max_health, hc.get_ratio())
	for sc in get_tree().get_nodes_in_group(&"sonar_scanners"):
		if sc is SonarScanner3D:
			(sc as SonarScanner3D).range_changed.emit((sc as SonarScanner3D).get_effective_range())
	upgrade_purchased.emit(&"hull", hull_upgrade_level)
	_broadcast_state(0, "")


func _broadcast_state(delta: int, reason: String) -> void:
	if not _has_network_peers() or multiplayer.get_peers().is_empty():
		return
	_rpc_sync_economy_state.rpc(
		scrap_credits,
		sector_index,
		bosses_defeated,
		radar_range_bonus,
		cannon_damage_bonus,
		weapon_damage_bonus,
		radar_upgrade_level,
		cannon_upgrade_level,
		weapon_upgrade_level,
		hull_upgrade_level,
		delta,
		reason
	)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_economy_state(
	credits_val: int,
	sector_val: int,
	bosses_val: int,
	radar_bonus_val: float,
	cannon_bonus_val: float,
	weapon_bonus_val: float,
	radar_lvl: int,
	cannon_lvl: int,
	weapon_lvl: int,
	hull_lvl: int,
	delta: int,
	reason: String
) -> void:
	var prev_sector := sector_index
	var prev_credits := scrap_credits
	scrap_credits = credits_val
	sector_index = sector_val
	bosses_defeated = bosses_val
	radar_range_bonus = radar_bonus_val
	cannon_damage_bonus = cannon_bonus_val
	weapon_damage_bonus = weapon_bonus_val
	radar_upgrade_level = radar_lvl
	cannon_upgrade_level = cannon_lvl
	weapon_upgrade_level = weapon_lvl
	hull_upgrade_level = hull_lvl
	if credits_val != prev_credits or delta != 0:
		credits_changed.emit(scrap_credits, delta, reason)
	if sector_val != prev_sector:
		sector_changed.emit(sector_index)


func _is_authoritative() -> bool:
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
	return true
