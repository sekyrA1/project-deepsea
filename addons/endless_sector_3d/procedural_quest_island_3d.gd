class_name ProceduralQuestIsland3D
extends Node3D
## Ilha ou Estacao Avancada Procedural 3D gerada dinamicamente para cada contrato de missao.
## Inclui geometria mid-poly abissal-industrial, StaticBody3D com colisao real,
## farol/baliza SonarBeacon3D (&"sonar_contacts") e interacao/encontro por arquetipo de quest.

enum Archetype {
	DERELICT_BEACON = 0,
	MINING_EXTRACTION = 1,
	LEVIATHAN_HUNT = 2,
}

signal island_objective_completed(quest_index: int, archetype: int, world_pos: Vector3)
signal island_boss_spawned(boss_node: Node)
signal island_boss_defeated(quest_index: int, defeat_pos: Vector3)

const BiomeDef := preload("res://addons/endless_sector_3d/abyssal_biome_definition.gd")

const SCENE_CRYSTAL_VEIN: String = "res://game/submarine_coop/stations/node_harvestable_crystal.tscn"
const SCENE_LOOT_PEARL: String = "res://game/submarine_coop/items/item_scrap_pearl.tscn"
const SCENE_LOOT_COAL: String = "res://game/submarine_coop/items/item_coal.tscn"
const SCENE_LOOT_CRYSTAL: String = "res://game/submarine_coop/items/item_abyssal_crystal.tscn"
const SCENE_BOSS_KRAKEN: String = "res://game/submarine_coop/creatures/creature_boss_kraken.tscn"
const SCENE_GUARD_CRAB: String = "res://game/submarine_coop/creatures/creature_boxer_crab.tscn"
const SCENE_GUARD_PUFFER: String = "res://game/submarine_coop/creatures/creature_puffer_chomp.tscn"
const SCENE_GUARD_SQUID: String = "res://game/submarine_coop/creatures/creature_slime_squid.tscn"

@export var quest_index: int = 1
@export var quest_seed: int = 4242
@export var archetype: int = Archetype.DERELICT_BEACON
@export var biome_id: StringName = &"rust_kelp_shallows"
@export var island_title: String = "Estação Relé Alpha"
@export var target_world_position: Vector3 = Vector3.ZERO
@export var difficulty_tier: int = 1

var is_objective_completed: bool = false
var collision_body: StaticBody3D = null
var objective_interactable: Interactable3D = null
var beacon: SonarBeacon3D = null
var beacon_light: OmniLight3D = null
var boss_spawn_anchor: Marker3D = null
var status_label: Label3D = null
var spawned_boss: Node = null

var _harvested_veins_count: int = 0
var _spawned_sub_nodes: Array[Node] = []
var _accent_mat: StandardMaterial3D = null
var _beacon_lens_mat: StandardMaterial3D = null
var _boss_defeat_emitted: bool = false
var _pulse_time: float = 0.0


func _ready() -> void:
	add_to_group(&"procedural_quest_islands")
	add_to_group(&"sonar_contacts")


func _process(delta: float) -> void:
	_pulse_time += delta
	if beacon_light != null and is_instance_valid(beacon_light):
		if is_objective_completed:
			beacon_light.light_energy = 4.8 + sin(_pulse_time * 2.4) * 0.6
		else:
			beacon_light.light_energy = 2.6 + absf(sin(_pulse_time * 3.8)) * 3.4


