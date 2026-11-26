class_name BunkerVendor3D
extends Node3D
## Posto comercial físico do Bunker Inicial:
## - Converte loot/peixes/cristais/sucata depositados (ou entregues na mão) em créditos compartilhados
## - Vende reparos, suprimentos utilitários (Carvão, Fita Isolante), upgrades permanentes (Armas/Casco/Radar)
## - Vende kits modulares de expansão: Kit de Casco, Kit de Janela, Kit de Propulsor e Kits de Estações Industriais realocáveis
## - Opera de forma Host-autoritativa com RPCs Client->Host e replicação de itens/estado para toda a tripulação

const CatalogScript := preload("res://game/submarine_coop/data/station_kit_catalog.gd")

const HULL_KIT_DEFAULT_PATH := "res://game/submarine_coop/items/item_hull_kit.tscn"
const THRUSTER_KIT_DEFAULT_PATH := "res://game/submarine_coop/items/item_thruster_kit.tscn"
const WINDOW_KIT_DEFAULT_PATH := "res://game/submarine_coop/items/item_window_kit.tscn"
const STATION_KIT_DEFAULT_PATH := "res://game/submarine_coop/items/item_station_kit.tscn"
const COAL_ITEM_DEFAULT_PATH := "res://game/submarine_coop/items/item_coal.tscn"
const DUCT_TAPE_DEFAULT_PATH := "res://game/submarine_coop/items/item_duct_tape.tscn"

const STATION_KIT_COSTS: Dictionary = {
	"res://game/submarine_coop/stations/station_coal_bin.tscn": 18,
	"res://game/submarine_coop/stations/station_bilge_pump.tscn": 22,
	"res://game/submarine_coop/stations/station_tool_rack.tscn": 24,
	"res://game/submarine_coop/stations/station_hull_rack.tscn": 26,
	"res://game/submarine_coop/stations/station_weapon_rack.tscn": 28,
	"res://game/submarine_coop/stations/station_periscope.tscn": 30,
	"res://game/submarine_coop/stations/station_helm_console.tscn": 32,
	"res://game/submarine_coop/stations/station_furnace.tscn": 38,
}

signal purchase_completed(item_kind: StringName, spawned_item: Node3D)
signal station_selection_changed(station_scene_path: String)

@export_group("Receptores e Interações")
@export var loot_receptor: DropReceptorArea3D
@export var scrap_receptor: DropReceptorArea3D
@export var repair_interactable: Interactable3D
@export var kit_interactable: Interactable3D
@export var upgrade_interactable: Interactable3D
@export var hull_upgrade_interactable: Interactable3D
@export var thruster_kit_interactable: Interactable3D
@export var window_kit_interactable: Interactable3D
@export var station_kit_interactable: Interactable3D
@export var station_cycle_interactable: Interactable3D
@export var coal_interactable: Interactable3D
@export var duct_tape_interactable: Interactable3D
@export var sell_held_interactable: Interactable3D

@export_group("Pontos de Spawn e Cenas")
@export var kit_spawn_marker: Marker3D
@export var thruster_spawn_marker: Marker3D
@export var window_spawn_marker: Marker3D
@export var station_spawn_marker: Marker3D
@export var utility_spawn_marker: Marker3D
@export var hull_kit_scene: PackedScene
@export var thruster_kit_scene: PackedScene
@export var window_kit_scene: PackedScene
@export var station_kit_scene: PackedScene
@export var coal_item_scene: PackedScene
@export var duct_tape_item_scene: PackedScene

@export_group("Visual & Áudio")
@export var vendor_sound: SpatialSoundEmitter3D
@export var credits_label: Label3D
@export var station_preview_label: Label3D
@export var station_preview_band: MeshInstance3D

@export_group("Preços (Sucata)")
@export var repair_cost: int = 20
@export var hull_kit_cost: int = 15
@export var thruster_kit_cost: int = 25
@export var window_kit_cost: int = 18
@export var coal_cost: int = 6
@export var duct_tape_cost: int = 10
@export var upgrade_cost: int = 30
@export var hull_upgrade_cost: int = 35
@export var default_station_kit_cost: int = 25

var _station_paths: Array[String] = []
var _selected_station_index: int = 0
var _spawn_stagger_idx: int = 0
var _bound_economy: SectorEconomyManager = null
var _station_preview_mat: StandardMaterial3D = null
var _requested_initial_sync: bool = false


