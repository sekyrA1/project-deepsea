class_name CarnivorousPlant3D
extends StaticBody3D
## Planta Carnivora Abissal Low-Poly:
## - Atrai jogadores em EVA com um bulbo bioluminescente falso
## - Morde jogadores que entram na area de ataque (telegrafo curto + dano + impulso)
## - Pode ser destruida (HealthComponent) para dropar loot biologico raro

signal plant_killed(plant: CarnivorousPlant3D, world_pos: Vector3)

const SCENE_BIO_AMBER: String = "res://game/submarine_coop/items/item_bio_amber.tscn"

@export var max_hp: float = 60.0
@export var bite_damage: float = 22.0
@export var bite_cooldown_sec: float = 2.8
@export var telegraph_sec: float = 0.32
@export var biome_accent_color: Color = Color(0.95, 0.28, 0.42, 1.0)
@export var stem_color: Color = Color(0.14, 0.34, 0.16, 1.0)

var health_component: HealthComponent = null
var is_dead: bool = false

var _jaw_left: Node3D = null
var _jaw_right: Node3D = null
var _lure_light: OmniLight3D = null
var _bite_area: Area3D = null
var _sfx: SpatialSoundEmitter3D = null
var _bite_cooldown: float = 0.0
var _telegraph_timer: float = 0.0
var _pending_victim: Node = null
var _jaw_angle: float = 0.55
var _time: float = 0.0


func _ready() -> void:
	add_to_group(&"carnivorous_plants")
	add_to_group(&"damageable_targets")
	collision_layer = 1
	collision_mask = 0

	health_component = HealthComponent.new()
	health_component.name = "HealthComponent"
	health_component.max_health = max_hp
	health_component.current_health = max_hp
	add_child(health_component)
	set_meta(&"health_component", health_component)
	health_component.depleted.connect(_on_plant_depleted)

	_build_lowpoly_visuals()
	_build_bite_area()
	_build_audio()


func _process(delta: float) -> void:
	_time += delta
	if _bite_cooldown > 0.0:
		_bite_cooldown = maxf(0.0, _bite_cooldown - delta)

	if is_dead:
		_jaw_angle = lerpf(_jaw_angle, 1.15, clampf(delta * 4.0, 0.0, 1.0))
		_apply_jaw_pose()
		return

	if _telegraph_timer > 0.0:
		_telegraph_timer -= delta
		_jaw_angle = lerpf(_jaw_angle, 0.95, clampf(delta * 14.0, 0.0, 1.0))
		if _telegraph_timer <= 0.0:
			_execute_bite()
	else:
		var target_a: float = 0.12 if _bite_cooldown > 1.8 else (0.56 + sin(_time * 2.4) * 0.08)
		_jaw_angle = lerpf(_jaw_angle, target_a, clampf(delta * 8.0, 0.0, 1.0))

	_apply_jaw_pose()
	if _lure_light != null:
		_lure_light.light_energy = 1.6 + 0.7 * sin(_time * 3.8)


func _apply_jaw_pose() -> void:
	if _jaw_left != null:
		_jaw_left.rotation.z = _jaw_angle
	if _jaw_right != null:
		_jaw_right.rotation.z = -_jaw_angle


func take_damage(amount: float) -> void:
	if is_dead or amount <= 0.0 or health_component == null:
		return
	health_component.take_damage(amount)


func apply_weapon_hit(_hit_info: Dictionary) -> void:
	if _sfx != null:
		_sfx.play_sfx()


func _on_bite_body_entered(body: Node3D) -> void:
	if is_dead or _bite_cooldown > 0.0 or _telegraph_timer > 0.0:
		return
	if body == null or not body.is_in_group(&"players"):
		return
	_pending_victim = body
	_telegraph_timer = telegraph_sec


func _execute_bite() -> void:
	_bite_cooldown = bite_cooldown_sec
	_jaw_angle = 0.06
	if _sfx != null:
		_sfx.play_sfx()

	if _pending_victim != null and is_instance_valid(_pending_victim):
		var v3 := _pending_victim as Node3D
		if v3 != null and v3.global_position.distance_to(global_position + Vector3(0.0, 2.2, 0.0)) <= 4.2:
			if _pending_victim.has_method(&"take_damage"):
				_pending_victim.call(&"take_damage", bite_damage, "Mordida de Planta Carnívora")
			elif _pending_victim.has_method(&"apply_damage"):
				_pending_victim.call(&"apply_damage", bite_damage, "Mordida de Planta Carnívora")
			if _pending_victim.has_method(&"apply_external_jolt"):
				var push_dir: Vector3 = (v3.global_position - global_position).normalized()
				_pending_victim.call(&"apply_external_jolt", (push_dir + Vector3.UP * 0.5).normalized() * 6.5, 0.55)
	_pending_victim = null


