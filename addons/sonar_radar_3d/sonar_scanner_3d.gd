class_name SonarScanner3D
extends Node
## Scanner sonar modular 3D. Detecta criaturas, loot solto, perigos e waypoints/bosses ao redor
## da origem configurada, filtrando itens internos do próprio veículo.

enum FilterMode {
	ALL,
	LOOT_ONLY,
	ENEMIES_ONLY,
	WAYPOINTS_ONLY,
}

signal scan_updated(blips: Array, counts: Dictionary)
signal filter_changed(new_filter: int, filter_label: String)
signal range_changed(new_range: float)

@export var origin_node: Node3D
@export var ignored_environment_zone: PhysicsEnvironmentZone3D
@export var base_scan_range: float = 120.0
@export var sweep_interval_sec: float = 0.12
@export var sweep_speed_rad: float = 2.4
@export var sonar_ping_sound: SpatialSoundEmitter3D
@export var ping_cooldown_sec: float = 2.5

var current_filter: FilterMode = FilterMode.ALL
var bonus_range: float = 0.0
var biome_interference: float = 0.0
var sweep_angle_rad: float = 0.0
var last_blips: Array[Dictionary] = []
var last_counts: Dictionary = {
	"enemy": 0,
	"loot": 0,
	"hazard": 0,
	"waypoint": 0,
	"boss": 0,
}

var _scan_timer: float = 0.0
var _next_ping_sec: float = 0.0
var _seen_ids: Dictionary = {}


func _ready() -> void:
	add_to_group(&"sonar_scanners")


func _physics_process(delta: float) -> void:
	sweep_angle_rad = wrapf(sweep_angle_rad + sweep_speed_rad * delta, 0.0, TAU)
	_scan_timer += delta
	if _scan_timer >= maxf(0.05, sweep_interval_sec):
		_scan_timer = 0.0
		scan_now()


func set_biome_interference(level: float) -> void:
	biome_interference = clampf(level, 0.0, 0.85)


func get_effective_range() -> float:
	var eco_bonus := 0.0
	if is_inside_tree():
		for eco in get_tree().get_nodes_in_group(&"economy_managers"):
			if "radar_range_bonus" in eco:
				eco_bonus = maxf(eco_bonus, float(eco.get("radar_range_bonus")))
	var base_total: float = base_scan_range + bonus_range + eco_bonus
	return base_total * (1.0 - biome_interference * 0.25)


func boost_range(extra: float) -> void:
	bonus_range = maxf(0.0, bonus_range + extra)
	range_changed.emit(get_effective_range())
	scan_now()


func cycle_filter() -> void:
	var next_val := (int(current_filter) + 1) % 4
	set_filter(next_val as FilterMode)


func set_filter(filter_mode: FilterMode) -> void:
	current_filter = filter_mode
	filter_changed.emit(int(current_filter), get_filter_label())
	scan_now()


func get_filter_label() -> String:
	match current_filter:
		FilterMode.LOOT_ONLY:
			return "LOOT"
		FilterMode.ENEMIES_ONLY:
			return "INIMIGOS"
		FilterMode.WAYPOINTS_ONLY:
			return "ROTAS / BOSS"
		_:
			return "TODOS"


func trigger_manual_ping() -> void:
	_play_ping_sfx(true)
	scan_now()


