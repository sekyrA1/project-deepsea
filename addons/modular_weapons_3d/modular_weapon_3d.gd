class_name ModularWeapon3D
extends Node
## Componente modular de arma acoplado a um Grabbable3D.
## Suporta projéteis, jato d'água recarregável na água, combate melee (frigideira) e arpão com cabo (desentupidor).

signal fired(weapon_def: WeaponDefinition, holder: Node3D)
signal ammo_changed(current: int, maximum: int)
signal hit_landed(target: Node, hit_pos: Vector3, result: Dictionary)
signal reload_started(duration_sec: float)
signal reload_finished(current_ammo: int, max_ammo: int)

@export var definition: WeaponDefinition
@export var grabbable: Grabbable3D
@export var muzzle_marker: Marker3D
@export var fire_particles: GPUParticles3D
@export var fire_sound: SpatialSoundEmitter3D
@export var hit_sound: SpatialSoundEmitter3D
@export var tether_beam_mesh: MeshInstance3D

var _current_ammo: int = -1
var _refill_accum: float = 0.0
var _next_fire_sec: float = 0.0
var _tether_hide_at_sec: float = 0.0
var _reloading: bool = false
var _reload_timer: float = 0.0
var _reload_duration: float = 0.0
var _pending_reload_amount: int = 0
var _water_pump_active: bool = false


func _ready() -> void:
	if grabbable == null:
		grabbable = get_parent().get_node_or_null("Grabbable3D") as Grabbable3D
	if grabbable != null:
		grabbable.activated_in_hand.connect(_on_activated_in_hand)

	if definition != null:
		_current_ammo = definition.max_ammo
		if fire_sound != null and definition.fire_sound_preset != &"":
			fire_sound.preset_id = definition.fire_sound_preset
			fire_sound.stream = ProceduralSoundLibrary.get_stream(definition.fire_sound_preset, false)
		if hit_sound != null and definition.hit_sound_preset != &"":
			hit_sound.preset_id = definition.hit_sound_preset
			hit_sound.stream = ProceduralSoundLibrary.get_stream(definition.hit_sound_preset, false)

	if tether_beam_mesh != null:
		tether_beam_mesh.visible = false


func _physics_process(delta: float) -> void:
	var now := Time.get_ticks_msec() * 0.001
	if tether_beam_mesh != null and tether_beam_mesh.visible and now >= _tether_hide_at_sec:
		tether_beam_mesh.visible = false

	if _reloading:
		_reload_timer -= delta
		if _water_pump_active:
			if _is_submerged() and definition != null and definition.max_ammo > 0:
				var rate: float = maxf(definition.water_manual_refill_rate, definition.refill_in_water_rate * 2.5)
				_refill_accum += rate * delta
				if _refill_accum >= 1.0:
					var add_w: int = int(floorf(_refill_accum))
					_refill_accum -= float(add_w)
					refill_ammo(add_w)
				if _current_ammo >= definition.max_ammo or _reload_timer <= 0.0:
					_finish_reload()
			else:
				_finish_reload()
		elif _reload_timer <= 0.0:
			if _pending_reload_amount > 0:
				refill_ammo(_pending_reload_amount)
			_finish_reload()
		return

	if definition == null or definition.max_ammo <= 0 or definition.refill_in_water_rate <= 0.0:
		return
	if _current_ammo >= definition.max_ammo:
		return
	if not _is_submerged():
		return

	_refill_accum += definition.refill_in_water_rate * delta
	if _refill_accum >= 1.0:
		var added := int(floorf(_refill_accum))
		_refill_accum -= float(added)
		refill_ammo(added)


func _finish_reload() -> void:
	_reloading = false
	_water_pump_active = false
	_reload_timer = 0.0
	_pending_reload_amount = 0
	var max_a: int = definition.max_ammo if definition != null else -1
	reload_finished.emit(_current_ammo, max_a)


func is_reloading() -> bool:
	return _reloading


