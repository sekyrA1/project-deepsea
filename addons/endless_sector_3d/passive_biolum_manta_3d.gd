class_name PassiveBiolumManta3D
extends Node3D
## Arraia Bioluminescente Pacifica Low-Poly:
## Criatura gigante pacifica que plana sobre o bioma com luz suave.
## Jogadores em EVA podem nadar ate suas costas e colher cracas de Ambar Bioluminescente sem fere-la.

signal barnacles_harvested(manta: PassiveBiolumManta3D, spawned_item: Node3D)

const SCENE_BIO_AMBER: String = "res://game/submarine_coop/items/item_bio_amber.tscn"
const SCENE_FALLBACK_PEARL: String = "res://game/submarine_coop/items/item_scrap_pearl.tscn"

@export var glide_radius: float = 24.0
@export var glide_speed: float = 0.28
@export var accent_color: Color = Color(0.28, 0.92, 1.0, 1.0)
@export var regrow_duration_sec: float = 45.0

var can_harvest: bool = true

var _anchor_pos: Vector3 = Vector3.ZERO
var _angle: float = 0.0
var _regrow_timer: float = 0.0
var _manta_body: Node3D = null
var _wing_left: Node3D = null
var _wing_right: Node3D = null
var _barnacle_group: Node3D = null
var _interactable: Interactable3D = null
var _glow_light: OmniLight3D = null
var _sfx: SpatialSoundEmitter3D = null


func _ready() -> void:
	add_to_group(&"passive_mantas")
	_anchor_pos = position
	_build_manta_visuals()


func _process(delta: float) -> void:
	_angle += delta * glide_speed
	if not can_harvest:
		_regrow_timer = maxf(0.0, _regrow_timer - delta)
		if _regrow_timer <= 0.0:
			can_harvest = true
			_apply_harvest_state()

	var next_local := Vector3(
		cos(_angle) * glide_radius,
		sin(_angle * 2.0) * 1.8,
		sin(_angle) * glide_radius * 0.72
	)
	if _manta_body != null:
		var look_next := Vector3(
			cos(_angle + 0.06) * glide_radius,
			sin((_angle + 0.06) * 2.0) * 1.8,
			sin(_angle + 0.06) * glide_radius * 0.72
		)
		var dir: Vector3 = look_next - next_local
		_manta_body.position = next_local
		if dir.length_squared() > 0.001:
			_manta_body.rotation.y = atan2(dir.x, dir.z)

	var flap: float = sin(_angle * 7.5) * 0.28
	if _wing_left != null:
		_wing_left.rotation.z = flap
	if _wing_right != null:
		_wing_right.rotation.z = -flap


func harvest_barnacles(_interactor: Node = null) -> Node3D:
	if not can_harvest:
		return null
	can_harvest = false
	_regrow_timer = regrow_duration_sec
	_apply_harvest_state()

	if _sfx != null:
		_sfx.play_sfx()

	var drop: Node3D = null
	var scene_path: String = SCENE_BIO_AMBER if ResourceLoader.exists(SCENE_BIO_AMBER) else SCENE_FALLBACK_PEARL
	if ResourceLoader.exists(scene_path):
		var ps: PackedScene = load(scene_path) as PackedScene
		if ps != null:
			drop = ps.instantiate() as Node3D
			if drop != null:
				drop.set_meta(&"_dynamic_sync", true)
				var parent_t: Node = get_tree().current_scene if get_tree() != null else null
				if parent_t == null:
					parent_t = get_parent()
				if parent_t != null:
					parent_t.add_child(drop)
					var spawn_p: Vector3 = _manta_body.global_position if _manta_body != null else global_position
					drop.global_position = spawn_p + Vector3(0.0, 1.2, 0.0)
					if drop is RigidBody3D:
						(drop as RigidBody3D).gravity_scale = 0.06

	barnacles_harvested.emit(self, drop)
	return drop


func _on_interacted(interactor: Node) -> void:
	if not can_harvest:
		return
	harvest_barnacles(interactor)