func scan_now() -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var counts := { "enemy": 0, "loot": 0, "hazard": 0, "waypoint": 0, "boss": 0 }
	if not is_inside_tree() or origin_node == null or not is_instance_valid(origin_node):
		last_blips = results
		last_counts = counts
		scan_updated.emit(results, counts)
		return results

	var origin_xform := origin_node.global_transform
	var origin_pos := origin_xform.origin
	var inv_basis := origin_xform.basis.inverse()
	var effective_range := get_effective_range()
	var tracked_nodes: Dictionary = {}
	var has_new_signal := false

	# 1. Beacons explícitos (Boss, Waypoints, Bunker/Loja, PoIs)
	for n in get_tree().get_nodes_in_group(&"sonar_beacons"):
		if not (n is SonarBeacon3D) or not is_instance_valid(n):
			continue
		var b := n as SonarBeacon3D
		if not b.is_active:
			continue
		var cat := _category_to_key(b.category)
		_try_append_target(b, cat, b.label, origin_pos, inv_basis, effective_range, b.max_detect_distance, tracked_nodes, counts, results)

	# 2. Criaturas marinhas & bosses
	for c in get_tree().get_nodes_in_group(&"sea_creatures"):
		if not (c is Node3D) or not is_instance_valid(c):
			continue
		var c_node := c as Node3D
		if not c_node.visible:
			continue
		var is_boss := c_node.is_in_group(&"boss_creatures")
		var cat_key := "boss" if is_boss else "enemy"
		var c_name := "BOSS" if is_boss else "Criatura"
		_try_append_target(c_node, cat_key, c_name, origin_pos, inv_basis, effective_range, 0.0, tracked_nodes, counts, results)

	# 3. Loot e sucata solta fora do submarino
	for item_body in get_tree().get_nodes_in_group(&"grabbable_bodies"):
		if not (item_body is Node3D) or not is_instance_valid(item_body):
			continue
		if _is_inside_ignored_craft(item_body):
			continue
		var grab := item_body.get_node_or_null("Grabbable3D") as Grabbable3D
		if grab == null or grab.current_holder != null:
			continue
		if grab.has_tag(&"boss_trophy"):
			_try_append_target(item_body as Node3D, "boss", grab.get_display_name(), origin_pos, inv_basis, effective_range, 0.0, tracked_nodes, counts, results)
			continue
		if not (grab.has_tag(&"loot") or grab.has_tag(&"currency_scrap") or grab.has_tag(&"fuel") or grab.has_tag(&"hull_repair_kit")):
			continue
		_try_append_target(item_body as Node3D, "loot", grab.get_display_name(), origin_pos, inv_basis, effective_range, 0.0, tracked_nodes, counts, results)

	# 4. Minas e perigos externos
	for hz in get_tree().get_nodes_in_group(&"radar_hazards"):
		if not (hz is Node3D) or not is_instance_valid(hz) or not (hz as Node3D).visible:
			continue
		_try_append_target(hz as Node3D, "hazard", "Perigo", origin_pos, inv_basis, effective_range, 0.0, tracked_nodes, counts, results)

	for entry in results:
		var id := int(entry["id"])
		if not _seen_ids.has(id):
			_seen_ids[id] = true
			if entry["category"] in ["enemy", "boss", "loot"]:
				has_new_signal = true

	if has_new_signal:
		_play_ping_sfx(false)

	last_blips = results
	last_counts = counts
	scan_updated.emit(results, counts)
	return results


func _try_append_target(
	target: Node3D,
	category: String,
	label: String,
	origin_pos: Vector3,
	inv_basis: Basis,
	effective_range: float,
	custom_max_range: float,
	tracked_nodes: Dictionary,
	counts: Dictionary,
	results: Array[Dictionary]
) -> void:
	var tid := target.get_instance_id()
	if tracked_nodes.has(tid):
		return
	tracked_nodes[tid] = true

	var world_delta := target.global_position - origin_pos
	var dist := world_delta.length()
	var limit := custom_max_range if custom_max_range > 0.0 else effective_range
	# Waypoints e bosses são mostrados na borda do disco mesmo se mais distantes que o alcance
	var always_pin_edge := category == "waypoint" or category == "boss"
	if dist > limit and not always_pin_edge:
		return

	counts[category] = int(counts.get(category, 0)) + 1
	if not _passes_filter(category):
		return

	var local_delta := inv_basis * world_delta
	var horiz := Vector2(local_delta.x, local_delta.z) # -Z é proa/frente -> topo do radar (-Y 2D)
	var norm_radius := clampf(horiz.length() / maxf(1.0, limit), 0.0, 0.96)
	var norm_dir := horiz.normalized() if horiz.length_squared() > 0.0001 else Vector2.ZERO
	results.append({
		"id": tid,
		"category": category,
		"label": label,
		"distance": dist,
		"norm_pos": norm_dir * norm_radius,
		"is_edge": dist > limit,
		"node": target,
	})


func _passes_filter(category: String) -> bool:
	match current_filter:
		FilterMode.LOOT_ONLY:
			return category == "loot"
		FilterMode.ENEMIES_ONLY:
			return category == "enemy" or category == "boss"
		FilterMode.WAYPOINTS_ONLY:
			return category == "waypoint" or category == "boss"
		_:
			return true


func _is_inside_ignored_craft(node: Node) -> bool:
	if ignored_environment_zone != null and is_instance_valid(ignored_environment_zone):
		return ignored_environment_zone.occupants.has(node)
	for zone in get_tree().get_nodes_in_group(&"craft_environment_zones"):
		if zone is PhysicsEnvironmentZone3D and (zone as PhysicsEnvironmentZone3D).occupants.has(node):
			return true
	return false


func _category_to_key(cat: SonarBeacon3D.Category) -> String:
	match cat:
		SonarBeacon3D.Category.ENEMY:
			return "enemy"
		SonarBeacon3D.Category.LOOT:
			return "loot"
		SonarBeacon3D.Category.HAZARD:
			return "hazard"
		SonarBeacon3D.Category.BOSS:
			return "boss"
		_:
			return "waypoint"


func _play_ping_sfx(force: bool) -> void:
	if sonar_ping_sound == null:
		return
	var now := Time.get_ticks_msec() * 0.001
	if not force and now < _next_ping_sec:
		return
	_next_ping_sec = now + ping_cooldown_sec
	sonar_ping_sound.stream = ProceduralSoundLibrary.get_stream(&"sonar_ping", false)
	sonar_ping_sound.play_sfx()
