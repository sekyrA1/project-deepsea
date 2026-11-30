class_name ReactiveFishSchool3D
extends Node3D
## Cardume Boids Reativo Low-Poly:
## Renderizado via MultiMeshInstance3D para zero peso de CPU/draw calls.
## Nada em formacao coesa e se dispersa rapidamente quando predadores, submarino ou jogadores se aproximam.

@export var fish_count: int = 22
@export var school_radius: float = 9.0
@export var fish_color: Color = Color(0.35, 0.85, 0.92, 1.0)

var is_scattering: bool = false
var _multimesh_inst: MultiMeshInstance3D = null
var _phases: PackedFloat32Array = PackedFloat32Array()
var _radii: PackedFloat32Array = PackedFloat32Array()
var _heights: PackedFloat32Array = PackedFloat32Array()
var _scatter_offsets: Array[Vector3] = []
var _scatter_dir: Vector3 = Vector3.ZERO
var _scatter_timer: float = 0.0
var _threat_check_accum: float = 0.0
var _time: float = 0.0
var _is_on_screen: bool = true

static var _shared_fish_mesh: ArrayMesh = null
static var _shared_fish_mats: Dictionary = {}


func _ready() -> void:
	add_to_group(&"reactive_fish_schools")
	_build_school()
	var vis := VisibleOnScreenNotifier3D.new()
	vis.name = "VisibilityNotifier"
	vis.aabb = AABB(Vector3(-school_radius - 3.0, -4.0, -school_radius - 3.0), Vector3((school_radius + 3.0) * 2.0, 8.0, (school_radius + 3.0) * 2.0))
	vis.screen_entered.connect(func() -> void: _is_on_screen = true)
	vis.screen_exited.connect(func() -> void: _is_on_screen = false)
	add_child(vis)


func _process(delta: float) -> void:
	_time += delta
	_threat_check_accum += delta
	if _threat_check_accum >= 0.25:
		_threat_check_accum = 0.0
		_scan_threats()

	if _scatter_timer > 0.0:
		_scatter_timer = maxf(0.0, _scatter_timer - delta)
		if _scatter_timer <= 0.0:
			is_scattering = false

	if _is_on_screen:
		_update_fish_transforms(delta)


func trigger_scatter(threat_world_pos: Vector3) -> void:
	var away: Vector3 = global_position - threat_world_pos
	away.y *= 0.35
	if away.length_squared() < 0.01:
		away = Vector3(1.0, 0.0, 0.5)
	_scatter_dir = away.normalized()
	_scatter_timer = 3.2
	is_scattering = true


func _scan_threats() -> void:
	if not is_inside_tree():
		return
	for grp: StringName in [&"sea_creatures", &"craft_bodies", &"players"]:
		var nodes: Array[Node] = get_tree().get_nodes_in_group(grp)
		for n in nodes:
			if n is Node3D and is_instance_valid(n):
				var n3 := n as Node3D
				if n3.global_position.distance_to(global_position) <= 16.0:
					trigger_scatter(n3.global_position)
					return


func _update_fish_transforms(delta: float) -> void:
	if _multimesh_inst == null or _multimesh_inst.multimesh == null:
		return
	var mm: MultiMesh = _multimesh_inst.multimesh
	var count: int = mm.instance_count
	var scatter_blend: float = clampf(_scatter_timer / 3.2, 0.0, 1.0)
	var orbit_speed: float = 1.6 if is_scattering else 0.72

	for i: int in range(count):
		var ph: float = _phases[i] + _time * orbit_speed
		var r: float = _radii[i] * (1.0 + scatter_blend * 1.45)
		var base_pos := Vector3(
			cos(ph) * r,
			_heights[i] + sin(ph * 2.1 + float(i)) * 0.65,
			sin(ph) * r * 0.78
		)
		var target_off: Vector3 = (_scatter_dir * (10.0 * scatter_blend) + _scatter_offsets[i] * scatter_blend) if is_scattering else Vector3.ZERO
		var pos: Vector3 = base_pos + target_off
		var next_ph: float = ph + 0.08 + delta * 0.5
		var tangent := Vector3(
			cos(next_ph) * r - base_pos.x,
			0.0,
			sin(next_ph) * r * 0.78 - base_pos.z
		)
		if is_scattering and _scatter_dir.length_squared() > 0.01:
			tangent = tangent.lerp(_scatter_dir, 0.65)
		var yaw: float = atan2(tangent.x, tangent.z)
		var roll: float = sin(_time * 9.0 + float(i)) * 0.14
		var b := Basis.from_euler(Vector3(0.0, yaw, roll))
		mm.set_instance_transform(i, Transform3D(b, pos))


func _build_school() -> void:
	var count: int = clampi(fish_count, 6, 40)
	_phases.resize(count)
	_radii.resize(count)
	_heights.resize(count)
	_scatter_offsets.clear()

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name) ^ 0x51A7
	for i: int in range(count):
		_phases[i] = rng.randf_range(0.0, TAU)
		_radii[i] = rng.randf_range(school_radius * 0.28, school_radius)
		_heights[i] = rng.randf_range(-2.2, 2.2)
		_scatter_offsets.append(Vector3(
			rng.randf_range(-4.5, 4.5),
			rng.randf_range(-2.0, 2.5),
			rng.randf_range(-4.5, 4.5)
		))

	if _shared_fish_mesh == null:
		_shared_fish_mesh = _create_lowpoly_fish_mesh()

	var ckey: String = "%d_%d_%d" % [int(roundf(fish_color.r * 30.0)), int(roundf(fish_color.g * 30.0)), int(roundf(fish_color.b * 30.0))]
	var mat: StandardMaterial3D = _shared_fish_mats.get(ckey, null) as StandardMaterial3D
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.albedo_color = fish_color
		mat.roughness = 0.35
		mat.metallic = 0.25
		mat.emission_enabled = true
		mat.emission = fish_color
		mat.emission_energy_multiplier = 0.55
		_shared_fish_mats[ckey] = mat

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = count
	mm.mesh = _shared_fish_mesh

	_multimesh_inst = MultiMeshInstance3D.new()
	_multimesh_inst.name = "FishMultiMesh"
	_multimesh_inst.multimesh = mm
	_multimesh_inst.material_override = mat
	add_child(_multimesh_inst)
	_update_fish_transforms(0.0)


static func _create_lowpoly_fish_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nose := Vector3(0.0, 0.0, 0.32)
	var mid_top := Vector3(0.0, 0.12, 0.02)
	var mid_bot := Vector3(0.0, -0.11, 0.02)
	var mid_left := Vector3(-0.08, 0.0, 0.02)
	var mid_right := Vector3(0.08, 0.0, 0.02)
	var tail_root := Vector3(0.0, 0.0, -0.24)
	var tail_top := Vector3(0.0, 0.14, -0.40)
	var tail_bot := Vector3(0.0, -0.14, -0.40)

	var tris: Array[Vector3] = [
		nose, mid_top, mid_right,
		nose, mid_right, mid_bot,
		nose, mid_bot, mid_left,
		nose, mid_left, mid_top,
		mid_top, tail_root, mid_right,
		mid_right, tail_root, mid_bot,
		mid_bot, tail_root, mid_left,
		mid_left, tail_root, mid_top,
		tail_root, tail_top, tail_bot,
		tail_root, tail_bot, tail_top,
	]
	for v: Vector3 in tris:
		st.add_vertex(v)
	st.generate_normals()
	return st.commit()