func configure_and_build(
	p_quest_index: int,
	p_quest_seed: int,
	p_archetype: int,
	p_biome: BiomeDef,
	p_title: String,
	p_world_pos: Vector3,
	p_tier: int,
	spawn_server_entities: bool,
	boss_scene_override: PackedScene = null,
	allow_boss_spawn: bool = true
) -> void:
	_clear_built_nodes()
	quest_index = maxi(1, p_quest_index)
	quest_seed = p_quest_seed
	archetype = p_archetype
	island_title = p_title
	target_world_position = p_world_pos
	difficulty_tier = maxi(1, p_tier)
	biome_id = p_biome.biome_id if p_biome != null else &"rust_kelp_shallows"
	is_objective_completed = false
	_boss_defeat_emitted = false
	_harvested_veins_count = 0

	name = "QuestIsland_%d" % quest_index
	global_position = p_world_pos

	var rng := RandomNumberGenerator.new()
	rng.seed = quest_seed + quest_index * 1337

	var rock_col: Color = p_biome.rock_primary_color if p_biome != null else Color(0.10, 0.12, 0.12, 1.0)
	var rock_dark: Color = p_biome.rock_secondary_color if p_biome != null else Color(0.05, 0.06, 0.06, 1.0)
	var metal_col: Color = p_biome.metal_rust_color if p_biome != null else Color(0.28, 0.17, 0.11, 1.0)
	var glow_col: Color = p_biome.accent_glow_color if p_biome != null else Color(0.95, 0.62, 0.18, 1.0)

	var mat_rock := _make_mat(rock_col, 0.06, 0.92, Color.BLACK, 0.0)
	var mat_rock_dark := _make_mat(rock_dark, 0.08, 0.94, Color.BLACK, 0.0)
	var mat_steel := _make_mat(metal_col.darkened(0.25), 0.58, 0.68, Color.BLACK, 0.0)
	var mat_rust := _make_mat(metal_col, 0.48, 0.78, Color.BLACK, 0.0)
	_accent_mat = _make_mat(glow_col, 0.2, 0.3, glow_col, 1.45)

	var alert_col: Color = Color(1.0, 0.34, 0.14, 1.0) if archetype != Archetype.LEVIATHAN_HUNT else Color(1.0, 0.18, 0.48, 1.0)
	_beacon_lens_mat = _make_mat(alert_col, 0.15, 0.2, alert_col, 2.2)

	collision_body = StaticBody3D.new()
	collision_body.name = "IslandStaticBody"
	collision_body.collision_layer = 1
	collision_body.collision_mask = 0
	add_child(collision_body)

	# 1. Base rochosa mid-poly (seamount com colisao real)
	_build_seamount_base(rng, mat_rock, mat_rock_dark)

	# 2. Estrutura especifica do arquetipo + cais de atracacao + farol
	match archetype:
		Archetype.DERELICT_BEACON:
			_build_derelict_beacon_station(rng, mat_steel, mat_rust, alert_col, spawn_server_entities)
		Archetype.MINING_EXTRACTION:
			_build_mining_extraction_island(rng, mat_rock, mat_steel, mat_rust, alert_col, spawn_server_entities)
		_:
			_build_leviathan_lair_island(rng, mat_rock_dark, mat_steel, alert_col, spawn_server_entities, boss_scene_override, allow_boss_spawn)

	# 3. Baliza Sonar & Marcador de Objetivo para Radar / HUD
	_build_sonar_registration(alert_col)

	if not is_in_group(&"procedural_quest_islands"):
		add_to_group(&"procedural_quest_islands")
	if not is_in_group(&"sonar_contacts"):
		add_to_group(&"sonar_contacts")


func _build_seamount_base(rng: RandomNumberGenerator, mat_rock: Material, mat_rock_dark: Material) -> void:
	# Pedestal central escalonado mid-poly (6-8 lados)
	_add_cylinder_col(collision_body, Vector3(0.0, -7.5, 0.0), 11.5, 14.5, 11.0, 8, mat_rock)
	_add_cylinder_col(collision_body, Vector3(0.0, -16.0, 0.0), 15.0, 19.0, 12.0, 8, mat_rock_dark)

	# Contrafuertes rochosos perimetrais
	var buttress_count: int = 5
	for i in range(buttress_count):
		var ang: float = float(i) * TAU / float(buttress_count) + rng.randf_range(-0.22, 0.22)
		var rad: float = rng.randf_range(9.5, 13.5)
		var bx: float = cos(ang) * rad
		var bz: float = sin(ang) * rad
		var h: float = rng.randf_range(8.0, 14.0)
		var w: float = rng.randf_range(3.6, 5.4)
		_add_box_col(
			collision_body,
			Vector3(bx, -8.5 + h * 0.25, bz),
			Vector3(w, h, w),
			mat_rock_dark if i % 2 == 0 else mat_rock,
			Vector3(rng.randf_range(-0.14, 0.14), ang, rng.randf_range(-0.14, 0.14))
		)


