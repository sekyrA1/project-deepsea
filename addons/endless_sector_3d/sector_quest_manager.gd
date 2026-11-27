class_name SectorQuestManager
extends Node
## Gerencia a cadeia procedural infinita de contratos da expedicao:
## Mistura missoes de Farol Derelito / Estacao Rele, Ilha de Extracao Abissal e Cacada ao Leviata,
## sincronizando descritores e coordenadas de ilhas procedurais entre Host e Clientes.

enum QuestState {
	AVAILABLE,
	ACTIVE_HUNT,
	TROPHY_DROPPED,
	READY_TO_TURN_IN,
	COMPLETED,
}

enum QuestArchetype {
	DERELICT_BEACON = 0,
	MINING_EXTRACTION = 1,
	LEVIATHAN_HUNT = 2,
}

signal quest_updated(state: int, title: String, objective_text: String, coords_text: String)
signal quest_accepted(sector_index: int)
signal boss_trophy_collected(sector_index: int)
signal quest_completed(sector_index: int, reward_credits: int, next_coords: String)
signal procedural_quest_generated(quest_index: int, archetype: int, target_pos: Vector3, biome_id: StringName)
signal field_objective_completed(quest_index: int, archetype: int)

const BiomeDef := preload("res://addons/endless_sector_3d/abyssal_biome_definition.gd")
const BiomeCatalog := preload("res://addons/endless_sector_3d/abyssal_biome_catalog.gd")
const TerrainSampler := preload("res://addons/endless_sector_3d/abyssal_terrain_sampler.gd")

const CALLSIGNS: PackedStringArray = [
	"Alfa", "Beta", "Gama", "Delta", "Ômega", "Siren", "Nautilus", "Vórtice", "Krakatoa", "Abismo"
]
const LEVIATHAN_NAMES: PackedStringArray = [
	"Polvo-Gerente Abissal",
	"Kraken das Cinzas",
	"Soberano Bioluminescente",
	"Leviatã da Fossa Térmica",
	"Colosso dos Cascos",
]

@export var economy_manager: SectorEconomyManager
@export var session_manager: CoopSessionManager
@export var trophy_required_tag: StringName = &"boss_trophy"
@export var quest_title_prefix: String = "Contrato"
@export var base_quest_reward: int = 55
@export var reward_per_sector: int = 30
@export var world_seed: int = 4242

var current_state: QuestState = QuestState.AVAILABLE
var current_sector: int = 1
var current_boss_name: String = "Polvo-Gerente Abissal"
var next_station_coords: String = ""

var active_quest_index: int = 1
var active_quest_seed: int = 4242
var active_archetype: QuestArchetype = QuestArchetype.DERELICT_BEACON
var active_quest_title: String = ""
var active_quest_objective: String = ""
var target_world_position: Vector3 = Vector3(0.0, -10.0, -240.0)
var target_biome_id: StringName = BiomeCatalog.ID_RUST_KELP
var target_biome_name: String = "Fenda de Algas Enferrujadas"
var target_island_name: String = "Estação Relé Alfa-01"
var field_objective_done: bool = false
var requires_physical_trophy: bool = false
var completed_contracts_count: int = 0
var contract_tier: int = 1

var _watched_trophy_ids: Dictionary = {}
var _biomes_cache: Array[BiomeDef] = []
var _terrain_sampler: TerrainSampler = null


func _ready() -> void:
	add_to_group(&"quest_managers")
	_biomes_cache = BiomeCatalog.create_default_biomes()
	if economy_manager == null:
		for n in get_tree().get_nodes_in_group(&"economy_managers"):
			economy_manager = n as SectorEconomyManager
			break
	if session_manager == null:
		for n in get_tree().get_nodes_in_group(&"session_managers"):
			session_manager = n as CoopSessionManager
			break
	if session_manager != null and not session_manager.peer_joined.is_connected(_on_peer_joined):
		session_manager.peer_joined.connect(_on_peer_joined)
	if active_quest_title.is_empty():
		_configure_procedural_quest(1, "", -1)
	_emit_updated()


func _on_peer_joined(peer_id: int) -> void:
	if not _is_authoritative() or not _has_network_peers():
		return
	_rpc_sync_quest_state.rpc_id(
		peer_id,
		current_sector,
		int(current_state),
		current_boss_name,
		next_station_coords,
		active_quest_index,
		active_quest_seed,
		int(active_archetype),
		target_world_position,
		String(target_biome_id),
		target_biome_name,
		target_island_name,
		field_objective_done,
		requires_physical_trophy,
		completed_contracts_count,
		world_seed
	)


