class_name CraftImpactPropagator3D
extends Node
## Propaga colisões externas de qualquer veículo para os ocupantes internos
## e aplica dano estrutural localizado por colisor/coordenada do grid ou raio de explosão,
## com fallback aleatório para veículos sem mapeamento de grid.

signal craft_impacted(world_impulse: Vector3, severity: float)
signal localized_impact_applied(grid_coord: Variant, face_bit: int, hit_world_pos: Vector3, severity: float)

@export var craft_body: Node3D
@export var grid_assembler: GridCraftAssembler3D
@export var environment_zone: PhysicsEnvironmentZone3D
@export var breakable_modules: Array[HealthComponent] = []
@export var disarm_players_above_severity: float = 6.5

@export_group("Dano Localizado e Splash")
@export var impact_damage_scale: float = 4.5
@export var splash_radius_meters: float = 2.2
@export var splash_damage_falloff: float = 0.30
@export var min_severity_for_splash: float = 7.0
@export var max_splash_modules_per_hit: int = 2


func _ready() -> void:
	if craft_body == null and get_parent() is Node3D:
		craft_body = get_parent() as Node3D


func trigger_impact(collision_normal: Vector3, impact_strength: float) -> void:
	var impulse := collision_normal.normalized() * impact_strength
	_broadcast_occupant_jolt(impulse, impact_strength)

	var intact_modules := _get_intact_modules()
	if not intact_modules.is_empty():
		var random_module := intact_modules.pick_random()
		random_module.take_damage(impact_strength * impact_damage_scale)

	craft_impacted.emit(impulse, impact_strength)


func trigger_localized_impact(
	hit_local_shape: Object,
	hit_world_pos: Vector3,
	collision_normal: Vector3,
	impact_strength: float,
	custom_splash_radius: float = -1.0
) -> void:
	var impulse := collision_normal.normalized() * impact_strength
	_broadcast_occupant_jolt(impulse, impact_strength)

	var base_damage := impact_strength * impact_damage_scale
	var direct_target := _resolve_health_from_shape(hit_local_shape)
	var hit_coord: Variant = null
	var hit_face_bit: int = 0
	if hit_local_shape is Object:
		if hit_local_shape.has_meta(&"grid_coord"):
			hit_coord = hit_local_shape.get_meta(&"grid_coord")
		if hit_local_shape.has_meta(&"face_bit"):
			hit_face_bit = int(hit_local_shape.get_meta(&"face_bit"))

	var damaged_any := false
	if direct_target != null and not direct_target.is_depleted():
		direct_target.take_damage(base_damage)
		damaged_any = true
		if hit_coord == null and direct_target.has_meta(&"grid_coord"):
			hit_coord = direct_target.get_meta(&"grid_coord")
		if hit_face_bit == 0 and direct_target.has_meta(&"face_bit"):
			hit_face_bit = int(direct_target.get_meta(&"face_bit"))

	var effective_radius := custom_splash_radius if custom_splash_radius >= 0.0 else (
		splash_radius_meters if impact_strength >= min_severity_for_splash else 0.0
	)
	if effective_radius > 0.0 and hit_world_pos != Vector3.ZERO:
		var splash_count := _apply_radial_damage(
			hit_world_pos,
			effective_radius,
			base_damage * splash_damage_falloff,
			max_splash_modules_per_hit,
			direct_target
		)
		if splash_count > 0:
			damaged_any = true

	if not damaged_any:
		var fallback := _find_closest_intact_module(hit_world_pos)
		if fallback == null:
			var intact := _get_intact_modules()
			if not intact.is_empty():
				fallback = intact.pick_random()
		if fallback != null:
			fallback.take_damage(base_damage)
			if hit_coord == null and fallback.has_meta(&"grid_coord"):
				hit_coord = fallback.get_meta(&"grid_coord")
			if hit_face_bit == 0 and fallback.has_meta(&"face_bit"):
				hit_face_bit = int(fallback.get_meta(&"face_bit"))

	localized_impact_applied.emit(hit_coord, hit_face_bit, hit_world_pos, impact_strength)
	craft_impacted.emit(impulse, impact_strength)