func _ready() -> void:
	add_to_group(&"bunker_vendors")
	_ensure_fallback_scenes()
	_build_station_catalog_list()
	_connect_all_interactables()
	_sync_receptor_authority()
	_refresh_station_pedestal_ui()
	call_deferred(&"_bind_economy")
	call_deferred(&"_request_initial_sync_if_client")


func _process(_delta: float) -> void:
	_sync_receptor_authority()


func _ensure_fallback_scenes() -> void:
	if hull_kit_scene == null and ResourceLoader.exists(HULL_KIT_DEFAULT_PATH):
		hull_kit_scene = load(HULL_KIT_DEFAULT_PATH) as PackedScene
	if thruster_kit_scene == null and ResourceLoader.exists(THRUSTER_KIT_DEFAULT_PATH):
		thruster_kit_scene = load(THRUSTER_KIT_DEFAULT_PATH) as PackedScene
	if window_kit_scene == null and ResourceLoader.exists(WINDOW_KIT_DEFAULT_PATH):
		window_kit_scene = load(WINDOW_KIT_DEFAULT_PATH) as PackedScene
	if station_kit_scene == null and ResourceLoader.exists(STATION_KIT_DEFAULT_PATH):
		station_kit_scene = load(STATION_KIT_DEFAULT_PATH) as PackedScene
	if coal_item_scene == null and ResourceLoader.exists(COAL_ITEM_DEFAULT_PATH):
		coal_item_scene = load(COAL_ITEM_DEFAULT_PATH) as PackedScene
	if duct_tape_item_scene == null and ResourceLoader.exists(DUCT_TAPE_DEFAULT_PATH):
		duct_tape_item_scene = load(DUCT_TAPE_DEFAULT_PATH) as PackedScene


func _build_station_catalog_list() -> void:
	_station_paths.clear()
	for raw_key: Variant in CatalogScript.ENTRIES.keys():
		var path: String = str(raw_key)
		if not path.is_empty():
			_station_paths.append(path)
	if not _station_paths.is_empty():
		_selected_station_index = clampi(_selected_station_index, 0, _station_paths.size() - 1)


func _connect_all_interactables() -> void:
	if loot_receptor != null and not loot_receptor.item_received.is_connected(_on_item_sold):
		loot_receptor.item_received.connect(_on_item_sold)
	if scrap_receptor != null and not scrap_receptor.item_received.is_connected(_on_item_sold):
		scrap_receptor.item_received.connect(_on_item_sold)

	_setup_interactable(repair_interactable, "Reparar Casco & Vapor (%d Sucata)" % repair_cost, _on_buy_repair)
	_setup_interactable(kit_interactable, "Comprar Kit de Casco (%d Sucata)" % hull_kit_cost, _on_buy_hull_kit)
	_setup_interactable(thruster_kit_interactable, "Comprar Kit de Propulsor (%d Sucata)" % thruster_kit_cost, _on_buy_thruster_kit)
	_setup_interactable(window_kit_interactable, "Comprar Kit de Janela (%d Sucata)" % window_kit_cost, _on_buy_window_kit)
	_setup_interactable(station_kit_interactable, "Comprar Kit de Estação", _on_buy_station_kit)
	_setup_interactable(station_cycle_interactable, "Trocar Modelo de Estação", _on_cycle_station_triggered)
	_setup_interactable(coal_interactable, "Comprar Carvão (%d Sucata)" % coal_cost, _on_buy_coal)
	_setup_interactable(duct_tape_interactable, "Comprar Fita Isolante (%d Sucata)" % duct_tape_cost, _on_buy_duct_tape)
	_setup_interactable(upgrade_interactable, "Upgrade Armas + Canhão (%d Sucata)" % upgrade_cost, _on_buy_upgrade)
	_setup_interactable(hull_upgrade_interactable, "Upgrade Casco + Radar (%d Sucata)" % hull_upgrade_cost, _on_buy_hull_upgrade)
	_setup_interactable(sell_held_interactable, "Vender Item na Mão", _on_sell_held_triggered)


func _setup_interactable(inter: Interactable3D, prompt: String, callback: Callable) -> void:
	if inter == null:
		return
	inter.set_meta(&"_custom_coop_rpc", true)
	inter.action_prompt = prompt
	if not inter.interaction_completed.is_connected(callback):
		inter.interaction_completed.connect(callback)


func _sync_receptor_authority() -> void:
	var is_auth: bool = _is_authoritative()
	if loot_receptor != null and loot_receptor.monitoring != is_auth:
		loot_receptor.monitoring = is_auth
	if scrap_receptor != null and scrap_receptor.monitoring != is_auth:
		scrap_receptor.monitoring = is_auth


