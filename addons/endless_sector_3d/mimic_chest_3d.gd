class_name MimicChest3D
extends StaticBody3D
## Bau Mimico Abissal Low-Poly:
## Disfarcado como um LootChest3D normal. Entreabre a tampa com olhos vermelhos quando jogadores se aproximam (<=8m).
## Abrir com [E] dispara uma mordida/armadilha (26 de dano). Destrui-lo com armas libera 3 loots raros!

signal mimic_triggered(mimic: MimicChest3D, victim: Node)
signal mimic_defeated(mimic: MimicChest3D, drops: Array[Node3D])

const DROP_SCENES: Array[String] = [
	"res://game/submarine_coop/items/item_ancient_relic.tscn",
	"res://game/submarine_coop/items/item_bio_amber.tscn",
	"res://game/submarine_coop/items/item_admiral_compass.tscn",
	"res://game/submarine_coop/items/item_kraken_bell.tscn",
]

@export var max_hp: float = 70.0
@export var ambush_damage: float = 26.0

var health_component: HealthComponent = null
var is_revealed: bool = false
var is_dead: bool = false

var _lid_pivot: Node3D = null
var _eyes_node: Node3D = null
var _eye_light: OmniLight3D = null
var _interactable: Interactable3D = null
var _sfx: SpatialSoundEmitter3D = null
var _scan_accum: float = 0.0
var _snap_timer: float = 0.0


func _ready() -> void:
	add_to_group(&"mimic_chests")
	add_to_group(&"damageable_targets")
	collision_layer = 1
	collision_mask = 0

	health_component = HealthComponent.new()
	health_component.name = "HealthComponent"
	health_component.max_health = max_hp
	health_component.current_health = max_hp
	add_child(health_component)
	set_meta(&"health_component", health_component)
	health_component.depleted.connect(_on_mimic_depleted)

	_build_visuals()


func _process(delta: float) -> void:
	if is_dead:
		if _lid_pivot != null:
			_lid_pivot.rotation.x = lerpf(_lid_pivot.rotation.x, -1.35, clampf(delta * 5.0, 0.0, 1.0))
		return

	_scan_accum += delta
	if _scan_accum >= 0.2:
		_scan_accum = 0.0
		_scan_nearby_players()

	if _snap_timer > 0.0:
		_snap_timer = maxf(0.0, _snap_timer - delta)

	if _lid_pivot != null:
		var target_x: float = -0.62 if _snap_timer > 0.0 else (-0.28 if is_revealed else 0.0)
		_lid_pivot.rotation.x = lerpf(_lid_pivot.rotation.x, target_x, clampf(delta * 10.0, 0.0, 1.0))
	if _eyes_node != null:
		_eyes_node.visible = is_revealed


func take_damage(amount: float) -> void:
	if is_dead or amount <= 0.0 or health_component == null:
		return
	is_revealed = true
	health_component.take_damage(amount)


func apply_weapon_hit(hit_info: Dictionary) -> void:
	if is_dead:
		return
	if _sfx != null:
		_sfx.play_sfx()
	var dmg: float = float(hit_info.get("damage", 25.0))
	if dmg > 0.0:
		take_damage(dmg)


func trigger_ambush(victim: Node = null) -> void:
	if is_dead:
		return
	is_revealed = true
	_snap_timer = 0.45
	if _sfx != null:
		_sfx.play_sfx()
	if victim != null and is_instance_valid(victim):
		if victim.has_method(&"take_damage"):
			victim.call(&"take_damage", ambush_damage, "Emboscada de Baú Mímico")
		elif victim.has_method(&"apply_damage"):
			victim.call(&"apply_damage", ambush_damage, "Emboscada de Baú Mímico")
		if victim.has_method(&"apply_external_jolt") and victim is Node3D:
			var push: Vector3 = ((victim as Node3D).global_position - global_position).normalized()
			victim.call(&"apply_external_jolt", (push + Vector3.UP * 0.6).normalized() * 7.5, 0.6)
	mimic_triggered.emit(self, victim)


func _on_mimic_depleted() -> void:
	if is_dead:
		return
	is_dead = true
	if _interactable != null:
		_interactable.is_enabled = false
	if _eye_light != null:
		_eye_light.visible = false

	var drops: Array[Node3D] = []
	if _is_authoritative():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(global_position) ^ int(Time.get_ticks_usec())
		var parent_t: Node = get_tree().current_scene if get_tree() != null else null
		if parent_t == null:
			parent_t = get_parent()
		if parent_t != null:
			for i: int in range(3):
				var p: String = DROP_SCENES[(i + rng.randi_range(0, 1)) % DROP_SCENES.size()]
				if not ResourceLoader.exists(p):
					continue
				var ps: PackedScene = load(p) as PackedScene
				if ps == null:
					continue
				var item := ps.instantiate() as Node3D
				if item == null:
					continue
				item.set_meta(&"_dynamic_sync", true)
				parent_t.add_child(item)
				var ang: float = float(i) * TAU / 3.0
				item.global_position = global_position + Vector3(cos(ang) * 0.65, 1.3 + float(i) * 0.18, sin(ang) * 0.65)
				if item is RigidBody3D:
					(item as RigidBody3D).gravity_scale = 0.08
					(item as RigidBody3D).apply_central_impulse(Vector3(cos(ang) * 1.3, 1.7, sin(ang) * 1.3))
				drops.append(item)

	mimic_defeated.emit(self, drops)