func get_reload_progress() -> float:
	if not _reloading or _reload_duration <= 0.001:
		return 0.0
	return clampf(1.0 - (_reload_timer / _reload_duration), 0.0, 1.0)


func uses_water_refill() -> bool:
	return definition != null and definition.max_ammo > 0 and (definition.refill_in_water_rate > 0.0 or definition.water_manual_refill_rate > 0.0)


func needs_ammo_item() -> bool:
	return definition != null and definition.max_ammo > 0 and definition.reload_ammo_type != &""


func try_reload(holder: Node3D) -> Dictionary:
	if definition == null or definition.max_ammo <= 0:
		return {"ok": false, "reason": ""}
	if _reloading:
		return {"ok": false, "reason": "Já recarregando..."}
	if _current_ammo >= definition.max_ammo:
		return {"ok": false, "reason": "Munição cheia (%d/%d)" % [_current_ammo, definition.max_ammo]}

	var needed: int = definition.max_ammo - _current_ammo

	# 1. Armas recarregáveis na água (ex: Pistola d'Água)
	if uses_water_refill():
		if not _is_submerged_for_holder(holder):
			if fire_sound != null:
				fire_sound.stream = ProceduralSoundLibrary.get_stream(definition.empty_sound_preset, false)
				fire_sound.play_sfx()
			return {"ok": false, "reason": "Entre na água para recarregar %s!" % definition.display_name}
		_reloading = true
		_water_pump_active = true
		_reload_duration = maxf(0.45, definition.reload_duration_sec)
		_reload_timer = _reload_duration
		_pending_reload_amount = 0
		if fire_sound != null and definition.reload_sound_preset != &"":
			fire_sound.stream = ProceduralSoundLibrary.get_stream(definition.reload_sound_preset, false)
			fire_sound.play_sfx()
		reload_started.emit(_reload_duration)
		return {"ok": true, "mode": &"water", "reason": "Bombeando água no reservatório..."}

	# 2. Armas que consomem itens reais de munição (Mochila ou outros slots da Hotbar)
	if needs_ammo_item():
		var equip_inv: PlayerEquipmentInventory3D = _find_equipment_inventory(holder)
		var taken: int = 0
		if equip_inv != null:
			taken = equip_inv.consume_ammo_for_reload(definition.reload_ammo_type, needed)
		if taken <= 0:
			if fire_sound != null:
				fire_sound.stream = ProceduralSoundLibrary.get_stream(definition.empty_sound_preset, false)
				fire_sound.play_sfx()
			var ammo_label: String = "grampos" if definition.reload_ammo_type == &"staples" else ("cenouras" if definition.reload_ammo_type == &"carrots" else String(definition.reload_ammo_type))
			return {"ok": false, "reason": "Sem %s na mochila ou hotbar!" % ammo_label}
		_reloading = true
		_water_pump_active = false
		_reload_duration = maxf(0.35, definition.reload_duration_sec)
		_reload_timer = _reload_duration
		_pending_reload_amount = taken
		if fire_sound != null and definition.reload_sound_preset != &"":
			fire_sound.stream = ProceduralSoundLibrary.get_stream(definition.reload_sound_preset, false)
			fire_sound.play_sfx()
		reload_started.emit(_reload_duration)
		return {"ok": true, "mode": &"ammo_item", "taken": taken, "reason": "Recarregando +%d..." % taken}

	return {"ok": false, "reason": ""}


func _find_equipment_inventory(holder: Node3D) -> PlayerEquipmentInventory3D:
	if holder == null:
		return null
	var direct: Node = holder.get_node_or_null("PlayerEquipmentInventory3D")
	if direct is PlayerEquipmentInventory3D:
		return direct as PlayerEquipmentInventory3D
	for child: Node in holder.find_children("*", "PlayerEquipmentInventory3D", true, false):
		if child is PlayerEquipmentInventory3D:
			return child as PlayerEquipmentInventory3D
	return null