func trigger_explosion_at(
	explosion_world_pos: Vector3,
	impulse_dir: Vector3,
	impact_strength: float,
	radius_meters: float = 3.4,
	max_affected_modules: int = 3
) -> void:
	var nrm := impulse_dir.normalized() if not impulse_dir.is_zero_approx() else Vector3.UP
	var impulse := nrm * impact_strength
	_broadcast_occupant_jolt(impulse, impact_strength)

	var base_damage := impact_strength * impact_damage_scale
	var hit_count := _apply_radial_damage(
		explosion_world_pos,
		maxf(radius_meters, 0.5),
		base_damage,
		maxi(max_affected_modules, 1),
		null
	)

	var hit_coord: Variant = null
	if grid_assembler != null:
		hit_coord = grid_assembler.world_to_grid_coord(explosion_world_pos)

	if hit_count == 0:
		var closest := _find_closest_intact_module(explosion_world_pos)
		if closest == null:
			var intact := _get_intact_modules()
			if not intact.is_empty():
				closest = intact.pick_random()
		if closest != null:
			closest.take_damage(base_damage)

	localized_impact_applied.emit(hit_coord, 0, explosion_world_pos, impact_strength)
	craft_impacted.emit(impulse, impact_strength)


func _broadcast_occupant_jolt(impulse: Vector3, impact_strength: float) -> void:
	if environment_zone != null:
		environment_zone.broadcast_jolt_to_occupants(
			-impulse * 1.35,
			clampf(impact_strength / 12.0, 0.2, 1.0),
			impact_strength >= disarm_players_above_severity
		)


func _get_intact_modules() -> Array[HealthComponent]:
	var intact: Array[HealthComponent] = []
	for m in breakable_modules:
		if is_instance_valid(m) and not m.is_depleted():
			intact.append(m)
	return intact


func _resolve_health_from_shape(hit_local_shape: Object) -> HealthComponent:
	if hit_local_shape == null or not (hit_local_shape is Object):
		return null

	if craft_body != null and hit_local_shape.has_meta(&"face_node_path"):
		var face_path: NodePath = hit_local_shape.get_meta(&"face_node_path")
		var face_node := craft_body.get_node_or_null(face_path)
		if face_node != null:
			for child in face_node.get_children():
				if child is HealthComponent:
					return child as HealthComponent

	if hit_local_shape.has_meta(&"grid_coord"):
		var coord: Vector3i = hit_local_shape.get_meta(&"grid_coord")
		var face_bit: int = int(hit_local_shape.get_meta(&"face_bit", 0))
		for m in breakable_modules:
			if not is_instance_valid(m) or m.is_depleted():
				continue
			if m.has_meta(&"grid_coord") and m.get_meta(&"grid_coord") == coord:
				if face_bit == 0 or (m.has_meta(&"face_bit") and int(m.get_meta(&"face_bit")) == face_bit):
					return m
	return null


func _apply_radial_damage(
	world_pos: Vector3,
	radius: float,
	max_damage: float,
	max_count: int,
	exclude: HealthComponent
) -> int:
	if radius <= 0.0 or max_damage <= 0.0 or max_count <= 0:
		return 0

	var candidates: Array[Dictionary] = []
	for m in breakable_modules:
		if not is_instance_valid(m) or m.is_depleted() or m == exclude:
			continue
		var mod_pos := _get_module_world_position(m)
		if mod_pos == null:
			continue
		var dist := (mod_pos as Vector3).distance_to(world_pos)
		if dist <= radius:
			candidates.append({"hc": m, "dist": dist})

	if candidates.is_empty():
		return 0

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	var count := mini(max_count, candidates.size())
	for i in range(count):
		var hc := candidates[i]["hc"] as HealthComponent
		var dist: float = candidates[i]["dist"]
		var falloff := lerpf(1.0, 0.45, clampf(dist / radius, 0.0, 1.0))
		hc.take_damage(max_damage * falloff)
	return count


func _find_closest_intact_module(world_pos: Vector3) -> HealthComponent:
	if world_pos == Vector3.ZERO:
		return null
	var best: HealthComponent = null
	var best_dist := INF
	for m in breakable_modules:
		if not is_instance_valid(m) or m.is_depleted():
			continue
		var mod_pos := _get_module_world_position(m)
		if mod_pos == null:
			continue
		var dist := (mod_pos as Vector3).distance_to(world_pos)
		if dist < best_dist:
			best_dist = dist
			best = m
	return best


func _get_module_world_position(hc: HealthComponent) -> Variant:
	var p := hc.get_parent()
	if p is Node3D:
		return (p as Node3D).global_position
	if grid_assembler != null and craft_body != null and hc.has_meta(&"grid_coord"):
		var local_p := grid_assembler.grid_coord_to_local_pos(hc.get_meta(&"grid_coord"))
		return craft_body.to_global(local_p)
	return null