func _build_derelict_beacon_station(
	rng: RandomNumberGenerator,
	mat_steel: Material,
	mat_rust: Material,
	alert_col: Color,
	spawn_server_entities: bool
) -> void:
	# Plataforma industrial sobre pilares + cais de atracacao (+Z)
	_add_box_col(collision_body, Vector3(0.0, -0.4, 0.0), Vector3(14.0, 1.0, 14.0), mat_steel)
	_add_box_col(collision_body, Vector3(0.0, -0.5, 10.5), Vector3(6.2, 0.8, 9.0), mat_rust)
	for px in [-5.6, 5.6]:
		for pz in [-5.6, 5.6]:
			_add_cylinder_col(collision_body, Vector3(px, -5.0, pz), 0.75, 0.9, 9.0, 8, mat_rust)

	# Guard-corpos industriais e filetes emissivos no cais
	_add_box_col(collision_body, Vector3(-3.0, 0.55, 10.5), Vector3(0.28, 1.1, 8.8), mat_rust)
	_add_box_col(collision_body, Vector3(3.0, 0.55, 10.5), Vector3(0.28, 1.1, 8.8), mat_rust)
	_add_box(collision_body, Vector3(-2.85, 0.85, 14.6), Vector3(0.45, 0.45, 0.45), _accent_mat)
	_add_box(collision_body, Vector3(2.85, 0.85, 14.6), Vector3(0.45, 0.45, 0.45), _accent_mat)

	# Torre de Relé e antena com farol
	_add_box_col(collision_body, Vector3(-3.2, 3.2, -3.2), Vector3(4.2, 6.4, 4.2), mat_steel)
	_add_cylinder_col(collision_body, Vector3(-3.2, 9.6, -3.2), 0.35, 0.65, 6.8, 8, mat_rust)
	_add_sphere(collision_body, Vector3(-3.2, 13.2, -3.2), 0.85, _beacon_lens_mat)

	beacon_light = OmniLight3D.new()
	beacon_light.name = "BeaconLight"
	beacon_light.position = Vector3(-3.2, 13.6, -3.2)
	beacon_light.light_color = alert_col
	beacon_light.light_energy = 4.2
	beacon_light.omni_range = 36.0
	add_child(beacon_light)

	# Luz de doca no pier para facilitar aproximacao do submarino
	var dock_light := OmniLight3D.new()
	dock_light.name = "DockFloodLight"
	dock_light.position = Vector3(0.0, 3.2, 11.5)
	dock_light.light_color = Color(1.0, 0.72, 0.32, 1.0)
	dock_light.light_energy = 3.8
	dock_light.omni_range = 24.0
	add_child(dock_light)

	# Terminal de Reativacao do Farol (Interactable3D)
	var console_pos := Vector3(1.8, 0.1, 2.0)
	_add_box_col(collision_body, console_pos + Vector3(0.0, 0.65, 0.0), Vector3(1.8, 1.3, 1.1), mat_steel)
	_add_box(collision_body, console_pos + Vector3(0.0, 1.55, -0.25), Vector3(1.4, 0.75, 0.16), _beacon_lens_mat)

	objective_interactable = _create_objective_interactable(
		"ObjectiveInteractable",
		console_pos + Vector3(0.0, 1.2, 0.55),
		Vector3(2.4, 2.2, 2.4),
		"Reativar Farol Relé [Estação]",
		1.1
	)
	objective_interactable.interaction_completed.connect(_on_objective_interacted)

	status_label = _create_world_label(
		"StatusLabel3D",
		console_pos + Vector3(0.0, 2.45, 0.0),
		"%s\n[SEGURE E] REATIVAR FAROL RELÉ" % island_title,
		alert_col
	)

	# Guardioes leves e caixas/loot na estacao
	if spawn_server_entities:
		_spawn_ambient_guards(rng, 1 + mini(2, difficulty_tier - 1), PackedStringArray([SCENE_GUARD_CRAB, SCENE_GUARD_PUFFER]))
		_spawn_bonus_item_on_pier(SCENE_LOOT_COAL, Vector3(-4.2, 0.65, 2.5))