func _is_submerged_for_holder(holder: Node3D) -> bool:
	var h: Node3D = holder if holder != null else (grabbable.current_holder if grabbable != null else null)
	if h == null:
		return false
	if "current_locomotion_mode" in h and h.get("current_locomotion_mode") != &"walk":
		return true
	if "vitals" in h:
		var v: Variant = h.get("vitals")
		if v != null and v is Node and (v as Node).has_method(&"is_submerged") and bool((v as Node).call(&"is_submerged")):
			return true
	return false


func get_current_ammo() -> int:
	return _current_ammo


func get_ammo_ratio() -> float:
	if definition == null or definition.max_ammo <= 0:
		return 1.0
	return clampf(float(_current_ammo) / float(definition.max_ammo), 0.0, 1.0)


func refill_ammo(amount: int) -> void:
	if definition == null or definition.max_ammo <= 0 or amount <= 0:
		return
	var next_val := mini(definition.max_ammo, _current_ammo + amount)
	if next_val != _current_ammo:
		_current_ammo = next_val
		ammo_changed.emit(_current_ammo, definition.max_ammo)


func try_fire(holder: Node3D) -> bool:
	if definition == null or _reloading:
		return false
	var now := Time.get_ticks_msec() * 0.001
	if now < _next_fire_sec:
		return false

	if definition.max_ammo > 0 and _current_ammo < definition.ammo_per_shot:
		_next_fire_sec = now + 0.18
		if fire_sound != null:
			fire_sound.stream = ProceduralSoundLibrary.get_stream(definition.empty_sound_preset, false)
			fire_sound.play_sfx()
		return false

	_next_fire_sec = now + maxf(0.05, definition.cooldown_sec)

	if definition.max_ammo > 0:
		_current_ammo = maxi(0, _current_ammo - definition.ammo_per_shot)
		ammo_changed.emit(_current_ammo, definition.max_ammo)

	_play_fire_fx(holder)

	if _is_authoritative():
		var fire_info := _get_safe_fire_origin_and_dir(holder)
		var origin: Vector3 = fire_info["origin"]
		var aim_dir: Vector3 = fire_info["dir"]
		match definition.fire_mode:
			WeaponDefinition.FireMode.PROJECTILE, WeaponDefinition.FireMode.STREAM_SPRAY:
				_fire_projectiles(origin, aim_dir, holder)
			WeaponDefinition.FireMode.RAYCAST_TETHER:
				_fire_raycast_tether(origin, aim_dir, holder)
			WeaponDefinition.FireMode.MELEE_SWEEP:
				_fire_melee_sweep(origin, aim_dir, holder)

	fired.emit(definition, holder)
	return true


func _on_activated_in_hand(holder: Node3D) -> void:
	try_fire(holder)


func _play_fire_fx(holder: Node3D) -> void:
	if fire_particles != null:
		fire_particles.restart()
		fire_particles.emitting = true

	if fire_sound != null:
		if definition.fire_sound_preset != &"":
			fire_sound.stream = ProceduralSoundLibrary.get_stream(definition.fire_sound_preset, false)
		fire_sound.play_sfx()

	if definition.recoil_impulse > 0.0 and holder != null and holder.has_method("apply_external_jolt"):
		var skip_recoil := false
		if definition.recoil_only_in_fluid_mode and "current_locomotion_mode" in holder:
			skip_recoil = holder.get("current_locomotion_mode") == &"walk"
		if not skip_recoil:
			var aim_dir := _get_aim_direction(holder)
			holder.call("apply_external_jolt", -aim_dir * definition.recoil_impulse, definition.camera_trauma, false)


func _get_effective_definition() -> WeaponDefinition:
	if definition == null:
		return null
	var bonus := 0.0
	if is_inside_tree():
		for eco in get_tree().get_nodes_in_group(&"economy_managers"):
			if "weapon_damage_bonus" in eco:
				bonus = maxf(bonus, float(eco.get("weapon_damage_bonus")))
	if bonus <= 0.0:
		return definition
	var copy := definition.duplicate() as WeaponDefinition
	copy.damage += bonus
	return copy