func _scan_nearby_players() -> void:
	if not is_inside_tree():
		return
	var players: Array[Node] = get_tree().get_nodes_in_group(&"players")
	var near: bool = false
	for p in players:
		if p is Node3D and is_instance_valid(p):
			if (p as Node3D).global_position.distance_to(global_position) <= 8.0:
				near = true
				break
	if near and not is_revealed:
		is_revealed = true
		if _eye_light != null:
			_eye_light.visible = true
			_eye_light.light_energy = 2.4


func _on_interacted(interactor: Node) -> void:
	if is_dead:
		return
	trigger_ambush(interactor)


func _build_visuals() -> void:
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.42, 0.25, 0.14, 1.0)
	wood_mat.roughness = 0.78

	var brass_mat := StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.85, 0.66, 0.22, 1.0)
	brass_mat.metallic = 0.8
	brass_mat.roughness = 0.35

	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color(1.0, 0.12, 0.16, 1.0)
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(1.0, 0.12, 0.16, 1.0)
	eye_mat.emission_energy_multiplier = 3.2

	var tooth_mat := StandardMaterial3D.new()
	tooth_mat.albedo_color = Color(0.95, 0.92, 0.82, 1.0)

	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.3, 0.95, 0.9)
	col.shape = bs
	col.position = Vector3(0.0, 0.48, 0.0)
	add_child(col)

	var base_box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.25, 0.58, 0.85)
	base_box.mesh = bm
	base_box.material_override = wood_mat
	base_box.position = Vector3(0.0, 0.29, 0.0)
	add_child(base_box)

	_lid_pivot = Node3D.new()
	_lid_pivot.name = "MimicLidPivot"
	_lid_pivot.position = Vector3(0.0, 0.58, -0.42)
	add_child(_lid_pivot)

	var lid_box := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(1.28, 0.32, 0.88)
	lid_box.mesh = lm
	lid_box.material_override = brass_mat
	lid_box.position = Vector3(0.0, 0.16, 0.42)
	_lid_pivot.add_child(lid_box)

	_eyes_node = Node3D.new()
	_eyes_node.name = "MimicEyes"
	_eyes_node.position = Vector3(0.0, 0.62, 0.26)
	_eyes_node.visible = false
	add_child(_eyes_node)

	for ex: float in [-0.24, 0.24]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.09
		em.height = 0.16
		em.radial_segments = 6
		em.rings = 3
		eye.mesh = em
		eye.material_override = eye_mat
		eye.position = Vector3(ex, 0.0, 0.0)
		_eyes_node.add_child(eye)

	for tx: float in [-0.42, -0.14, 0.14, 0.42]:
		var tooth := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.08, 0.16, 0.06)
		tooth.mesh = tm
		tooth.material_override = tooth_mat
		tooth.position = Vector3(tx, -0.02, 0.14)
		_eyes_node.add_child(tooth)

	_eye_light = OmniLight3D.new()
	_eye_light.position = Vector3(0.0, 0.8, 0.4)
	_eye_light.light_color = Color(1.0, 0.15, 0.18, 1.0)
	_eye_light.light_energy = 0.4
	_eye_light.omni_range = 8.0
	_eye_light.visible = false
	_eye_light.shadow_enabled = false
	_eye_light.distance_fade_enabled = true
	_eye_light.distance_fade_begin = 16.0
	_eye_light.distance_fade_length = 8.0
	add_child(_eye_light)

	_interactable = Interactable3D.new()
	_interactable.name = "MimicOpenInteractable"
	_interactable.collision_layer = 16
	_interactable.collision_mask = 0
	_interactable.action_prompt = "[E] Abrir Baú de Tesouro"
	_interactable.hold_duration = 0.35
	var icol := CollisionShape3D.new()
	var isp := SphereShape3D.new()
	isp.radius = 1.6
	icol.shape = isp
	icol.position = Vector3(0.0, 0.6, 0.0)
	_interactable.add_child(icol)
	add_child(_interactable)
	_interactable.interaction_completed.connect(_on_interacted)

	_sfx = SpatialSoundEmitter3D.new()
	_sfx.name = "MimicSound"
	_sfx.preset_id = &"creature_aggro"
	_sfx.base_volume_db = 2.0
	_sfx.max_distance = 32.0
	add_child(_sfx)


func _is_authoritative() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()