func _build_mining_extraction_island(
	rng: RandomNumberGenerator,
	mat_rock: Material,
	mat_steel: Material,
	mat_rust: Material,
	alert_col: Color,
	spawn_server_entities: bool
) -> void:
	# Ilha rochosa com plataforma de mineracao e torre de broca
	_add_box_col(collision_body, Vector3(0.0, -0.35, 0.0), Vector3(15.5, 1.0, 15.5), mat_rock)
	_add_box_col(collision_body, Vector3(0.0, -0.5, 11.0), Vector3(5.8, 0.8, 8.5), mat_rust)

	# Torre da Broca Extratora (Derrick)
	_add_box_col(collision_body, Vector3(0.0, 3.6, -2.5), Vector3(3.6, 7.2, 3.6), mat_steel)
	_add_cylinder_col(collision_body, Vector3(0.0, 0.8, -2.5), 0.7, 0.35, 5.2, 8, mat_rust)
	_add_cylinder_col(collision_body, Vector3(0.0, 8.8, -2.5), 0.28, 0.5, 4.4, 8, mat_rust)
	_add_sphere(collision_body, Vector3(0.0, 11.4, -2.5), 0.78, _beacon_lens_mat)

	beacon_light = OmniLight3D.new()
	beacon_light.name = "BeaconLight"
	beacon_light.position = Vector3(0.0, 11.8, -2.5)
	beacon_light.light_color = alert_col
	beacon_light.light_energy = 4.2
	beacon_light.omni_range = 36.0
	add_child(beacon_light)

	var rig_light := OmniLight3D.new()
	rig_light.name = "DockFloodLight"
	rig_light.position = Vector3(0.0, 3.4, 9.5)
	rig_light.light_color = Color(0.45, 0.92, 1.0, 1.0)
	rig_light.light_energy = 3.6
	rig_light.omni_range = 24.0
	add_child(rig_light)

	# Console da Broca (Interactable3D)
	var term_pos := Vector3(0.0, 0.15, 4.2)
	_add_box_col(collision_body, term_pos + Vector3(0.0, 0.6, 0.0), Vector3(1.8, 1.2, 1.0), mat_steel)
	_add_box(collision_body, term_pos + Vector3(0.0, 1.45, -0.2), Vector3(1.4, 0.65, 0.14), _beacon_lens_mat)

	objective_interactable = _create_objective_interactable(
		"ObjectiveInteractable",
		term_pos + Vector3(0.0, 1.15, 0.55),
		Vector3(2.4, 2.2, 2.4),
		"Ativar Broca Extratora [Ilha]",
		1.25
	)
	objective_interactable.interaction_completed.connect(_on_objective_interacted)

	status_label = _create_world_label(
		"StatusLabel3D",
		term_pos + Vector3(0.0, 2.4, 0.0),
		"%s\n[SEGURE E] ATIVAR BROCA OU EXTRAIR VEIOS" % island_title,
		alert_col
	)

	# 3 veios de cristal mineraveis determinísticos (mesmo nome em Host e Cliente!)
	var vein_packed: PackedScene = load(SCENE_CRYSTAL_VEIN) as PackedScene
	if vein_packed != null:
		var vein_offsets: Array[Vector3] = [
			Vector3(-5.2, 0.15, -1.0),
			Vector3(5.2, 0.15, -1.2),
			Vector3(4.5, 0.15, 4.8),
		]
		for i in range(vein_offsets.size()):
			var vein := vein_packed.instantiate() as Node3D
			if vein == null:
				continue
			vein.name = "CrystalVein_%d" % i
			add_child(vein)
			vein.position = vein_offsets[i]
			vein.rotation.y = rng.randf_range(0.0, TAU)
			_spawned_sub_nodes.append(vein)
			if vein.has_signal(&"node_harvested"):
				vein.connect(&"node_harvested", _on_island_vein_harvested)

	if spawn_server_entities:
		_spawn_ambient_guards(rng, 2 + mini(2, difficulty_tier - 1), PackedStringArray([SCENE_GUARD_CRAB, SCENE_GUARD_SQUID, SCENE_GUARD_PUFFER]))