func set_world_seed(seed_val: int) -> void:
	world_seed = seed_val if seed_val != 0 else 4242
	if _terrain_sampler != null:
		_terrain_sampler.configure(world_seed, _biomes_cache)


func reset_for_sector(sector_idx: int, boss_name: String = "", forced_archetype: int = -1) -> void:
	if not _is_authoritative():
		return
	_configure_procedural_quest(sector_idx, boss_name, forced_archetype)
	_emit_and_sync()


func _configure_procedural_quest(sector_idx: int, boss_name: String, forced_archetype: int) -> void:
	if _biomes_cache.is_empty():
		_biomes_cache = BiomeCatalog.create_default_biomes()

	current_sector = maxi(1, sector_idx)
	active_quest_index = current_sector
	contract_tier = 1 + int((active_quest_index - 1) / 3)
	active_quest_seed = world_seed + active_quest_index * 7919

	var rng := RandomNumberGenerator.new()
	rng.seed = active_quest_seed

	var arch_int: int = forced_archetype
	if arch_int < 0 or arch_int > 2:
		var seed_shift: int = posmod(absi(world_seed), 3)
		arch_int = posmod(active_quest_index - 1 + seed_shift, 3)
	active_archetype = arch_int as QuestArchetype

	# Calcula coordenadas 3D crescentes ao longo dos 4+ biomas sem ficar preso ao eixo -Z
	var step_dist: float = 210.0
	if active_quest_index == 2:
		step_dist = 420.0
	elif active_quest_index == 3:
		step_dist = 700.0
	elif active_quest_index == 4:
		step_dist = 990.0
	elif active_quest_index >= 5:
		var loop_idx: int = (active_quest_index - 1) % 4
		var tier_offset: int = int((active_quest_index - 1) / 4)
		step_dist = 320.0 + float(loop_idx) * 280.0 + float(tier_offset) * 180.0
		step_dist = minf(step_dist, 1850.0)

	var az_deg: float = rng.randf_range(-68.0, 68.0)
	if active_quest_index >= 2:
		# Alterna setores esquerdo/direito para incentivar navegacao 3D aberta
		var side_sign: float = -1.0 if (active_quest_index % 2 == 0) else 1.0
		az_deg = side_sign * rng.randf_range(22.0, 74.0)
	var az_rad: float = deg_to_rad(az_deg)
	var wx: float = sin(az_rad) * step_dist
	var wz: float = -cos(az_rad) * step_dist

	if _terrain_sampler == null:
		_terrain_sampler = TerrainSampler.new(world_seed, _biomes_cache)
	elif _terrain_sampler.world_seed != world_seed:
		_terrain_sampler.configure(world_seed, _biomes_cache)

	var sample: Dictionary = _terrain_sampler.sample_point(wx, wz)
	var seabed_y: float = float(sample.get("floor_y", -18.0))
	var wy: float = clampf(seabed_y + 6.0, -145.0, 18.0)
	target_world_position = Vector3(wx, wy, wz)

	var biome: BiomeDef = sample.get("primary_biome", null) as BiomeDef
	target_biome_id = biome.biome_id if biome != null else BiomeCatalog.ID_RUST_KELP
	target_biome_name = biome.display_name if biome != null else "Fenda de Algas Enferrujadas"

	var callsign: String = CALLSIGNS[posmod(active_quest_index - 1 + rng.randi_range(0, 3), CALLSIGNS.size())]
	if not boss_name.is_empty():
		current_boss_name = boss_name
	else:
		current_boss_name = LEVIATHAN_NAMES[posmod(active_quest_index - 1 + posmod(absi(world_seed), LEVIATHAN_NAMES.size()), LEVIATHAN_NAMES.size())]

	match active_archetype:
		QuestArchetype.DERELICT_BEACON:
			target_island_name = "Estação Relé %s-%02d" % [callsign, active_quest_index]
			requires_physical_trophy = false
		QuestArchetype.MINING_EXTRACTION:
			target_island_name = "Ilha Extratora %s-%02d" % [callsign, active_quest_index]
			requires_physical_trophy = false
		_:
			target_island_name = "Covil %s-%02d" % [callsign, active_quest_index]
			requires_physical_trophy = true

	current_state = QuestState.AVAILABLE
	field_objective_done = false
	next_station_coords = ""
	_watched_trophy_ids.clear()
	_refresh_cached_texts()
	procedural_quest_generated.emit(active_quest_index, int(active_archetype), target_world_position, target_biome_id)