func _bind_economy() -> void:
	var eco: SectorEconomyManager = _get_economy()
	if eco != null and _bound_economy != eco:
		_bound_economy = eco
		if not eco.credits_changed.is_connected(_on_credits_changed):
			eco.credits_changed.connect(_on_credits_changed)
	_refresh_credits_label()


func _on_credits_changed(_total: int, _delta: int, _reason: String) -> void:
	_refresh_credits_label()


func _refresh_credits_label() -> void:
	if credits_label == null:
		return
	var eco: SectorEconomyManager = _get_economy()
	var credits: int = eco.scrap_credits if eco != null else 0
	credits_label.text = "OFICINA DO BUNKER  |  CRÉDITOS: %d CR" % credits


func _request_initial_sync_if_client() -> void:
	if _requested_initial_sync:
		return
	if _can_send_rpc_to_server():
		_requested_initial_sync = true
		_rpc_request_vendor_sync.rpc_id(1)


func get_station_catalog_paths() -> Array[String]:
	return _station_paths.duplicate()


func get_selected_station_path() -> String:
	if _station_paths.is_empty():
		return ""
	var idx: int = clampi(_selected_station_index, 0, _station_paths.size() - 1)
	return _station_paths[idx]


func get_station_kit_cost(station_path: String) -> int:
	if STATION_KIT_COSTS.has(station_path):
		return int(STATION_KIT_COSTS[station_path])
	return default_station_kit_cost


func select_station_by_path(station_path: String) -> bool:
	var idx: int = _station_paths.find(station_path)
	if idx < 0:
		return false
	if not _is_authoritative():
		if _can_send_rpc_to_server():
			_rpc_request_select_station.rpc_id(1, station_path)
		return true
	_apply_station_selection_index(idx, true)
	return true


func cycle_station_selection(step: int = 1) -> void:
	if not _is_authoritative():
		if _can_send_rpc_to_server():
			_rpc_request_cycle_station.rpc_id(1, step)
		return
	_rpc_request_cycle_station(step)


func buy_item_by_kind(item_kind: StringName, station_path: String = "", interactor: Node = null) -> bool:
	if not _is_authoritative():
		if _can_send_rpc_to_server():
			_rpc_request_purchase.rpc_id(1, String(item_kind), station_path)
		return true
	return _execute_purchase_authoritative(item_kind, station_path, interactor)


func sync_to_peer(peer_id: int) -> void:
	if not _is_authoritative() or not _has_network_peers() or peer_id <= 0:
		return
	_rpc_sync_vendor_state.rpc_id(peer_id, _selected_station_index)


func _get_economy() -> SectorEconomyManager:
	if not is_inside_tree():
		return null
	for eco: Node in get_tree().get_nodes_in_group(&"economy_managers"):
		if eco is SectorEconomyManager:
			return eco as SectorEconomyManager
	return null


func _on_item_sold(grabbable: Grabbable3D) -> void:
	if not _is_authoritative():
		return
	var eco: SectorEconomyManager = _get_economy()
	if eco != null:
		var gained: int = eco.deposit_grabbable(grabbable)
		if gained > 0:
			_play_sfx_synced(&"coin_deposit")


func _on_sell_held_triggered(interactor: Node = null) -> void:
	if not _is_authoritative():
		var hand: PhysicsHandHolder3D = _extract_hand_holder(interactor)
		if hand != null:
			var item_sync: Node = _get_item_sync()
			if item_sync != null and item_sync.has_method(&"client_request_select_slot"):
				item_sync.call(&"client_request_select_slot", hand.active_slot)
		if _can_send_rpc_to_server():
			_rpc_request_sell_held.rpc_id(1)
		return
	_execute_sell_held_authoritative(interactor)


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_sell_held() -> void:
	if not _is_authoritative():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var seller: Node = _find_player_by_peer_id(sender_id) if sender_id > 0 else null
	_execute_sell_held_authoritative(seller)


func _execute_sell_held_authoritative(seller: Node) -> bool:
	var eco: SectorEconomyManager = _get_economy()
	var hand: PhysicsHandHolder3D = _extract_hand_holder(seller)
	if eco == null or hand == null or hand.held_item == null:
		_play_sfx_synced(&"weapon_empty")
		return false
	var held: Grabbable3D = hand.held_item
	var gained: int = eco.deposit_grabbable(held)
	if gained <= 0:
		_play_sfx_synced(&"weapon_empty")
		return false
	held.consume_safely()
	call_deferred(&"_flush_item_sync")
	_play_sfx_synced(&"coin_deposit")
	return true