func _fire_projectiles(origin: Vector3, aim_dir: Vector3, holder: Node3D) -> void:
	var eff_def := _get_effective_definition()
	if eff_def == null or eff_def.projectile_scene == null:
		_fire_raycast_tether(origin, aim_dir, holder)
		return

	var parent_target := get_tree().current_scene
	if parent_target == null:
		parent_target = get_parent().get_parent() if get_parent() != null else self

	var count := maxi(1, eff_def.pellets_per_shot)
	var spread_rad := deg_to_rad(maxf(0.0, eff_def.projectile_spread_deg))
	var weapon_body := grabbable.body if grabbable != null else (get_parent() as Node3D)

	var space: PhysicsDirectSpaceState3D = (parent_target as Node3D).get_world_3d().direct_space_state if parent_target is Node3D else null
	var excludes: Array[RID] = []
	if holder is CollisionObject3D:
		excludes.append((holder as CollisionObject3D).get_rid())
	if weapon_body is CollisionObject3D:
		excludes.append((weapon_body as CollisionObject3D).get_rid())

	for i in count:
		var proj := eff_def.projectile_scene.instantiate() as WeaponProjectile3D
		if proj == null:
			continue
		parent_target.add_child(proj)
		var shot_dir := _apply_spread(aim_dir, spread_rad)
		var spawn_offset := 0.22
		if space != null:
			var q := PhysicsRayQueryParameters3D.create(origin, origin + shot_dir * spawn_offset)
			q.collision_mask = 3
			q.exclude = excludes
			var hit: Dictionary = space.intersect_ray(q)
			if not hit.is_empty():
				var hit_dist := origin.distance_to(hit.get("position", origin))
				spawn_offset = maxf(0.0, hit_dist - 0.06)
		proj.global_position = origin + shot_dir * spawn_offset
		proj.setup(eff_def, holder, weapon_body, shot_dir)


func _fire_raycast_tether(origin: Vector3, aim_dir: Vector3, holder: Node3D) -> void:
	var owner_world := get_parent() as Node3D
	if owner_world == null or not owner_world.is_inside_tree():
		return
	var space := owner_world.get_world_3d().direct_space_state
	if space == null:
		return

	var end_pos := origin + aim_dir * definition.max_range
	var query := PhysicsRayQueryParameters3D.create(origin, end_pos)
	query.collision_mask = 15 # World(1) + CraftHull(2) + Players(4) + Items(8)
	var excludes: Array[RID] = []
	if holder is CollisionObject3D:
		excludes.append((holder as CollisionObject3D).get_rid())
	if grabbable != null and grabbable.body != null:
		excludes.append(grabbable.body.get_rid())
	query.exclude = excludes

	var hit := space.intersect_ray(query)
	if hit.is_empty():
		_show_tether_beam(origin, origin + aim_dir * minf(definition.max_range * 0.45, 5.0))
		return

	var hit_pos: Vector3 = hit.get("position", end_pos)
	var hit_normal: Vector3 = hit.get("normal", -aim_dir)
	var hit_collider: Node = hit.get("collider", null) as Node
	_show_tether_beam(origin, hit_pos)

	var eff_def := _get_effective_definition()
	var result := WeaponHitUtils.apply_hit(eff_def, hit_collider, hit_pos, hit_normal, aim_dir, holder)
	_apply_tether_pull(hit_collider, origin, hit_pos, aim_dir, holder)
	_play_hit_sound()
	hit_landed.emit(hit_collider, hit_pos, result)


func _apply_tether_pull(target: Node, origin: Vector3, hit_pos: Vector3, aim_dir: Vector3, holder: Node3D) -> void:
	if definition.tether_pull_impulse <= 0.0:
		return
	if target is RigidBody3D and not (target as RigidBody3D).freeze:
		var pull_dir := (origin - hit_pos).normalized()
		pull_dir.y = clampf(pull_dir.y + 0.18, -1.0, 1.0)
		(target as RigidBody3D).apply_central_impulse(pull_dir.normalized() * definition.tether_pull_impulse)
	elif holder != null and holder.has_method("apply_external_jolt"):
		var in_fluid := true
		if "current_locomotion_mode" in holder:
			in_fluid = holder.get("current_locomotion_mode") != &"walk"
		if in_fluid:
			holder.call("apply_external_jolt", aim_dir * (definition.tether_pull_impulse * 0.7), 0.12, false)


