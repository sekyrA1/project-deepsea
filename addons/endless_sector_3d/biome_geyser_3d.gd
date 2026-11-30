class_name BiomeGeyser3D
extends Node3D
## Geiser Termal & Sifao Criogenico Low-Poly:
## - THERMAL (0): Empurra submarino/jogadores para cima e gera vapor/calor extra.
## - CRYO (1): Resfria reator/vapor e aplica arrasto hidrodinamico na velocidade.

enum GeyserType {
	THERMAL = 0,
	CRYO = 1,
}

@export var geyser_type: GeyserType = GeyserType.THERMAL
@export var column_height: float = 28.0
@export var column_radius: float = 5.5
@export var cycle_active_sec: float = 6.0
@export var cycle_dormant_sec: float = 4.0

var is_erupting: bool = true

var _cycle_timer: float = 0.0
var _plumes: Array[MeshInstance3D] = []
var _vent_light: OmniLight3D = null
var _area: Area3D = null
var _sfx: SpatialSoundEmitter3D = null


func _ready() -> void:
	add_to_group(&"biome_geysers")
	_build_geyser_visuals()


func _process(delta: float) -> void:
	_cycle_timer += delta
	var cycle_len: float = cycle_active_sec + cycle_dormant_sec
	var phase_t: float = fmod(_cycle_timer, maxf(1.0, cycle_len))
	var next_erupting: bool = phase_t < cycle_active_sec
	if next_erupting != is_erupting:
		is_erupting = next_erupting
		if is_erupting and _sfx != null:
			_sfx.play_sfx()

	if _vent_light != null:
		_vent_light.light_energy = (3.4 + sin(_cycle_timer * 7.0) * 0.8) if is_erupting else 0.7

	for i: int in range(_plumes.size()):
		var p: MeshInstance3D = _plumes[i]
		p.visible = is_erupting
		if is_erupting:
			var frac: float = fmod(_cycle_timer * 0.55 + float(i) / float(maxi(1, _plumes.size())), 1.0)
			p.position.y = 1.2 + frac * (column_height * 0.85)
			var s: float = 0.65 + frac * 1.1
			p.scale = Vector3(s, 0.75 + frac * 0.5, s)


func _physics_process(delta: float) -> void:
	if not is_erupting or _area == null or not is_inside_tree():
		return
	var bodies: Array[Node3D] = _area.get_overlapping_bodies()
	for body in bodies:
		if body == null or not is_instance_valid(body):
			continue
		if body.is_in_group(&"craft_bodies") and body is RigidBody3D:
			var rb := body as RigidBody3D
			if geyser_type == GeyserType.THERMAL:
				rb.apply_central_force(Vector3.UP * 520.0)
				_adjust_craft_energy(rb, 2.5 * delta)
			else:
				rb.linear_velocity *= maxf(0.2, 1.0 - 0.55 * delta)
				_adjust_craft_energy(rb, -2.0 * delta)
		elif body.is_in_group(&"players"):
			if geyser_type == GeyserType.THERMAL and body.has_method(&"apply_external_jolt"):
				body.call(&"apply_external_jolt", Vector3.UP * (9.5 * delta), 0.1)


func _adjust_craft_energy(craft: Node, delta_amount: float) -> void:
	var candidates: Array[Node] = craft.find_children("*", "ResourceContainerNode", true, false)
	for c in candidates:
		var rc := c as ResourceContainerNode
		if rc != null and (rc.resource_id == &"steam" or rc.resource_id == &"power" or rc.resource_id == &"boiler"):
			rc.add_amount(delta_amount)
			return


func _build_geyser_visuals() -> void:
	var rock_col: Color = Color(0.16, 0.14, 0.15, 1.0) if geyser_type == GeyserType.THERMAL else Color(0.55, 0.78, 0.92, 1.0)
	var glow_col: Color = Color(1.0, 0.42, 0.12, 1.0) if geyser_type == GeyserType.THERMAL else Color(0.32, 0.90, 1.0, 1.0)

	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = rock_col
	base_mat.roughness = 0.88

	var plume_mat := StandardMaterial3D.new()
	plume_mat.albedo_color = glow_col
	plume_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	plume_mat.albedo_color.a = 0.52
	plume_mat.emission_enabled = true
	plume_mat.emission = glow_col
	plume_mat.emission_energy_multiplier = 1.6

	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.15
	cm.bottom_radius = 2.85
	cm.height = 2.4
	cm.radial_segments = 7
	cone.mesh = cm
	cone.material_override = base_mat
	cone.position = Vector3(0.0, 1.1, 0.0)
	add_child(cone)

	for i: int in range(5):
		var plume := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.05
		sm.height = 1.75
		sm.radial_segments = 6
		sm.rings = 3
		plume.mesh = sm
		plume.material_override = plume_mat
		plume.position = Vector3(0.0, 2.0 + float(i) * 4.5, 0.0)
		add_child(plume)
		_plumes.append(plume)

	_vent_light = OmniLight3D.new()
	_vent_light.position = Vector3(0.0, 2.8, 0.0)
	_vent_light.light_color = glow_col
	_vent_light.light_energy = 3.2
	_vent_light.omni_range = 24.0
	_vent_light.shadow_enabled = false
	_vent_light.distance_fade_enabled = true
	_vent_light.distance_fade_begin = 30.0
	_vent_light.distance_fade_length = 12.0
	add_child(_vent_light)

	_area = Area3D.new()
	_area.name = "GeyserColumnArea"
	_area.collision_layer = 0
	_area.collision_mask = 7
	var acol := CollisionShape3D.new()
	var acs := CylinderShape3D.new()
	acs.radius = column_radius
	acs.height = column_height
	acol.shape = acs
	acol.position = Vector3(0.0, column_height * 0.5, 0.0)
	_area.add_child(acol)
	add_child(_area)

	_sfx = SpatialSoundEmitter3D.new()
	_sfx.name = "GeyserSound"
	_sfx.preset_id = &"steam_release"
	_sfx.base_volume_db = -2.0
	_sfx.max_distance = 34.0
	add_child(_sfx)
