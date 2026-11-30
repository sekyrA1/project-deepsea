@tool
class_name BiomeVolumetricRays3D
extends MultiMeshInstance3D
## Raios Volumetricos Subaquaticos de Baixo Custo (God-Rays em 1 unico draw call MultiMeshInstance3D):
## Segue suavemente a posicao da camera/submarino e adapta cor, intensidade e quantidade conforme o bioma atual.

const BEAM_SHADER: Shader = preload("res://assets/shaders/low_cost_volumetric_light.gdshader")
const MAX_RAYS: int = 16

@export var spread_radius: float = 52.0
@export var ray_length: float = 56.0
@export var ray_tilt_degrees: Vector2 = Vector2(18.0, 10.0)

var _mat: ShaderMaterial = null
var _current_color: Color = Color(0.45, 0.85, 0.92, 1.0)
var _current_intensity: float = 0.0
var _offsets: Array[Vector3] = []
var _scales: Array[Vector2] = []
var _phases: PackedFloat32Array = PackedFloat32Array()
var _time: float = 0.0
var _active_count: int = 8


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_build_multimesh()


func _process(delta: float) -> void:
	if not visible or multimesh == null:
		return
	_time += delta
	# Oscilacao suave dos feixes sem alocar memoria
	var mm: MultiMesh = multimesh
	var count: int = mini(_active_count, mm.instance_count)
	var base_tilt := Basis.from_euler(Vector3(
		deg_to_rad(-90.0 + ray_tilt_degrees.x),
		0.0,
		deg_to_rad(ray_tilt_degrees.y)
	))
	for i: int in range(count):
		var ph: float = _phases[i]
		var sway_x: float = sin(_time * 0.35 + ph) * 2.4
		var sway_z: float = cos(_time * 0.28 + ph * 1.3) * 2.4
		var pos: Vector3 = _offsets[i] + Vector3(sway_x, 0.0, sway_z)
		var rad: float = _scales[i].x
		var len_r: float = _scales[i].y
		var b: Basis = base_tilt.scaled(Vector3(rad, rad, len_r))
		mm.set_instance_transform(i, Transform3D(b, pos))


func apply_biome_rays(
	anchor_pos: Vector3,
	enabled_now: bool,
	target_color: Color,
	target_intensity: float,
	ray_count: int,
	blend_t: float
) -> void:
	var snapped := Vector3(
		floorf(anchor_pos.x / 18.0) * 18.0,
		anchor_pos.y + 30.0,
		floorf(anchor_pos.z / 18.0) * 18.0
	)
	global_position = snapped

	var goal_int: float = clampf(target_intensity, 0.0, 1.5) if enabled_now else 0.0
	_current_intensity = lerpf(_current_intensity, goal_int, clampf(blend_t, 0.0, 1.0))
	_current_color = _current_color.lerp(target_color, clampf(blend_t, 0.0, 1.0))
	_active_count = clampi(ray_count, 0, MAX_RAYS)

	if multimesh != null:
		multimesh.visible_instance_count = _active_count if _current_intensity > 0.008 else 0
	visible = (_current_intensity > 0.008 and _active_count > 0)

	if _mat != null:
		_mat.set_shader_parameter(&"beam_color", _current_color)
		_mat.set_shader_parameter(&"intensity", _current_intensity)


func _build_multimesh() -> void:
	VolumetricLightBeam3D._ensure_unit_mesh()
	var rng := RandomNumberGenerator.new()
	rng.seed = 90913

	_offsets.clear()
	_scales.clear()
	_phases.resize(MAX_RAYS)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = VolumetricLightBeam3D._shared_unit_cone_mesh
	mm.instance_count = MAX_RAYS
	mm.visible_instance_count = _active_count

	for i: int in range(MAX_RAYS):
		var ang: float = (float(i) / float(MAX_RAYS)) * TAU + rng.randf_range(-0.25, 0.25)
		var dist: float = rng.randf_range(spread_radius * 0.22, spread_radius)
		_offsets.append(Vector3(cos(ang) * dist, rng.randf_range(-4.0, 8.0), sin(ang) * dist))
		_scales.append(Vector2(rng.randf_range(4.2, 8.8), ray_length * rng.randf_range(0.82, 1.18)))
		_phases[i] = rng.randf_range(0.0, TAU)
		var shade: float = rng.randf_range(0.75, 1.0)
		mm.set_instance_color(i, Color(shade, shade, shade, 1.0))
		mm.set_instance_transform(i, Transform3D.IDENTITY)

	multimesh = mm

	_mat = ShaderMaterial.new()
	_mat.shader = BEAM_SHADER
	_mat.set_shader_parameter(&"beam_color", _current_color)
	_mat.set_shader_parameter(&"intensity", 0.25)
	_mat.set_shader_parameter(&"edge_softness", 2.0)
	_mat.set_shader_parameter(&"length_falloff", 1.35)
	_mat.set_shader_parameter(&"camera_fade_distance", 5.5)
	_mat.set_shader_parameter(&"dust_strength", 0.30)
	_mat.set_shader_parameter(&"dust_speed", 0.35)
	_mat.set_shader_parameter(&"depth_softness", 3.5)
	material_override = _mat