func _on_buy_repair(_interactor: Node = null) -> void:
	buy_item_by_kind(&"repair", "", _interactor)


func _on_buy_hull_kit(interactor: Node = null) -> void:
	buy_item_by_kind(&"hull_kit", "", interactor)


func _on_buy_thruster_kit(interactor: Node = null) -> void:
	buy_item_by_kind(&"thruster_kit", "", interactor)


func _on_buy_window_kit(interactor: Node = null) -> void:
	buy_item_by_kind(&"window_kit", "", interactor)


func _on_buy_station_kit(interactor: Node = null) -> void:
	buy_item_by_kind(&"station_kit", get_selected_station_path(), interactor)


func _on_buy_coal(interactor: Node = null) -> void:
	buy_item_by_kind(&"coal", "", interactor)


func _on_buy_duct_tape(interactor: Node = null) -> void:
	buy_item_by_kind(&"duct_tape", "", interactor)


func _on_buy_upgrade(interactor: Node = null) -> void:
	buy_item_by_kind(&"upgrade_weapons", "", interactor)


func _on_buy_hull_upgrade(interactor: Node = null) -> void:
	buy_item_by_kind(&"upgrade_hull", "", interactor)


func _on_cycle_station_triggered(_interactor: Node = null) -> void:
	cycle_station_selection(1)


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_cycle_station(step: int = 1) -> void:
	if not _is_authoritative() or _station_paths.is_empty():
		return
	var next_idx: int = posmod(_selected_station_index + step, _station_paths.size())
	_apply_station_selection_index(next_idx, true)
	_play_sfx_synced(&"lever_clunk")


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_select_station(station_path: String) -> void:
	if not _is_authoritative():
		return
	var idx: int = _station_paths.find(station_path)
	if idx < 0:
		return
	_apply_station_selection_index(idx, true)


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_purchase(item_kind_str: String, station_path: String = "") -> void:
	if not _is_authoritative():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var buyer: Node = _find_player_by_peer_id(sender_id) if sender_id > 0 else null
	_execute_purchase_authoritative(StringName(item_kind_str), station_path, buyer)


func _execute_purchase_authoritative(item_kind: StringName, station_path: String, buyer: Node) -> bool:
	var eco: SectorEconomyManager = _get_economy()
	if eco == null:
		_play_sfx_synced(&"weapon_empty")
		return false

	match item_kind:
		&"repair":
			if not eco.try_spend(repair_cost, "Reparo no Bunker"):
				_play_sfx_synced(&"weapon_empty")
				return false
			_perform_full_repair()
			_play_sfx_synced(&"coin_deposit")
			purchase_completed.emit(item_kind, null)
			return true

		&"upgrade_weapons":
			if not eco.try_spend(upgrade_cost, "Upgrade Armas + Canhão"):
				_play_sfx_synced(&"weapon_empty")
				return false
			eco.apply_weapon_upgrade(8.0, 25.0)
			_play_sfx_synced(&"coin_deposit")
			purchase_completed.emit(item_kind, null)
			return true

		&"upgrade_hull":
			if not eco.try_spend(hull_upgrade_cost, "Upgrade Casco + Radar"):
				_play_sfx_synced(&"weapon_empty")
				return false
			eco.apply_hull_upgrade(25.0, 40.0)
			_play_sfx_synced(&"coin_deposit")
			purchase_completed.emit(item_kind, null)
			return true

		&"hull_kit":
			return _try_purchase_physical_item(
				item_kind, hull_kit_scene, hull_kit_cost, "Kit de Casco", kit_spawn_marker, "", buyer, eco
			)

		&"thruster_kit":
			return _try_purchase_physical_item(
				item_kind, thruster_kit_scene, thruster_kit_cost, "Kit de Propulsor", thruster_spawn_marker, "", buyer, eco
			)

		&"window_kit":
			return _try_purchase_physical_item(
				item_kind, window_kit_scene, window_kit_cost, "Kit de Janela", window_spawn_marker, "", buyer, eco
			)

		&"coal":
			return _try_purchase_physical_item(
				item_kind, coal_item_scene, coal_cost, "Carvão", utility_spawn_marker, "", buyer, eco
			)

		&"duct_tape":
			return _try_purchase_physical_item(
				item_kind, duct_tape_item_scene, duct_tape_cost, "Fita Isolante", utility_spawn_marker, "", buyer, eco
			)

		&"station_kit":
			var resolved_path: String = station_path if not station_path.is_empty() else get_selected_station_path()
			if not CatalogScript.is_relocatable(resolved_path):
				_play_sfx_synced(&"weapon_empty")
				return false
			var cost: int = get_station_kit_cost(resolved_path)
			var kit_label: String = str(CatalogScript.get_entry(resolved_path).get("kit_name", "Kit de Estação"))
			return _try_purchase_physical_item(
				item_kind, station_kit_scene, cost, kit_label, station_spawn_marker, resolved_path, buyer, eco
			)

	_play_sfx_synced(&"weapon_empty")
	return false