func _on_plant_depleted() -> void:
	if is_dead:
		return
	is_dead = true
	if _lure_light != null:
		_lure_light.visible = false
	if _bite_area != null:
		_bite_area.monitoring = false
	if _is_authoritative() and ResourceLoader.exists(SCENE_BIO_AMBER):
		var ps: PackedScene = load(SCENE_BIO_AMBER) as PackedScene
		if ps != null:
			var drop := ps.instantiate() as Node3D
			if drop != null:
				drop.set_meta(&"_dynamic_sync", true)
				var parent_t: Node = get_tree().current_scene if get_tree() != null else get_parent()
				if parent_t != null:
					parent_t.add_child(drop)
					drop.global_position = global_position + Vector3(0.0, 2.5, 0.0)
	plant_killed.emit(self, global_position)


func _build_lowpoly_visuals() -> void:
	var stem_mat := StandardMaterial3D.new()
	stem_mat.albedo_color = stem_color
	stem_mat.roughness = 0.85

	var jaw_mat := StandardMaterial3D.new()
	jaw_mat.albedo_color = stem_color.lerp(biome_accent_color, 0.35)
	jaw_mat.roughness = 0.72

	var tooth_mat := StandardMaterial3D.new()
	tooth_mat.albedo_color = Color(0.92, 0.90, 0.80, 1.0)
	tooth_mat.roughness = 0.45

	var lure_mat := StandardMaterial3D.new()
	lure_mat.albedo_color = biome_accent_color
	lure_mat.emission_enabled = true
	lure_mat.emission = biome_accent_color
	lure_mat.emission_energy_multiplier = 2.4

	# Base / caule
	var col := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 0.95
	cs.height = 2.4
	col.shape = cs
	col.position = Vector3(0.0, 1.2, 0.0)
	add_child(col)

	var stem := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.55
	sm.bottom_radius = 1.05
	sm.height = 2.2
	sm.radial_segments = 6
	stem.mesh = sm
	stem.material_override = stem_mat
	stem.position = Vector3(0.0, 1.1, 0.0)
	add_child(stem)

	# Mandibula esquerda e direita (articuladas)
	_jaw_left = Node3D.new()
	_jaw_left.position = Vector3(-0.35, 2.0, 0.0)
	add_child(_jaw_left)
	_build_jaw_half(_jaw_left, -1.0, jaw_mat, tooth_mat)

	_jaw_right = Node3D.new()
	_jaw_right.position = Vector3(0.35, 2.0, 0.0)
	add_child(_jaw_right)
	_build_jaw_half(_jaw_right, 1.0, jaw_mat, tooth_mat)

	# Bulbo isca brilhante no centro
	var lure := MeshInstance3D.new()
	var lm := SphereMesh.new()
	lm.radius = 0.36
	lm.height = 0.72
	lm.radial_segments = 6
	lm.rings = 3
	lure.mesh = lm
	lure.material_override = lure_mat
	lure.position = Vector3(0.0, 2.55, 0.0)
	add_child(lure)

	_lure_light = OmniLight3D.new()
	_lure_light.position = Vector3(0.0, 2.8, 0.0)
	_lure_light.light_color = biome_accent_color
	_lure_light.light_energy = 2.0
	_lure_light.omni_range = 10.0
	add_child(_lure_light)


func _build_jaw_half(pivot: Node3D, side_sign: float, jaw_mat: Material, tooth_mat: Material) -> void:
	var pod := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.35, 2.1, 1.9)
	pod.mesh = bm
	pod.material_override = jaw_mat
	pod.position = Vector3(side_sign * 0.25, 0.95, 0.0)
	pivot.add_child(pod)

	for tz: float in [-0.65, 0.0, 0.65]:
		var tooth := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = 0.02
		tm.bottom_radius = 0.14
		tm.height = 0.55
		tm.radial_segments = 4
		tooth.mesh = tm
		tooth.material_override = tooth_mat
		tooth.position = Vector3(-side_sign * 0.28, 1.75, tz)
		tooth.rotation.z = side_sign * 1.35
		pivot.add_child(tooth)


func _build_bite_area() -> void:
	_bite_area = Area3D.new()
	_bite_area.name = "BiteTriggerArea"
	_bite_area.collision_layer = 0
	_bite_area.collision_mask = 4
	_bite_area.position = Vector3(0.0, 2.4, 0.0)
	var c := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 2.65
	c.shape = sp
	_bite_area.add_child(c)
	add_child(_bite_area)
	_bite_area.body_entered.connect(_on_bite_body_entered)


func _build_audio() -> void:
	_sfx = SpatialSoundEmitter3D.new()
	_sfx.name = "PlantSnapSound"
	_sfx.preset_id = &"creature_bonk"
	_sfx.base_volume_db = 1.0
	_sfx.max_distance = 22.0
	add_child(_sfx)


func _is_authoritative() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()