func _build_leviathan_lair_island(
	rng: RandomNumberGenerator,
	mat_rock_dark: Material,
	mat_steel: Material,
	alert_col: Color,
	spawn_server_entities: bool,
	boss_scene_override: PackedScene,
	allow_boss_spawn: bool = true
) -> void:
	# Anel de pilares de basalto + farol de monitoramento para Cacada ao Leviata
	_add_box_col(collision_body, Vector3(0.0, -0.6, 0.0), Vector3(14.0, 1.2, 14.0), mat_rock_dark)
	for i in range(4):
		var a: float = float(i) * PI * 0.5 + PI * 0.25
		var px: float = cos(a) * 14.5
		var pz: float = sin(a) * 14.5
		_add_box_col(
			collision_body,
			Vector3(px, 2.5, pz),
			Vector3(3.4, 18.0, 3.4),
			mat_rock_dark,
			Vector3(0.0, a, -0.18 if i % 2 == 0 else 0.18)
		)
		_add_box(collision_body, Vector3(px * 0.85, 8.5, pz * 0.85), Vector3(1.1, 2.4, 1.1), _accent_mat)

	# Pilon central com baliza
	_add_cylinder_col(collision_body, Vector3(0.0, 3.2, 0.0), 1.0, 1.3, 6.4, 8, mat_steel)
	_add_sphere(collision_body, Vector3(0.0, 6.8, 0.0), 0.95, _beacon_lens_mat)

	beacon_light = OmniLight3D.new()
	beacon_light.name = "BeaconLight"
	beacon_light.position = Vector3(0.0, 7.5, 0.0)
	beacon_light.light_color = alert_col
	beacon_light.light_energy = 5.2
	beacon_light.omni_range = 42.0
	add_child(beacon_light)

	status_label = _create_world_label(
		"StatusLabel3D",
		Vector3(0.0, 8.9, 0.0),
		"%s\nPERIGO ABISSAL: DERROTE O LEVIATÃ!" % island_title,
		alert_col
	)

	boss_spawn_anchor = Marker3D.new()
	boss_spawn_anchor.name = "BossSpawnAnchor"
	boss_spawn_anchor.position = Vector3(0.0, 11.0, -10.0)
	add_child(boss_spawn_anchor)

	if spawn_server_entities and allow_boss_spawn:
		var boss_scene: PackedScene = boss_scene_override
		if boss_scene == null and ResourceLoader.exists(SCENE_BOSS_KRAKEN):
			boss_scene = load(SCENE_BOSS_KRAKEN) as PackedScene
		if boss_scene != null:
			var boss := boss_scene.instantiate() as Node3D
			if boss != null:
				boss.name = "LeviathanBoss_%d" % quest_index
				boss.set_meta(&"_sector_dynamic", true)
				add_child(boss)
				boss.position = boss_spawn_anchor.position
				boss.add_to_group(&"boss_creatures")
				spawned_boss = boss
				_spawned_sub_nodes.append(boss)

				var hc: HealthComponent = WeaponHitUtils.find_health_component(boss, false)
				if hc != null:
					var scaled_hp: float = hc.max_health * (1.0 + float(quest_index - 1) * 0.35 + float(difficulty_tier - 1) * 0.25)
					hc.max_health = scaled_hp
					hc.current_health = scaled_hp
				if boss.has_signal(&"defeated"):
					boss.connect(&"defeated", _on_island_boss_defeated)
				elif hc != null:
					hc.depleted.connect(func() -> void: _on_island_boss_defeated(&"boss", boss.global_position))
				island_boss_spawned.emit(boss)
	elif spawn_server_entities and not allow_boss_spawn:
		objective_interactable = _create_objective_interactable(
			"ObjectiveInteractable",
			Vector3(0.0, 2.0, 0.0),
			Vector3(3.0, 3.0, 3.0),
			"Coletar Núcleo Abissal (Playtest)",
			0.8
		)
		objective_interactable.interaction_completed.connect(func(_interactor: Node) -> void:
			_on_island_boss_defeated(&"boss", global_position)
		)

	# Pequeno estoque de emergencia no pedestal caso a tripulacao precise de carvao
	if spawn_server_entities and rng.randf() < 0.85:
		_spawn_bonus_item_on_pier(SCENE_LOOT_COAL, Vector3(3.2, 0.6, 3.2))


