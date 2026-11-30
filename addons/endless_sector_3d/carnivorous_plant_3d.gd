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

static var _shared_col_shape: CylinderShape3D = null
static var _shared_bite_shape: SphereShape3D = null
static var _shared_stem_mesh: CylinderMesh = null
static var _shared_lure_mesh: SphereMesh = null
static var _shared_pod_mesh: BoxMesh = null
static var _shared_tooth_mesh: CylinderMesh = null
static var _shared_tooth_mat: StandardMaterial3D = null
static var _shared_color_mats: Dictionary = {}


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


static func _get_cached_mat(key: String, col: Color, rough: float, emit_e: float = 0.0) -> StandardMaterial3D:
	if _shared_color_mats.has(key):
		return _shared_color_mats[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if emit_e > 0.01:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit_e
	_shared_color_mats[key] = m
	return m


func _build_lowpoly_visuals() -> void:
	if _shared_col_shape == null:
		_shared_col_shape = CylinderShape3D.new()
		_shared_col_shape.radius = 0.95
		_shared_col_shape.height = 2.4
		_shared_bite_shape = SphereShape3D.new()
		_shared_bite_shape.radius = 2.65
		_shared_stem_mesh = CylinderMesh.new()
		_shared_stem_mesh.top_radius = 0.55
		_shared_stem_mesh.bottom_radius = 1.05
		_shared_stem_mesh.height = 2.2
		_shared_stem_mesh.radial_segments = 6
		_shared_lure_mesh = SphereMesh.new()
		_shared_lure_mesh.radius = 0.36
		_shared_lure_mesh.height = 0.72
		_shared_lure_mesh.radial_segments = 6
		_shared_lure_mesh.rings = 3
		_shared_pod_mesh = BoxMesh.new()
		_shared_pod_mesh.size = Vector3(0.35, 2.1, 1.9)
		_shared_tooth_mesh = CylinderMesh.new()
		_shared_tooth_mesh.top_radius = 0.02
		_shared_tooth_mesh.bottom_radius = 0.14
		_shared_tooth_mesh.height = 0.55
		_shared_tooth_mesh.radial_segments = 4
		_shared_tooth_mat = StandardMaterial3D.new()
		_shared_tooth_mat.albedo_color = Color(0.92, 0.90, 0.80, 1.0)
		_shared_tooth_mat.roughness = 0.45

	var sk: String = "st_%d_%d_%d" % [int(roundf(stem_color.r * 25.0)), int(roundf(stem_color.g * 25.0)), int(roundf(stem_color.b * 25.0))]
	var ak: String = "ac_%d_%d_%d" % [int(roundf(biome_accent_color.r * 25.0)), int(roundf(biome_accent_color.g * 25.0)), int(roundf(biome_accent_color.b * 25.0))]
	var stem_mat: StandardMaterial3D = _get_cached_mat(sk, stem_color, 0.85, 0.0)
	var jaw_mat: StandardMaterial3D = _get_cached_mat("jw_" + sk + ak, stem_color.lerp(biome_accent_color, 0.35), 0.72, 0.0)
	var lure_mat: StandardMaterial3D = _get_cached_mat("lr_" + ak, biome_accent_color, 0.35, 2.5)

	# Base / caule
	var col := CollisionShape3D.new()
	col.shape = _shared_col_shape
	col.position = Vector3(0.0, 1.2, 0.0)
	add_child(col)

	var stem := MeshInstance3D.new()
	stem.mesh = _shared_stem_mesh
	stem.material_override = stem_mat
	stem.position = Vector3(0.0, 1.1, 0.0)
	add_child(stem)

	# Mandibula esquerda e direita (articuladas)
	_jaw_left = Node3D.new()
	_jaw_left.position = Vector3(-0.35, 2.0, 0.0)
	add_child(_jaw_left)
	_build_jaw_half(_jaw_left, -1.0, jaw_mat, _shared_tooth_mat)

	_jaw_right = Node3D.new()
	_jaw_right.position = Vector3(0.35, 2.0, 0.0)
	add_child(_jaw_right)
	_build_jaw_half(_jaw_right, 1.0, jaw_mat, _shared_tooth_mat)

	# Bulbo isca brilhante no centro (emissivo puro: economiza dezenas de OmniLight3D por setor)
	var lure := MeshInstance3D.new()
	lure.mesh = _shared_lure_mesh
	lure.material_override = lure_mat
	lure.position = Vector3(0.0, 2.55, 0.0)
	add_child(lure)


func _build_jaw_half(pivot: Node3D, side_sign: float, jaw_mat: Material, tooth_mat: Material) -> void:
	var pod := MeshInstance3D.new()
	pod.mesh = _shared_pod_mesh
	pod.material_override = jaw_mat
	pod.position = Vector3(side_sign * 0.25, 0.95, 0.0)
	pivot.add_child(pod)

	for tz: float in [-0.65, 0.0, 0.65]:
		var tooth := MeshInstance3D.new()
		tooth.mesh = _shared_tooth_mesh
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
	c.shape = _shared_bite_shape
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
