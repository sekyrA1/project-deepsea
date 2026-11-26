class_name SubmarineTorpedoCannon3D
extends Node
## Canhão naval de proa do submarino. Pode ser disparado do console do leme ou ao pilotar
## (Clique Esquerdo), consumindo vapor opcionalmente e usando dano escalável via SectorEconomyManager.

signal torpedo_fired(projectile: Node3D)

@export var craft_body: Node3D
@export var grid_assembler: GridCraftAssembler3D
@export var steam_container: ResourceContainerNode
@export var fire_sound: SpatialSoundEmitter3D
@export var projectile_scene: PackedScene
@export var base_damage: float = 55.0
@export var projectile_speed: float = 34.0
@export var knockback_force: float = 28.0
@export var steam_cost: float = 6.0
@export var cooldown_sec: float = 1.35

var _next_fire_sec: float = 0.0
var _cached_def: WeaponDefinition


func _ready() -> void:
	add_to_group(&"submarine_cannons")
	_rebuild_weapon_def()


func _rebuild_weapon_def() -> void:
	_cached_def = WeaponDefinition.new()
	_cached_def.weapon_id = &"sub_torpedo_cannon"
	_cached_def.display_name = "Canhão de Torpedo"
	_cached_def.fire_mode = WeaponDefinition.FireMode.PROJECTILE
	_cached_def.damage = base_damage
	_cached_def.knockback_force = knockback_force
	_cached_def.projectile_speed = projectile_speed
	_cached_def.projectile_gravity_scale = 0.02
	_cached_def.hit_sound_preset = &"explosion_boom"
	_cached_def.damage_craft_hull = false


func get_effective_damage() -> float:
	var bonus := 0.0
	if is_inside_tree():
		for eco in get_tree().get_nodes_in_group(&"economy_managers"):
			if "cannon_damage_bonus" in eco:
				bonus = maxf(bonus, float(eco.get("cannon_damage_bonus")))
	return base_damage + bonus


func try_fire(caller: Node3D = null) -> bool:
	if not _is_authoritative() or craft_body == null or projectile_scene == null:
		return false
	var now := Time.get_ticks_msec() * 0.001
	if now < _next_fire_sec:
		return false
	if steam_container != null and steam_cost > 0.0:
		if steam_container.current_value < steam_cost:
			return false
		steam_container.add_amount(-steam_cost)

	_next_fire_sec = now + maxf(0.25, cooldown_sec)
	if _cached_def == null:
		_rebuild_weapon_def()
	_cached_def.damage = get_effective_damage()

	var proj := projectile_scene.instantiate() as WeaponProjectile3D
	if proj == null:
		return false
	var target_parent := get_tree().current_scene
	if target_parent == null:
		target_parent = craft_body.get_parent() if craft_body.get_parent() != null else self
	target_parent.add_child(proj)

	var aim_dir := (-craft_body.global_transform.basis.z).normalized()
	proj.global_position = _compute_bow_muzzle_world_pos()
	proj.scale = Vector3(1.6, 1.6, 1.6)
	proj.setup(_cached_def, caller if caller != null else craft_body, craft_body, aim_dir)

	if fire_sound != null:
		fire_sound.stream = ProceduralSoundLibrary.get_stream(&"carrot_whistle", false)
		fire_sound.play_sfx()

	torpedo_fired.emit(proj)
	return true


func _compute_bow_muzzle_world_pos() -> Vector3:
	var forward_local := Vector3(0.0, 1.2, -6.2)
	if grid_assembler != null:
		var min_z := 99999.0
		var cell_size := grid_assembler.get_cell_size()
		for c in grid_assembler.get_all_coords():
			min_z = minf(min_z, float(c.z) * cell_size.z)
		if min_z < 90000.0:
			forward_local.z = min_z - cell_size.z * 0.65 - 1.2
	return craft_body.to_global(forward_local)


func _is_authoritative() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()