func _build_sonar_registration(alert_col: Color) -> void:
	if boss_spawn_anchor == null:
		boss_spawn_anchor = Marker3D.new()
		boss_spawn_anchor.name = "BossSpawnAnchor"
		boss_spawn_anchor.position = Vector3(0.0, 4.0, 0.0)
		add_child(boss_spawn_anchor)

	beacon = SonarBeacon3D.new()
	beacon.name = "NextGateBeacon"
	beacon.category = SonarBeacon3D.Category.BOSS if archetype == Archetype.LEVIATHAN_HUNT else SonarBeacon3D.Category.WAYPOINT
	beacon.label = island_title
	beacon.is_active = true
	beacon.max_detect_distance = 0.0 # Sempre visivel na borda do radar sonar
	beacon.position = Vector3(0.0, 4.0, 0.0)
	add_child(beacon)
	if status_label != null:
		status_label.modulate = alert_col


func _on_objective_interacted(_interactor: Node) -> void:
	if is_objective_completed or not _is_authoritative():
		return
	_complete_field_objective(true)


func _on_island_vein_harvested(_interactor: Node, _items: Array[Node3D]) -> void:
	if is_objective_completed or not _is_authoritative():
		return
	_harvested_veins_count += 1
	if _harvested_veins_count >= 2:
		_complete_field_objective(false)


func _complete_field_objective(spawn_reward_loot: bool) -> void:
	if is_objective_completed:
		return
	is_objective_completed = true
	set_objective_completed_visual(true)

	if _is_authoritative() and spawn_reward_loot:
		if archetype == Archetype.MINING_EXTRACTION:
			_spawn_bonus_item_on_pier(SCENE_LOOT_CRYSTAL, Vector3(-1.4, 0.9, 6.2))
			_spawn_bonus_item_on_pier(SCENE_LOOT_CRYSTAL, Vector3(0.0, 0.9, 6.6))
			_spawn_bonus_item_on_pier(SCENE_LOOT_CRYSTAL, Vector3(1.4, 0.9, 6.2))
		else:
			_spawn_bonus_item_on_pier(SCENE_LOOT_PEARL, Vector3(-0.8, 0.9, 5.4))
			_spawn_bonus_item_on_pier(SCENE_LOOT_COAL, Vector3(0.8, 0.9, 5.4))

	if _is_authoritative() and _has_network_peers() and not multiplayer.get_peers().is_empty():
		_rpc_sync_island_objective_completed.rpc()

	island_objective_completed.emit(quest_index, archetype, global_position)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_island_objective_completed() -> void:
	if multiplayer.is_server():
		return
	set_objective_completed_visual(true)


func set_objective_completed_visual(completed: bool) -> void:
	is_objective_completed = completed
	var done_col := Color(0.24, 0.96, 0.54, 1.0)
	if objective_interactable != null:
		objective_interactable.is_enabled = not completed
	if beacon_light != null and is_instance_valid(beacon_light):
		beacon_light.light_color = done_col if completed else Color(1.0, 0.34, 0.14, 1.0)
	if _beacon_lens_mat != null and completed:
		_beacon_lens_mat.albedo_color = done_col
		_beacon_lens_mat.emission = done_col
	if beacon != null and completed:
		beacon.label = "%s [CONCLUÍDO]" % island_title
		beacon.is_active = false
	if status_label != null and completed:
		status_label.text = "%s\nOBJETIVO CONCLUÍDO — RETORNE AO BUNKER!" % island_title
		status_label.modulate = done_col


func _on_island_boss_defeated(_creature_id: StringName, defeat_pos: Vector3) -> void:
	if _boss_defeat_emitted:
		return
	_boss_defeat_emitted = true
	set_objective_completed_visual(true)
	island_boss_defeated.emit(quest_index, defeat_pos)


func get_sonar_contact_info() -> Dictionary:
	return {
		"node": self,
		"quest_index": quest_index,
		"title": island_title,
		"world_position": global_position,
		"archetype": archetype,
		"biome_id": biome_id,
		"completed": is_objective_completed,
	}


func serialize_descriptor() -> Dictionary:
	return {
		"quest_index": quest_index,
		"quest_seed": quest_seed,
		"archetype": archetype,
		"biome_id": String(biome_id),
		"title": island_title,
		"pos": global_position,
		"tier": difficulty_tier,
		"completed": is_objective_completed,
	}