func _perform_full_repair() -> void:
	for rc: Node in get_tree().get_nodes_in_group(&"resource_containers"):
		if rc is ResourceContainerNode:
			var res_node: ResourceContainerNode = rc as ResourceContainerNode
			if res_node.resource_id == &"steam" or res_node.resource_id == &"electricity":
				res_node.add_amount(res_node.max_value - res_node.current_value)
			elif res_node.resource_id == &"flood_water":
				res_node.add_amount(-res_node.current_value)

	for th: Node in get_tree().get_nodes_in_group(&"craft_thrusters"):
		if th is CraftThruster3D and (th as CraftThruster3D).impact_propagator != null:
			for hc: HealthComponent in (th as CraftThruster3D).impact_propagator.breakable_modules:
				if is_instance_valid(hc):
					if hc.is_damaged():
						hc.restore_instantly()
					else:
						hc.current_health = hc.max_health
						hc.health_changed.emit(hc.current_health, hc.max_health, 1.0)


func _try_purchase_physical_item(
	item_kind: StringName,
	item_scene: PackedScene,
	cost: int,
	reason: String,
	spawn_marker: Marker3D,
	station_path: String,
	buyer: Node,
	eco: SectorEconomyManager
) -> bool:
	if item_scene == null:
		_play_sfx_synced(&"weapon_empty")
		return false
	if not eco.try_spend(cost, reason):
		_play_sfx_synced(&"weapon_empty")
		return false

	var inst: Node3D = item_scene.instantiate() as Node3D
	if inst == null:
		return false

	inst.set_meta(&"_dynamic_sync", true)
	if not station_path.is_empty():
		inst.set(&"station_scene_path", station_path)

	var parent_target: Node = get_tree().current_scene
	if parent_target == null:
		parent_target = get_parent()
	if parent_target == null:
		parent_target = self
	parent_target.add_child(inst)

	var base_marker: Marker3D = spawn_marker if spawn_marker != null else kit_spawn_marker
	var spawn_pos: Vector3 = base_marker.global_position if base_marker != null else global_position + Vector3(0.0, 1.15, 0.9)
	var hand: PhysicsHandHolder3D = _extract_hand_holder(buyer)
	if hand == null or not hand.has_free_slot():
		var col_idx: int = _spawn_stagger_idx % 3 - 1
		var row_idx: int = (_spawn_stagger_idx / 3) % 3
		_spawn_stagger_idx += 1
		spawn_pos += global_transform.basis.x * (float(col_idx) * 0.22) + Vector3(0.0, float(row_idx) * 0.08, 0.0)
	inst.global_position = spawn_pos

	if hand != null and hand.has_free_slot():
		for child: Node in inst.get_children():
			if child is Grabbable3D:
				hand.grab_item(child as Grabbable3D)
				break

	call_deferred(&"_post_spawn_network_sync", inst, station_path)
	_play_sfx_synced(&"coin_deposit")
	purchase_completed.emit(item_kind, inst)
	return true


func _post_spawn_network_sync(inst: Node3D, station_path: String) -> void:
	if not is_instance_valid(inst) or not is_inside_tree():
		return
	if not station_path.is_empty():
		var replicated_via_mgr: bool = false
		for mgr: Node in get_tree().get_nodes_in_group(&"match_managers"):
			if mgr.has_method(&"replicate_station_kit_item"):
				mgr.call(&"replicate_station_kit_item", inst, station_path)
				replicated_via_mgr = true
				break
		if not replicated_via_mgr and _has_network_peers():
			var item_sync: Node = _get_item_sync()
			if item_sync != null and item_sync.has_method(&"get_item_id_for_body"):
				var item_id: String = str(item_sync.call(&"get_item_id_for_body", inst))
				if not item_id.is_empty():
					_rpc_configure_station_kit.rpc(item_id, station_path)
	_flush_item_sync()