func _apply_harvest_state() -> void:
	if _barnacle_group != null:
		_barnacle_group.visible = can_harvest
	if _interactable != null:
		_interactable.is_enabled = can_harvest
	if _glow_light != null:
		_glow_light.light_energy = 2.6 if can_harvest else 1.2


func _build_manta_visuals() -> void:
	_manta_body = Node3D.new()
	_manta_body.name = "MantaBody"
	add_child(_manta_body)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.10, 0.20, 0.30, 1.0)
	body_mat.roughness = 0.55

	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = accent_color
	glow_mat.emission_enabled = true
	glow_mat.emission = accent_color
	glow_mat.emission_energy_multiplier = 2.0

	var torso := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(1.8, 0.42, 3.2)
	torso.mesh = tm
	torso.material_override = body_mat
	_manta_body.add_child(torso)

	var tail := MeshInstance3D.new()
	var tlm := BoxMesh.new()
	tlm.size = Vector3(0.16, 0.14, 3.4)
	tail.mesh = tlm
	tail.material_override = body_mat
	tail.position = Vector3(0.0, 0.0, -3.1)
	_manta_body.add_child(tail)

	_wing_left = Node3D.new()
	_wing_left.position = Vector3(-0.9, 0.0, 0.1)
	_manta_body.add_child(_wing_left)
	var wl_mi := MeshInstance3D.new()
	var wlm := BoxMesh.new()
	wlm.size = Vector3(2.8, 0.18, 2.2)
	wl_mi.mesh = wlm
	wl_mi.material_override = body_mat
	wl_mi.position = Vector3(-1.35, 0.0, 0.0)
	_wing_left.add_child(wl_mi)

	_wing_right = Node3D.new()
	_wing_right.position = Vector3(0.9, 0.0, 0.1)
	_manta_body.add_child(_wing_right)
	var wr_mi := MeshInstance3D.new()
	wr_mi.mesh = wlm
	wr_mi.material_override = body_mat
	wr_mi.position = Vector3(1.35, 0.0, 0.0)
	_wing_right.add_child(wr_mi)

	_barnacle_group = Node3D.new()
	_barnacle_group.name = "BiolumBarnacles"
	_barnacle_group.position = Vector3(0.0, 0.34, 0.0)
	_manta_body.add_child(_barnacle_group)

	for pos_off: Vector3 in [Vector3(-0.35, 0.0, 0.4), Vector3(0.4, 0.0, -0.2), Vector3(0.0, 0.05, 0.85)]:
		var b := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.14
		bm.bottom_radius = 0.24
		bm.height = 0.36
		bm.radial_segments = 6
		b.mesh = bm
		b.material_override = glow_mat
		b.position = pos_off
		_barnacle_group.add_child(b)

	_glow_light = OmniLight3D.new()
	_glow_light.position = Vector3(0.0, 0.9, 0.0)
	_glow_light.light_color = accent_color
	_glow_light.light_energy = 2.6
	_glow_light.omni_range = 20.0
	_glow_light.shadow_enabled = false
	_glow_light.distance_fade_enabled = true
	_glow_light.distance_fade_begin = 28.0
	_glow_light.distance_fade_length = 12.0
	_manta_body.add_child(_glow_light)

	_interactable = Interactable3D.new()
	_interactable.name = "MantaHarvestInteractable"
	_interactable.collision_layer = 16
	_interactable.collision_mask = 0
	_interactable.action_prompt = "[E] Colher Cracas Bioluminescentes"
	_interactable.hold_duration = 0.8
	var icol := CollisionShape3D.new()
	var isp := SphereShape3D.new()
	isp.radius = 2.4
	icol.shape = isp
	_interactable.add_child(icol)
	_manta_body.add_child(_interactable)
	_interactable.interaction_completed.connect(_on_interacted)

	_sfx = SpatialSoundEmitter3D.new()
	_sfx.name = "MantaSound"
	_sfx.preset_id = &"sonar_ping"
	_sfx.base_volume_db = -3.0
	_sfx.max_distance = 32.0
	_manta_body.add_child(_sfx)