func _spawn_ambient_guards(rng: RandomNumberGenerator, count: int, scene_paths: PackedStringArray) -> void:
	if scene_paths.is_empty():
		return
	for i in range(count):
		var path: String = scene_paths[rng.randi_range(0, scene_paths.size() - 1)]
		if not ResourceLoader.exists(path):
			continue
		var ps: PackedScene = load(path) as PackedScene
		if ps == null:
			continue
		var guard := ps.instantiate() as Node3D
		if guard == null:
			continue
		guard.set_meta(&"_sector_dynamic", true)
		add_child(guard)
		var ang: float = float(i) * TAU / float(maxi(1, count)) + rng.randf_range(-0.4, 0.4)
		var r: float = rng.randf_range(12.0, 17.0)
		guard.position = Vector3(cos(ang) * r, rng.randf_range(1.5, 4.5), sin(ang) * r)
		var hc: HealthComponent = WeaponHitUtils.find_health_component(guard, false)
		if hc != null and difficulty_tier > 1:
			hc.max_health *= 1.0 + float(difficulty_tier - 1) * 0.25
			hc.current_health = hc.max_health
		_spawned_sub_nodes.append(guard)


func _spawn_bonus_item_on_pier(scene_path: String, local_offset: Vector3) -> void:
	if not ResourceLoader.exists(scene_path):
		return
	var ps: PackedScene = load(scene_path) as PackedScene
	if ps == null:
		return
	var item := ps.instantiate() as Node3D
	if item == null:
		return
	item.set_meta(&"_dynamic_sync", true)
	item.set_meta(&"_sector_dynamic", true)
	var parent_target: Node = get_tree().current_scene if get_tree() != null else null
	if parent_target == null:
		parent_target = get_parent()
	if parent_target == null:
		parent_target = self
	parent_target.add_child(item)
	item.global_position = global_position + local_offset
	if item is RigidBody3D:
		var rb := item as RigidBody3D
		rb.gravity_scale = 0.06
		rb.linear_damp = 2.0
	_spawned_sub_nodes.append(item)


func _create_objective_interactable(
	node_name: String,
	local_pos: Vector3,
	box_size: Vector3,
	prompt: String,
	hold_sec: float
) -> Interactable3D:
	var area := Interactable3D.new()
	area.name = node_name
	area.collision_layer = 16
	area.collision_mask = 0
	area.action_prompt = prompt
	area.hold_duration = hold_sec
	area.position = local_pos
	var shape_node := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = box_size
	shape_node.shape = box
	area.add_child(shape_node)
	add_child(area)
	return area


func _create_world_label(node_name: String, local_pos: Vector3, text_str: String, col: Color) -> Label3D:
	var lbl := Label3D.new()
	lbl.name = node_name
	lbl.position = local_pos
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.pixel_size = 0.0085
	lbl.modulate = col
	lbl.text = text_str
	lbl.font_size = 34
	lbl.outline_size = 7
	lbl.width = 580.0
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(lbl)
	return lbl


func _add_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, rot_euler: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot_euler
	parent.add_child(mi)


func _add_box_col(parent: StaticBody3D, pos: Vector3, size: Vector3, mat: Material, rot_euler: Vector3 = Vector3.ZERO) -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = pos
	col.rotation = rot_euler
	parent.add_child(col)
	_add_box(col, Vector3.ZERO, size, mat)


func _add_cylinder_col(
	parent: StaticBody3D,
	pos: Vector3,
	top_r: float,
	bot_r: float,
	height: float,
	segments: int,
	mat: Material
) -> void:
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = maxf(top_r, bot_r)
	shape.height = height
	col.shape = shape
	col.position = pos
	parent.add_child(col)

	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = height
	cm.radial_segments = segments
	cm.material = mat
	mi.mesh = cm
	col.add_child(mi)


func _add_sphere(parent: Node3D, pos: Vector3, radius: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 14
	sm.rings = 8
	sm.material = mat
	mi.mesh = sm
	mi.position = pos
	parent.add_child(mi)


func _make_mat(albedo: Color, metallic_val: float, roughness_val: float, emissive: Color, emissive_energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.metallic = metallic_val
	mat.roughness = roughness_val
	if emissive_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emissive
		mat.emission_energy_multiplier = emissive_energy
	return mat


func _clear_built_nodes() -> void:
	for n in _spawned_sub_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_spawned_sub_nodes.clear()
	for child in get_children():
		child.queue_free()
	collision_body = null
	objective_interactable = null
	beacon = null
	beacon_light = null
	boss_spawn_anchor = null
	status_label = null
	spawned_boss = null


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