func accept_quest() -> bool:
	if not _is_authoritative() or current_state != QuestState.AVAILABLE:
		return false
	current_state = QuestState.ACTIVE_HUNT
	_refresh_cached_texts()
	_emit_and_sync()
	quest_accepted.emit(current_sector)
	return true


func notify_field_objective_completed(quest_idx: int = -1) -> bool:
	if not _is_authoritative():
		return false
	if quest_idx > 0 and quest_idx != active_quest_index:
		return false
	if current_state == QuestState.COMPLETED:
		return false
	field_objective_done = true
	if current_state != QuestState.READY_TO_TURN_IN:
		current_state = QuestState.READY_TO_TURN_IN
	_refresh_cached_texts()
	_emit_and_sync()
	field_objective_completed.emit(active_quest_index, int(active_archetype))
	return true


func notify_boss_defeated(trophy_node: Node = null) -> void:
	if not _is_authoritative():
		return
	if current_state == QuestState.COMPLETED:
		return
	current_state = QuestState.TROPHY_DROPPED
	if trophy_node != null:
		watch_trophy_node(trophy_node)
	_refresh_cached_texts()
	_emit_and_sync()


func watch_trophy_node(trophy_node: Node) -> void:
	if trophy_node == null:
		return
	var g: Grabbable3D = null
	if trophy_node is Grabbable3D:
		g = trophy_node as Grabbable3D
	else:
		for child in trophy_node.get_children():
			if child is Grabbable3D:
				g = child as Grabbable3D
				break
	if g == null or _watched_trophy_ids.has(g.get_instance_id()):
		return
	_watched_trophy_ids[g.get_instance_id()] = g
	if not g.picked_up.is_connected(_on_trophy_picked_up):
		g.picked_up.connect(_on_trophy_picked_up)


func _on_trophy_picked_up(_holder: Node3D) -> void:
	if not _is_authoritative():
		return
	if current_state == QuestState.ACTIVE_HUNT or current_state == QuestState.TROPHY_DROPPED:
		current_state = QuestState.READY_TO_TURN_IN
		_refresh_cached_texts()
		_emit_and_sync()
		boss_trophy_collected.emit(current_sector)


func can_accept_trophy() -> bool:
	return current_state == QuestState.ACTIVE_HUNT \
		or current_state == QuestState.TROPHY_DROPPED \
		or current_state == QuestState.READY_TO_TURN_IN


func complete_quest_with_trophy(trophy: Grabbable3D = null) -> bool:
	if not _is_authoritative() or not can_accept_trophy():
		return false
	if trophy != null:
		if not trophy.has_tag(trophy_required_tag):
			return false
		trophy.consume_safely()

	var archetype_bonus: int = 25 if active_archetype == QuestArchetype.LEVIATHAN_HUNT else 12
	var reward: int = base_quest_reward + (current_sector - 1) * reward_per_sector + archetype_bonus
	if economy_manager != null and reward > 0:
		economy_manager.add_credits(reward, "Contrato %02d Concluído!" % current_sector)

	current_state = QuestState.COMPLETED
	completed_contracts_count += 1
	next_station_coords = "CONTRATO-%02d // AZ-%03d° // PROF-%dm" % [
		current_sector + 1,
		((current_sector * 137 + posmod(absi(world_seed), 97)) % 360),
		200 + current_sector * 180
	]
	_refresh_cached_texts()
	_emit_and_sync()
	quest_completed.emit(current_sector, reward, next_station_coords)
	return true


func _extract_hand_holder(interactor: Node) -> PhysicsHandHolder3D:
	if interactor == null:
		return null
	if "hand_holder" in interactor:
		var hh: Variant = interactor.get("hand_holder")
		if hh is PhysicsHandHolder3D:
			return hh as PhysicsHandHolder3D
	for child in interactor.find_children("*", "PhysicsHandHolder3D", true, false):
		if child is PhysicsHandHolder3D:
			return child as PhysicsHandHolder3D
	return null


