@tool
class_name VolumetricLightBeam3D
extends MeshInstance3D
## Cone de Luz Volumetrica de Baixissimo Custo (1 draw call unshaded, blend_add, zero shadowmap):
## - Pode ser adicionado como filho de qualquer SpotLight3D (sincroniza cor, alcance, angulo e visibilidade).
## - Tambem pode ser usado isoladamente (ex: feixe sagrado em santuarios, holofotes ou frestas de luz).

const BEAM_SHADER: Shader = preload("res://assets/shaders/low_cost_volumetric_light.gdshader")

@export var sync_with_parent_spotlight: bool = true
@export var beam_color: Color = Color(0.65, 0.90, 1.0, 1.0):
	set(v):
		beam_color = v
		_apply_shader_params()

@export_range(0.0, 3.0, 0.01) var beam_intensity: float = 0.34:
	set(v):
		beam_intensity = v
		_apply_shader_params()

@export_range(1.0, 160.0, 0.5) var beam_length: float = 34.0:
	set(v):
		beam_length = v
		_apply_beam_geometry()

@export_range(0.02, 12.0, 0.02) var beam_start_radius: float = 0.14:
	set(v):
		beam_start_radius = v
		_apply_beam_geometry()

@export_range(0.1, 45.0, 0.1) var beam_end_radius: float = 9.5:
	set(v):
		beam_end_radius = v
		_apply_beam_geometry()

@export_range(0.5, 6.0, 0.1) var edge_softness: float = 2.4:
	set(v):
		edge_softness = v
		_apply_shader_params()

@export_range(0.5, 4.0, 0.05) var length_falloff: float = 1.65:
	set(v):
		length_falloff = v
		_apply_shader_params()

@export_range(0.1, 10.0, 0.1) var camera_fade_distance: float = 1.8:
	set(v):
		camera_fade_distance = v
		_apply_shader_params()

@export_range(0.0, 1.0, 0.02) var dust_strength: float = 0.24:
	set(v):
		dust_strength = v
		_apply_shader_params()

@export var length_ratio_of_spotlight: float = 0.72
@export var angle_radius_multiplier: float = 0.92
@export var max_visible_distance: float = 135.0

var _mat: ShaderMaterial = null
var _parent_spot: SpotLight3D = null
var _sync_accum: float = 0.0

static var _shared_unit_cone_mesh: ArrayMesh = null


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	visibility_range_end = max_visible_distance
	visibility_range_end_margin = 18.0
	visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

	_ensure_unit_mesh()
	mesh = _shared_unit_cone_mesh
	_ensure_material()
	_resolve_parent_spotlight()
	_sync_from_spotlight(true)
	_apply_beam_geometry()
	_apply_shader_params()


func _process(delta: float) -> void:
	if not sync_with_parent_spotlight:
		return
	if _parent_spot == null or not is_instance_valid(_parent_spot):
		_resolve_parent_spotlight()
		if _parent_spot == null:
			return
	_sync_accum += delta
	if _sync_accum >= 0.12:
		_sync_accum = 0.0
		_sync_from_spotlight(false)


func _resolve_parent_spotlight() -> void:
	var p: Node = get_parent()
	_parent_spot = p as SpotLight3D if p is SpotLight3D else null


func _sync_from_spotlight(force_geom: bool) -> void:
	if _parent_spot == null or not is_instance_valid(_parent_spot):
		return
	var is_on: bool = _parent_spot.visible and _parent_spot.light_energy > 0.05
	visible = is_on
	if not is_on:
		return

	var target_len: float = maxf(2.0, _parent_spot.spot_range * length_ratio_of_spotlight)
	var half_angle_rad: float = deg_to_rad(clampf(_parent_spot.spot_angle, 4.0, 75.0))
	var target_end_r: float = maxf(beam_start_radius + 0.1, tan(half_angle_rad) * target_len * angle_radius_multiplier)
	if force_geom or not is_equal_approx(beam_length, target_len) or not is_equal_approx(beam_end_radius, target_end_r):
		beam_length = target_len
		beam_end_radius = target_end_r
	if beam_color != _parent_spot.light_color:
		beam_color = _parent_spot.light_color


func _ensure_material() -> void:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = BEAM_SHADER
	material_override = _mat


func _apply_shader_params() -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter(&"beam_color", beam_color)
	_mat.set_shader_parameter(&"intensity", beam_intensity)
	_mat.set_shader_parameter(&"edge_softness", edge_softness)
	_mat.set_shader_parameter(&"length_falloff", length_falloff)
	_mat.set_shader_parameter(&"camera_fade_distance", camera_fade_distance)
	_mat.set_shader_parameter(&"dust_strength", dust_strength)


func _apply_beam_geometry() -> void:
	# Malha unitaria vai de z = 0 (raio = start_ratio) ate z = -1 (raio = 1.0)
	# Para suportar raios iniciais diferentes mantendo 1 mesh compartilhada, escala X/Y usa beam_end_radius e Z usa beam_length
	scale = Vector3(maxf(0.05, beam_end_radius), maxf(0.05, beam_end_radius), maxf(0.5, beam_length))


static func _ensure_unit_mesh() -> void:
	if _shared_unit_cone_mesh != null:
		return
	# Cone aberto truncado ao longo de -Z (direcao nativa do SpotLight3D no Godot!):
	# z = 0 -> raio = 0.045, UV.y = 0.0 | z = -1.0 -> raio = 1.0, UV.y = 1.0
	var segs: int = 16
	var r0: float = 0.045
	var r1: float = 1.0
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()

	for i: int in range(segs):
		var a0: float = float(i) * TAU / float(segs)
		var a1: float = float(i + 1) * TAU / float(segs)
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)

		var c0: float = cos(a0)
		var s0: float = sin(a0)
		var c1: float = cos(a1)
		var s1: float = sin(a1)

		var p00 := Vector3(c0 * r0, s0 * r0, 0.0)
		var p10 := Vector3(c1 * r0, s1 * r0, 0.0)
		var p01 := Vector3(c0 * r1, s0 * r1, -1.0)
		var p11 := Vector3(c1 * r1, s1 * r1, -1.0)

		var n0 := Vector3(c0, s0, 0.25).normalized()
		var n1 := Vector3(c1, s1, 0.25).normalized()

		# Triangulo 1 (winding externo)
		verts.append(p00); norms.append(n0); uvs.append(Vector2(u0, 0.0)); cols.append(Color.WHITE)
		verts.append(p01); norms.append(n0); uvs.append(Vector2(u0, 1.0)); cols.append(Color.WHITE)
		verts.append(p11); norms.append(n1); uvs.append(Vector2(u1, 1.0)); cols.append(Color.WHITE)
		# Triangulo 2
		verts.append(p00); norms.append(n0); uvs.append(Vector2(u0, 0.0)); cols.append(Color.WHITE)
		verts.append(p11); norms.append(n1); uvs.append(Vector2(u1, 1.0)); cols.append(Color.WHITE)
		verts.append(p10); norms.append(n1); uvs.append(Vector2(u1, 0.0)); cols.append(Color.WHITE)

	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_shared_unit_cone_mesh = m