func _fire_melee_sweep(origin: Vector3, aim_dir: Vector3, holder: Node3D) -> void:
	var owner_world := get_parent() as Node3D
	if owner_world == null or not owner_world.is_inside_tree():
		return
	var space := owner_world.get_world_3d().direct_space_state
	if space == null:
		return

	var sphere := SphereShape3D.new()
	sphere.radius = maxf(0.25, definition.melee_radius)
	var shape_query := PhysicsShapeQueryParameters3D.new()
	shape_query.shape = sphere
	shape_query.collision_mask = 15
	var center := origin + aim_dir * clampf(definition.max_range * 0.55, 0.5, 1.8)
	shape_query.transform = Transform3D(Basis.IDENTITY, center)
	var excludes: Array[RID] = []
	if holder is CollisionObject3D:
		excludes.append((holder as CollisionObject3D).get_rid())
	if grabbable != null and grabbable.body != null:
		excludes.append(grabbable.body.get_rid())
	shape_query.exclude = excludes

	var hits := space.intersect_shape(shape_query, 8)
	var hit_any := false
	var seen_ids := {}
	for entry in hits:
		var col := entry.get("collider", null) as Node
		if col == null or seen_ids.has(col.get_instance_id()):
			continue
		seen_ids[col.get_instance_id()] = true
		var target_pos := (col as Node3D).global_position if col is Node3D else center
		var eff_def := _get_effective_definition()
		var result := WeaponHitUtils.apply_hit(eff_def, col, target_pos, -aim_dir, aim_dir, holder)
		hit_landed.emit(col, target_pos, result)
		hit_any = true

	if hit_any:
		_play_hit_sound()


func _show_tether_beam(from_pos: Vector3, to_pos: Vector3) -> void:
	if tether_beam_mesh == null:
		return
	var span := to_pos - from_pos
	var dist := span.length()
	if dist < 0.05:
		return
	var mid := (from_pos + to_pos) * 0.5
	tether_beam_mesh.global_position = mid
	tether_beam_mesh.look_at(to_pos, Vector3.UP if absf(span.normalized().y) < 0.9 else Vector3.RIGHT)
	tether_beam_mesh.scale = Vector3(1.0, 1.0, dist)
	tether_beam_mesh.visible = true
	_tether_hide_at_sec = Time.get_ticks_msec() * 0.001 + 0.16


func _play_hit_sound() -> void:
	if hit_sound != null:
		if definition != null and definition.hit_sound_preset != &"":
			hit_sound.stream = ProceduralSoundLibrary.get_stream(definition.hit_sound_preset, false)
		hit_sound.play_sfx()


func _get_muzzle_position() -> Vector3:
	if muzzle_marker != null:
		return muzzle_marker.global_position
	if grabbable != null and grabbable.body != null:
		return grabbable.body.global_position
	if get_parent() is Node3D:
		return (get_parent() as Node3D).global_position
	return Vector3.ZERO


func _get_camera_ray_anchor(holder: Node3D) -> Dictionary:
	if holder != null:
		if "head_camera" in holder:
			var cam := holder.get("head_camera") as Node3D
			if cam != null:
				return {"origin": cam.global_position, "dir": (-cam.global_transform.basis.z).normalized()}
		if "head_pivot" in holder:
			var pivot := holder.get("head_pivot") as Node3D
			if pivot != null:
				return {"origin": pivot.global_position, "dir": (-pivot.global_transform.basis.z).normalized()}
		var cam_child := holder.find_child("Camera3D", true, false) as Node3D
		if cam_child != null:
			return {"origin": cam_child.global_position, "dir": (-cam_child.global_transform.basis.z).normalized()}
		return {"origin": holder.global_position + Vector3.UP * 1.25, "dir": (-holder.global_transform.basis.z).normalized()}
	var m_pos := _get_muzzle_position()
	var m_dir := (-muzzle_marker.global_transform.basis.z).normalized() if muzzle_marker != null else Vector3.FORWARD
	return {"origin": m_pos, "dir": m_dir}