func try_turn_in_from_holder(interactor: Node) -> bool:
	var hand: PhysicsHandHolder3D = _extract_hand_holder(interactor)
	if hand != null:
		var active: Grabbable3D = hand.held_item
		if active != null and active.has_tag(trophy_required_tag):
			return complete_quest_with_trophy(active)
		hand.ensure_slots_initialized()
		for slot_item in hand.slots:
			if slot_item != null and is_instance_valid(slot_item) and slot_item.has_tag(trophy_required_tag):
				return complete_quest_with_trophy(slot_item)

	if field_objective_done and not requires_physical_trophy and can_accept_trophy():
		return complete_quest_with_trophy(null)
	return false


func is_departure_unlocked() -> bool:
	return current_state != QuestState.AVAILABLE


func is_next_station_unlocked() -> bool:
	return current_state == QuestState.COMPLETED


func get_quest_title() -> String:
	return active_quest_title


func get_objective_text() -> String:
	return active_quest_objective


func _refresh_cached_texts() -> void:
	var arch_label: String = ""
	match active_archetype:
		QuestArchetype.DERELICT_BEACON:
			arch_label = "Farol Derelito (%s)" % target_island_name
		QuestArchetype.MINING_EXTRACTION:
			arch_label = "Extração Abissal (%s)" % target_island_name
		_:
			arch_label = "Caçada ao Leviatã (%s)" % current_boss_name

	active_quest_title = "%s %02d: %s" % [quest_title_prefix, current_sector, arch_label]
	var dist_m: int = roundi(target_world_position.length())

	match current_state:
		QuestState.AVAILABLE:
			active_quest_objective = "Aceite o contrato para liberar a saída rumo a %s (%s, %dm)." % [
				target_island_name, target_biome_name, dist_m
			]
		QuestState.ACTIVE_HUNT:
			match active_archetype:
				QuestArchetype.DERELICT_BEACON:
					active_quest_objective = "Navegue até %s (%s, %dm) e reative o Farol Relé [E]." % [
						target_island_name, target_biome_name, dist_m
					]
				QuestArchetype.MINING_EXTRACTION:
					active_quest_objective = "Alcance %s (%s, %dm) e ative a Broca Extratora ou extraia cristais." % [
						target_island_name, target_biome_name, dist_m
					]
				_:
					active_quest_objective = "Navegue até %s (%s, %dm) e derrote %s." % [
						target_island_name, target_biome_name, dist_m, current_boss_name
					]
		QuestState.TROPHY_DROPPED:
			active_quest_objective = "Leviatã derrotado! Colete o Troféu Abissal caído próximo à ilha."
		QuestState.READY_TO_TURN_IN:
			if requires_physical_trophy:
				active_quest_objective = "Troféu coletado! Volte à Doca do Bunker e entregue no Receptor/Comandante."
			else:
				active_quest_objective = "Objetivo concluído em %s! Volte à Doca e reporte ao Comandante [E]." % target_island_name
		QuestState.COMPLETED:
			active_quest_objective = "Contrato %02d concluído! Aceite o próximo contrato profundo no Terminal." % current_sector


func _emit_and_sync() -> void:
	_emit_updated()
	if _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_sync_quest_state.rpc(
			current_sector,
			int(current_state),
			current_boss_name,
			next_station_coords,
			active_quest_index,
			active_quest_seed,
			int(active_archetype),
			target_world_position,
			String(target_biome_id),
			target_biome_name,
			target_island_name,
			field_objective_done,
			requires_physical_trophy,
			completed_contracts_count,
			world_seed
		)


func _emit_updated() -> void:
	_refresh_cached_texts()
	quest_updated.emit(int(current_state), active_quest_title, active_quest_objective, next_station_coords)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_quest_state(
	sector_val: int,
	state_val: int,
	boss_name: String,
	coords: String,
	q_idx: int = 1,
	q_seed: int = 4242,
	arch_val: int = 0,
	target_pos: Vector3 = Vector3.ZERO,
	biome_id_str: String = "",
	biome_name_str: String = "",
	island_name_str: String = "",
	field_done: bool = false,
	req_trophy: bool = false,
	contracts_done: int = 0,
	w_seed: int = 4242
) -> void:
	current_sector = sector_val
	current_state = state_val as QuestState
	current_boss_name = boss_name
	next_station_coords = coords
	active_quest_index = q_idx
	active_quest_seed = q_seed
	active_archetype = arch_val as QuestArchetype
	target_world_position = target_pos
	target_biome_id = StringName(biome_id_str)
	target_biome_name = biome_name_str
	target_island_name = island_name_str
	field_objective_done = field_done
	requires_physical_trophy = req_trophy
	completed_contracts_count = contracts_done
	world_seed = w_seed
	_emit_updated()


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
