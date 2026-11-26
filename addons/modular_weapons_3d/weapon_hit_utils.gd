class_name WeaponHitUtils
extends RefCounted
## Utilitário compartilhado de resolução de impactos para armas melee, raycast e projéteis.
## Evita duplicação entre ModularWeapon3D e WeaponProjectile3D e desacopla o combate via HealthComponent e hooks opcionais.


static func is_node_craft_hull(node: Node) -> bool:
	if node == null:
		return false
	var cursor: Node = node
	while cursor != null:
		if cursor is CraftHullBlock3D or cursor.is_in_group(&"craft_bodies"):
			return true
		cursor = cursor.get_parent()
	return false


static func find_health_component(target: Node, allow_craft_hull: bool = false) -> HealthComponent:
	if target == null:
		return null
	if not allow_craft_hull and is_node_craft_hull(target):
		return null

	if target.has_meta(&"health_component"):
		var meta_hc: Variant = target.get_meta(&"health_component")
		if meta_hc is HealthComponent and is_instance_valid(meta_hc):
			return meta_hc as HealthComponent

	for child in target.get_children():
		if child is HealthComponent:
			return child as HealthComponent

	var parent := target.get_parent()
	if parent != null and (allow_craft_hull or not is_node_craft_hull(parent)):
		for child in parent.get_children():
			if child is HealthComponent:
				return child as HealthComponent
	return null


static func apply_hit(
	weapon_def: WeaponDefinition,
	target: Node,
	hit_pos: Vector3,
	hit_normal: Vector3,
	shot_dir: Vector3,
	attacker: Node3D
) -> Dictionary:
	var result := {
		"damaged": false,
		"damage_dealt": 0.0,
		"knockback_applied": false,
		"pinned": false,
		"cleaned": false,
		"is_craft_hull": is_node_craft_hull(target),
	}
	if weapon_def == null or target == null:
		return result

	var dir := shot_dir.normalized() if shot_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var allow_hull := weapon_def.damage_craft_hull

	var hc := find_health_component(target, allow_hull)
	if hc != null and weapon_def.damage > 0.0:
		hc.take_damage(weapon_def.damage)
		result["damaged"] = true
		result["damage_dealt"] = weapon_def.damage

	if target.has_method("apply_weapon_hit"):
		target.call("apply_weapon_hit", {
			"weapon_id": weapon_def.weapon_id,
			"damage": 0.0 if (result["is_craft_hull"] and not allow_hull) else weapon_def.damage,
			"knockback": dir * weapon_def.knockback_force,
			"hit_pos": hit_pos,
			"hit_normal": hit_normal,
			"attacker": attacker,
			"pin_duration": weapon_def.pin_duration_sec,
			"cleans_surfaces": weapon_def.cleans_surfaces,
		})

	if weapon_def.knockback_force > 0.0:
		if target is RigidBody3D:
			var rb := target as RigidBody3D
			if not rb.freeze:
				rb.apply_central_impulse(dir * weapon_def.knockback_force)
				result["knockback_applied"] = true
		elif target.has_method("apply_external_jolt") and target != attacker:
			target.call("apply_external_jolt", dir * (weapon_def.knockback_force * 0.45), 0.25, false)
			result["knockback_applied"] = true

	if weapon_def.pin_duration_sec > 0.0:
		if target.has_method("apply_status_pin"):
			target.call("apply_status_pin", weapon_def.pin_duration_sec, hit_pos)
			result["pinned"] = true
		elif target is RigidBody3D and not result["is_craft_hull"]:
			var rb_pin := target as RigidBody3D
			var until_sec := Time.get_ticks_msec() * 0.001 + weapon_def.pin_duration_sec
			rb_pin.set_meta(&"_staple_pinned_until", until_sec)
			rb_pin.linear_velocity *= 0.15
			rb_pin.angular_velocity *= 0.15
			result["pinned"] = true

	if weapon_def.cleans_surfaces:
		if target.has_method("clean_surface"):
			target.call("clean_surface", maxf(weapon_def.damage, 10.0))
			result["cleaned"] = true
		elif target.has_method("extinguish"):
			target.call("extinguish")
			result["cleaned"] = true

	return result