func _get_safe_fire_origin_and_dir(holder: Node3D) -> Dictionary:
	var cam_info := _get_camera_ray_anchor(holder)
	var cam_origin: Vector3 = cam_info["origin"]
	var cam_dir: Vector3 = cam_info["dir"]
	var muzzle_pos := _get_muzzle_position()

	var owner_world := get_parent() as Node3D
	if owner_world == null or not owner_world.is_inside_tree():
		return {"origin": muzzle_pos, "dir": cam_dir}
	var space := owner_world.get_world_3d().direct_space_state
	if space == null:
		return {"origin": muzzle_pos, "dir": cam_dir}

	var excludes: Array[RID] = []
	if holder is CollisionObject3D:
		excludes.append((holder as CollisionObject3D).get_rid())
	if grabbable != null and grabbable.body != null:
		excludes.append(grabbable.body.get_rid())

	# 1. Garante que a boca da arma não atravesse uma parede entre a câmera e o muzzle
	var safe_origin := muzzle_pos
	var muzzle_span := muzzle_pos - cam_origin
	if muzzle_span.length_squared() > 0.0001:
		var q_wall := PhysicsRayQueryParameters3D.create(cam_origin, muzzle_pos)
		q_wall.collision_mask = 3 # World(1) + CraftHull(2)
		q_wall.exclude = excludes
		var wall_hit := space.intersect_ray(q_wall)
		if not wall_hit.is_empty():
			var w_pos: Vector3 = wall_hit.get("position", cam_origin)
			var w_nrm: Vector3 = wall_hit.get("normal", -cam_dir)
			safe_origin = w_pos + w_nrm * 0.08
			if (safe_origin - cam_origin).dot(muzzle_span) < 0.0:
				safe_origin = cam_origin

	# 2. Convergência da mira: projétil/raio segue a linha reta da câmera (centro da tela)
	var aim_range := maxf(definition.max_range if definition != null else 80.0, 80.0)
	var aim_end := cam_origin + cam_dir * aim_range
	var q_aim := PhysicsRayQueryParameters3D.create(cam_origin, aim_end)
	q_aim.collision_mask = 15
	q_aim.exclude = excludes
	var aim_hit := space.intersect_ray(q_aim)

	var target_point := aim_end
	if not aim_hit.is_empty():
		var hit_pos: Vector3 = aim_hit.get("position", aim_end)
		var hit_dist := cam_origin.distance_to(hit_pos)
		if hit_dist <= 0.65:
			# À queima-roupa, dispara da câmera na direção exata para não errar por parallax
			return {"origin": cam_origin + cam_dir * minf(0.12, hit_dist * 0.5), "dir": cam_dir}
		target_point = hit_pos

	var aim_dir := (target_point - safe_origin).normalized()
	if aim_dir.length_squared() < 0.0001:
		aim_dir = cam_dir
	return {"origin": safe_origin, "dir": aim_dir}


func _get_aim_direction(holder: Node3D) -> Vector3:
	return _get_safe_fire_origin_and_dir(holder)["dir"]


func _apply_spread(dir: Vector3, spread_rad: float) -> Vector3:
	if spread_rad <= 0.0001:
		return dir
	var yaw := randf_range(-spread_rad, spread_rad)
	var pitch := randf_range(-spread_rad, spread_rad)
	var basis := Basis.from_euler(Vector3(pitch, yaw, 0.0))
	return (basis * dir).normalized()


func _is_submerged() -> bool:
	return _is_submerged_for_holder(null)


func _is_authoritative() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()