func _flush_item_sync() -> void:
	var item_sync: Node = _get_item_sync()
	if item_sync != null and item_sync.has_method(&"_broadcast_items_state"):
		item_sync.call(&"_broadcast_items_state")


func _get_item_sync() -> Node:
	if not is_inside_tree():
		return null
	var syncs: Array[Node] = get_tree().get_nodes_in_group(&"coop_item_syncs")
	if not syncs.is_empty():
		return syncs[0]
	return null


@rpc("authority", "call_remote", "reliable")
func _rpc_configure_station_kit(item_id: String, station_scene_path: String) -> void:
	if _is_authoritative() or item_id.is_empty() or station_scene_path.is_empty():
		return
	var item_sync: Node = _get_item_sync()
	if item_sync != null and item_sync.has_method(&"get_item_id_for_body"):
		for body: Node in get_tree().get_nodes_in_group(&"grabbable_bodies"):
			if is_instance_valid(body) and str(item_sync.call(&"get_item_id_for_body", body)) == item_id:
				if body.has_method(&"configure_for_station"):
					body.call(&"configure_for_station", station_scene_path)
				return
	var scene_root: Node = get_tree().current_scene if get_tree().current_scene != null else get_parent()
	if scene_root != null:
		var proxy_node: Node = scene_root.get_node_or_null("Synced_%s" % item_id)
		if proxy_node != null and proxy_node.has_method(&"configure_for_station"):
			proxy_node.call(&"configure_for_station", station_scene_path)


func _apply_station_selection_index(idx: int, broadcast: bool) -> void:
	if _station_paths.is_empty():
		return
	_selected_station_index = clampi(idx, 0, _station_paths.size() - 1)
	_refresh_station_pedestal_ui()
	station_selection_changed.emit(get_selected_station_path())
	if broadcast and _is_authoritative() and _has_network_peers():
		_rpc_sync_vendor_state.rpc(_selected_station_index)


func _refresh_station_pedestal_ui() -> void:
	var path: String = get_selected_station_path()
	if path.is_empty():
		return
	var entry: Dictionary = CatalogScript.get_entry(path)
	var station_name: String = str(entry.get("name", "Estação"))
	var kit_name: String = str(entry.get("kit_name", "Kit de Estação"))
	var accent: Color = entry.get("accent", Color(0.25, 0.88, 1.0, 1.0)) as Color
	var cost: int = get_station_kit_cost(path)

	if station_kit_interactable != null:
		station_kit_interactable.action_prompt = "Comprar %s (%d Sucata)" % [kit_name, cost]
	if station_cycle_interactable != null:
		station_cycle_interactable.action_prompt = "Trocar Estação (%d/%d: %s)" % [
			_selected_station_index + 1, _station_paths.size(), station_name
		]
	if station_preview_label != null:
		station_preview_label.text = "[E] %s\n(%d CR)" % [kit_name.to_upper(), cost]
		station_preview_label.modulate = accent.lightened(0.25)
	if station_preview_band != null:
		if _station_preview_mat == null:
			_station_preview_mat = StandardMaterial3D.new()
			_station_preview_mat.emission_enabled = true
			_station_preview_mat.emission_energy_multiplier = 0.75
			station_preview_band.material_override = _station_preview_mat
		_station_preview_mat.albedo_color = accent
		_station_preview_mat.emission = accent


@rpc("any_peer", "reliable")
func _rpc_request_vendor_sync() -> void:
	if not _is_authoritative():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id > 0:
		sync_to_peer(sender_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_vendor_state(selected_idx: int) -> void:
	if _is_authoritative():
		return
	_apply_station_selection_index(selected_idx, false)


@rpc("authority", "call_remote", "reliable")
func _rpc_play_vendor_sfx(preset_str: String) -> void:
	if _is_authoritative():
		return
	_play_sfx(StringName(preset_str))


func _play_sfx_synced(preset: StringName) -> void:
	_play_sfx(preset)
	if _is_authoritative() and _has_network_peers():
		_rpc_play_vendor_sfx.rpc(String(preset))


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


func _play_sfx(preset: StringName) -> void:
	if vendor_sound != null:
		vendor_sound.stream = ProceduralSoundLibrary.get_stream(preset, false)
		vendor_sound.play_sfx()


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
