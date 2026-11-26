@tool
class_name HullCurvedTrim3D
extends Node3D
## Instancia os assets modulares de junção curva (côncava, convexa, cantos triplos e bordas externas)
## entre paredes, piso e teto para formar um casco homogêneo e contínuo sem cilindros nas divisas.

const DEFAULT_MAT_PATH := "res://assets/materials/mat_hull_metal.tres"
const SCENE_CONCAVE_EDGE := "res://game/submarine_coop/segments/hull_joints/hull_joint_concave_edge.tscn"
const SCENE_CONCAVE_CORNER := "res://game/submarine_coop/segments/hull_joints/hull_joint_concave_corner.tscn"
const SCENE_CONVEX_CORNER := "res://game/submarine_coop/segments/hull_joints/hull_joint_convex_corner.tscn"
const SCENE_CONVEX_ENDCAP := "res://game/submarine_coop/segments/hull_joints/hull_joint_convex_endcap.tscn"
const SCENE_ARCH_BRIDGE := "res://game/submarine_coop/segments/hull_joints/hull_joint_arch_bridge.tscn"
const SCENE_EXT_EDGE := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_edge.tscn"
const SCENE_EXT_CORNER := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_corner.tscn"
const SCENE_EXT_TROUGH := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_trough.tscn"
const SCENE_EXT_TROUGH_ENDCAP := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_trough_endcap.tscn"
const SCENE_EXT_TROUGH_TAPER := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_trough_taper.tscn"
const SCENE_EXT_TROUGH_TAPER_R := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_trough_taper_r.tscn"
const SCENE_EXT_TROUGH_TAPER_EDGE := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_trough_taper_edge.tscn"
const SCENE_EXT_TROUGH_TAPER_EDGE_R := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_trough_taper_edge_r.tscn"
const SCENE_EXT_TROUGH_CORNER := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_trough_corner.tscn"
const SCENE_EXT_TROUGH_STEP_CAP_XCONT := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_trough_step_cap_xcont.tscn"
const SCENE_EXT_TROUGH_STEP_CAP_ZCONT := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_trough_step_cap_zcont.tscn"
const SCENE_EXT_STEP_CORNER := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_step_corner.tscn"
const SCENE_EXT_STEP_CORNER_M := "res://game/submarine_coop/segments/hull_joints/hull_joint_ext_step_corner_m.tscn"

@export var joint_material: Material
## Mantidos por compatibilidade com cenas existentes; quando joint_material não está setado, usa cove_material.
@export var cove_material: Material
@export var rib_material: Material

@export_group("Métricas de Curvatura (casadas aos assets)")
@export_range(0.08, 0.35, 0.01) var concave_radius: float = 0.22
@export_range(0.06, 0.25, 0.01) var exterior_fillet_radius: float = 0.14

@export_group("Assets Modulares de Ligação (.tscn)")
@export var concave_edge_scene: PackedScene
@export var concave_corner_scene: PackedScene
@export var convex_corner_scene: PackedScene
@export var convex_endcap_scene: PackedScene
@export var arch_bridge_scene: PackedScene
@export var ext_edge_scene: PackedScene
@export var ext_corner_scene: PackedScene
@export var ext_trough_scene: PackedScene
@export var ext_trough_endcap_scene: PackedScene
@export var ext_trough_taper_scene: PackedScene
@export var ext_trough_taper_r_scene: PackedScene
@export var ext_trough_taper_edge_scene: PackedScene
@export var ext_trough_taper_edge_r_scene: PackedScene
@export var ext_trough_corner_scene: PackedScene
@export var ext_trough_step_cap_xcont_scene: PackedScene
@export var ext_trough_step_cap_zcont_scene: PackedScene
@export var ext_step_corner_scene: PackedScene
@export var ext_step_corner_m_scene: PackedScene

var _trim_container: Node3D
var _last_signature: String = ""
var _scene_cache: Dictionary = {}
var _default_mat_cache: Material


func _ready() -> void:
	_ensure_container()


func update_for_neighbors(
	local_mask: int,
	local_pos_z_mask: int,
	convex_corner_mask: int,
	cell_size: Vector3 = Vector3(2.0, 2.5, 2.0),
	wall_thickness: float = 0.14,
	hide_pos_x_panel: bool = false,
	exterior_trough_mask: int = 0,
	local_neighbors: Dictionary = {}
) -> void:
	_ensure_container()

	var nb: Dictionary = local_neighbors
	if nb.is_empty():
		nb = _build_fallback_neighbors(local_mask, convex_corner_mask, exterior_trough_mask)

	var nb_sig := _neighbors_signature(nb)
	var sig := "%d|%d|%d|%d|%s|%.3f|%s|%s" % [
		local_mask,
		local_pos_z_mask,
		convex_corner_mask,
		exterior_trough_mask,
		str(cell_size),
		wall_thickness,
		str(hide_pos_x_panel),
		nb_sig,
	]
	if sig == _last_signature and _trim_container.get_child_count() > 0:
		return
	_last_signature = sig

	for child in _trim_container.get_children():
		_trim_container.remove_child(child)
		child.queue_free()

	var has_px: bool = (local_mask & CraftGridRules.NeighborBit.POS_X) == 0
	var has_nx: bool = (local_mask & CraftGridRules.NeighborBit.NEG_X) == 0
	var has_py: bool = (local_mask & CraftGridRules.NeighborBit.POS_Y) == 0
	var has_ny: bool = (local_mask & CraftGridRules.NeighborBit.NEG_Y) == 0
	var has_pz: bool = (local_mask & CraftGridRules.NeighborBit.POS_Z) == 0
	var has_nz: bool = (local_mask & CraftGridRules.NeighborBit.NEG_Z) == 0

	var half_x := cell_size.x * 0.5
	var half_z := cell_size.z * 0.5
	var inner_x := half_x - wall_thickness
	var inner_z := half_z - wall_thickness
	var floor_y := wall_thickness
	var ceil_y := cell_size.y - wall_thickness
	var r_in := concave_radius
	var r_ext := wall_thickness
	var mat := _resolve_homogeneous_material()

	# Intervalos exatos sem sobreposição nos cantos onde já há peça tripla
	var z_start := -inner_z + r_in if has_nz else -half_z
	var z_end := inner_z - r_in if has_pz else half_z
	var z_span := maxf(0.05, z_end - z_start)
	var z_mid := (z_start + z_end) * 0.5

	var x_start := -inner_x + r_in if has_nx else -half_x
	var x_end := inner_x - r_in if has_px else half_x
	var x_span := maxf(0.05, x_end - x_start)
	var x_mid := (x_start + x_end) * 0.5

	var x_start_nx := -inner_x + r_in if has_nx else -half_x
	var x_end_px := inner_x - r_in if has_px else half_x

	# 1) PISO <-> PAREDE (juntas côncavas homogêneas casando com os cantos)
	if has_ny:
		if has_nx:
			_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(-inner_x, floor_y, z_mid), Basis.IDENTITY, Vector3(1.0, 1.0, z_span), mat)
		if has_px:
			if hide_pos_x_panel:
				var door_half_w := 0.64
				if z_start < -door_half_w - 0.02:
					var za := (-door_half_w - z_start)
					_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(inner_x, floor_y, (z_start - door_half_w) * 0.5), Basis(Vector3.UP, PI), Vector3(1.0, 1.0, za), mat)
				if z_end > door_half_w + 0.02:
					var zb := (z_end - door_half_w)
					_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(inner_x, floor_y, (door_half_w + z_end) * 0.5), Basis(Vector3.UP, PI), Vector3(1.0, 1.0, zb), mat)
			else:
				_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(inner_x, floor_y, z_mid), Basis(Vector3.UP, PI), Vector3(1.0, 1.0, z_span), mat)
		if has_nz:
			_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(x_mid, floor_y, -inner_z), Basis(Vector3.UP, -PI * 0.5), Vector3(1.0, 1.0, x_span), mat)
		if has_pz:
			_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(x_mid, floor_y, inner_z), Basis(Vector3.UP, PI * 0.5), Vector3(1.0, 1.0, x_span), mat)
	elif has_px and not hide_pos_x_panel:
		# Passarela superior encosta na parede +X sem degrau
		_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(inner_x, 0.07, 0.0), Basis(Vector3.UP, PI), Vector3(0.75, 0.75, cell_size.z), mat)

	# 2) TETO <-> PAREDE (mesmo raio e mesmo material do casco para fusão contínua)
	if has_py:
		var b_ceil := Basis(Vector3.BACK, -PI * 0.5)
		if has_nx:
			_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(-inner_x, ceil_y, z_mid), b_ceil, Vector3(1.0, 1.0, z_span), mat)
		if has_px:
			_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(inner_x, ceil_y, z_mid), Basis(Vector3.UP, PI) * b_ceil, Vector3(1.0, 1.0, z_span), mat)
		if has_nz:
			_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(x_mid, ceil_y, -inner_z), Basis(Vector3.UP, -PI * 0.5) * b_ceil, Vector3(1.0, 1.0, x_span), mat)
		if has_pz:
			_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(x_mid, ceil_y, inner_z), Basis(Vector3.UP, PI * 0.5) * b_ceil, Vector3(1.0, 1.0, x_span), mat)

	# 3) PAREDE <-> PAREDE verticais + 8 cantos triplos (piso e teto)
	var y_start := floor_y + r_in if has_ny else 0.0
	var y_end := ceil_y - r_in if has_py else cell_size.y
	var y_span := maxf(0.05, y_end - y_start)
	var y_mid := (y_start + y_end) * 0.5
	var b_vert := Basis(Vector3.RIGHT, PI * 0.5)
	var b_ceil_corner := Basis(Vector3.RIGHT, PI)

	if has_nx and has_nz:
		_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(-inner_x, y_mid, -inner_z), b_vert, Vector3(1.0, 1.0, y_span), mat)
		if has_ny:
			_spawn_joint(concave_corner_scene, SCENE_CONCAVE_CORNER, Vector3(-inner_x, floor_y, -inner_z), Basis.IDENTITY, Vector3.ONE, mat)
		if has_py:
			_spawn_joint(concave_corner_scene, SCENE_CONCAVE_CORNER, Vector3(-inner_x, ceil_y, -inner_z), Basis(Vector3.UP, -PI * 0.5) * b_ceil_corner, Vector3.ONE, mat)

	if has_px and has_nz:
		_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(inner_x, y_mid, -inner_z), Basis(Vector3.UP, -PI * 0.5) * b_vert, Vector3(1.0, 1.0, y_span), mat)
		if has_ny:
			_spawn_joint(concave_corner_scene, SCENE_CONCAVE_CORNER, Vector3(inner_x, floor_y, -inner_z), Basis(Vector3.UP, -PI * 0.5), Vector3.ONE, mat)
		if has_py:
			_spawn_joint(concave_corner_scene, SCENE_CONCAVE_CORNER, Vector3(inner_x, ceil_y, -inner_z), Basis(Vector3.UP, PI) * b_ceil_corner, Vector3.ONE, mat)

	if has_px and has_pz:
		_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(inner_x, y_mid, inner_z), Basis(Vector3.UP, PI) * b_vert, Vector3(1.0, 1.0, y_span), mat)
		if has_ny:
			_spawn_joint(concave_corner_scene, SCENE_CONCAVE_CORNER, Vector3(inner_x, floor_y, inner_z), Basis(Vector3.UP, PI), Vector3.ONE, mat)
		if has_py:
			_spawn_joint(concave_corner_scene, SCENE_CONCAVE_CORNER, Vector3(inner_x, ceil_y, inner_z), Basis(Vector3.UP, PI * 0.5) * b_ceil_corner, Vector3.ONE, mat)

	if has_nx and has_pz:
		_spawn_joint(concave_edge_scene, SCENE_CONCAVE_EDGE, Vector3(-inner_x, y_mid, inner_z), Basis(Vector3.UP, PI * 0.5) * b_vert, Vector3(1.0, 1.0, y_span), mat)
		if has_ny:
			_spawn_joint(concave_corner_scene, SCENE_CONCAVE_CORNER, Vector3(-inner_x, floor_y, inner_z), Basis(Vector3.UP, PI * 0.5), Vector3.ONE, mat)
		if has_py:
			_spawn_joint(concave_corner_scene, SCENE_CONCAVE_CORNER, Vector3(-inner_x, ceil_y, inner_z), b_ceil_corner, Vector3.ONE, mat)

	# 4) QUINAS CONVEXAS EM L (curvatura tangente contínua sem coluna cilíndrica)
	var convex_defs := [
		[1, Vector3(half_x, 0.0, half_z), 0.0, -PI * 0.5, Vector3i(1, 0, 0), Vector3i(0, 0, 1)],
		[2, Vector3(half_x, 0.0, -half_z), PI * 0.5, 0.0, Vector3i(1, 0, 0), Vector3i(0, 0, -1)],
		[4, Vector3(-half_x, 0.0, half_z), -PI * 0.5, PI, Vector3i(-1, 0, 0), Vector3i(0, 0, 1)],
		[8, Vector3(-half_x, 0.0, -half_z), PI, PI * 0.5, Vector3i(-1, 0, 0), Vector3i(0, 0, -1)],
	]
	for cdef in convex_defs:
		var bit: int = cdef[0]
		if (convex_corner_mask & bit) != 0:
			var base_pos: Vector3 = cdef[1]
			var yaw_floor: float = cdef[2]
			var yaw_ceil: float = cdef[3]
			var da: Vector3i = cdef[4]
			var db: Vector3i = cdef[5]
			var dn_c := _occ(nb, 0, -1, 0)
			var up_c := _occ(nb, 0, 1, 0)
			var cy_start := floor_y + r_in if not dn_c else 0.0
			var cy_end := ceil_y - r_in if not up_c else cell_size.y
			var cy_span := maxf(0.05, cy_end - cy_start)
			var cy_mid := (cy_start + cy_end) * 0.5
			_spawn_joint(
				convex_corner_scene,
				SCENE_CONVEX_CORNER,
				Vector3(base_pos.x, cy_mid, base_pos.z),
				Basis(Vector3.UP, yaw_floor),
				Vector3(1.0, cy_span, 1.0),
				mat
			)
			if not dn_c:
				_spawn_joint(
					convex_endcap_scene,
					SCENE_CONVEX_ENDCAP,
					Vector3(base_pos.x, floor_y, base_pos.z),
					Basis(Vector3.UP, yaw_floor),
					Vector3.ONE,
					mat
				)
			if not up_c:
				_spawn_joint(
					convex_endcap_scene,
					SCENE_CONVEX_ENDCAP,
					Vector3(base_pos.x, ceil_y, base_pos.z),
					Basis(Vector3.UP, yaw_ceil) * Basis(Vector3.RIGHT, PI),
					Vector3.ONE,
					mat
				)
			# Mantém variáveis para silenciar avisos caso da/db sejam usados no futuro
			var _ignore_d := da.x + db.z

	# 4b) FILETES HORIZONTAIS DE DEGRAU INTERNO (teto/piso baixo -> parede do andar superior/inferior)
	_spawn_step_fillets(nb, cell_size, r_in, r_ext, hide_pos_x_panel, mat)

	# 5) BORDAS EXTERNAS BOLEADAS (sem cilindros/esferas protuberantes)
	var ex := half_x - r_ext
	var ez := half_z - r_ext
	var ey_bot := r_ext
	var ey_top := cell_size.y - r_ext

	var ey_start := wall_thickness if has_ny else 0.0
	var ey_end := cell_size.y - wall_thickness if has_py else cell_size.y
	var ey_span := maxf(0.05, ey_end - ey_start)
	var ey_mid := (ey_start + ey_end) * 0.5

	var b_ext_bot := Basis(Vector3.BACK, -PI * 0.5)
	var b_ext_vert := Basis(Vector3.RIGHT, PI * 0.5)

	if has_py:
		if has_px:
			var s_px_t := _horz_ext_edge_span(nb, Vector3i(1, 0, 0), Vector3i(0, 0, 1), 1, has_nz, has_pz, half_z, inner_z, r_in)
			if s_px_t.y > 0.02:
				_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(ex, ey_top, s_px_t.x), Basis.IDENTITY, Vector3(1.0, 1.0, s_px_t.y), mat)
		if has_nx:
			var s_nx_t := _horz_ext_edge_span(nb, Vector3i(-1, 0, 0), Vector3i(0, 0, 1), 1, has_nz, has_pz, half_z, inner_z, r_in)
			if s_nx_t.y > 0.02:
				_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(-ex, ey_top, s_nx_t.x), Basis(Vector3.UP, PI), Vector3(1.0, 1.0, s_nx_t.y), mat)
		if has_pz:
			var s_pz_t := _horz_ext_edge_span(nb, Vector3i(0, 0, 1), Vector3i(1, 0, 0), 1, has_nx, has_px, half_x, inner_x, r_in)
			if s_pz_t.y > 0.02:
				_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(s_pz_t.x, ey_top, ez), Basis(Vector3.UP, -PI * 0.5), Vector3(1.0, 1.0, s_pz_t.y), mat)
		if has_nz:
			var s_nz_t := _horz_ext_edge_span(nb, Vector3i(0, 0, -1), Vector3i(1, 0, 0), 1, has_nx, has_px, half_x, inner_x, r_in)
			if s_nz_t.y > 0.02:
				_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(s_nz_t.x, ey_top, -ez), Basis(Vector3.UP, PI * 0.5), Vector3(1.0, 1.0, s_nz_t.y), mat)

	if has_ny:
		if has_px:
			var s_px_b := _horz_ext_edge_span(nb, Vector3i(1, 0, 0), Vector3i(0, 0, 1), -1, has_nz, has_pz, half_z, inner_z, r_in)
			if s_px_b.y > 0.02:
				_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(ex, ey_bot, s_px_b.x), b_ext_bot, Vector3(1.0, 1.0, s_px_b.y), mat)
		if has_nx:
			var s_nx_b := _horz_ext_edge_span(nb, Vector3i(-1, 0, 0), Vector3i(0, 0, 1), -1, has_nz, has_pz, half_z, inner_z, r_in)
			if s_nx_b.y > 0.02:
				_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(-ex, ey_bot, s_nx_b.x), Basis(Vector3.UP, PI) * b_ext_bot, Vector3(1.0, 1.0, s_nx_b.y), mat)
		if has_pz:
			var s_pz_b := _horz_ext_edge_span(nb, Vector3i(0, 0, 1), Vector3i(1, 0, 0), -1, has_nx, has_px, half_x, inner_x, r_in)
			if s_pz_b.y > 0.02:
				_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(s_pz_b.x, ey_bot, ez), Basis(Vector3.UP, -PI * 0.5) * b_ext_bot, Vector3(1.0, 1.0, s_pz_b.y), mat)
		if has_nz:
			var s_nz_b := _horz_ext_edge_span(nb, Vector3i(0, 0, -1), Vector3i(1, 0, 0), -1, has_nx, has_px, half_x, inner_x, r_in)
			if s_nz_b.y > 0.02:
				_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(s_nz_b.x, ey_bot, -ez), Basis(Vector3.UP, PI * 0.5) * b_ext_bot, Vector3(1.0, 1.0, s_nz_b.y), mat)

	if has_px and has_pz:
		_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(ex, ey_mid, ez), b_ext_vert, Vector3(1.0, 1.0, ey_span), mat)
	if has_px and has_nz:
		_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(ex, ey_mid, -ez), Basis(Vector3.UP, PI * 0.5) * b_ext_vert, Vector3(1.0, 1.0, ey_span), mat)
	if has_nx and has_nz:
		_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(-ex, ey_mid, -ez), Basis(Vector3.UP, PI) * b_ext_vert, Vector3(1.0, 1.0, ey_span), mat)
	if has_nx and has_pz:
		_spawn_joint(ext_edge_scene, SCENE_EXT_EDGE, Vector3(-ex, ey_mid, ez), Basis(Vector3.UP, -PI * 0.5) * b_ext_vert, Vector3(1.0, 1.0, ey_span), mat)

	# 6) VÉRTICES EXTERNOS ESFÉRICOS TANGENTES (8 quinas externas onde 3 faces se encontram)
	var b_ext_bot_corner := Basis(Vector3.RIGHT, PI)
	if has_px and has_py and has_pz:
		_spawn_joint(ext_corner_scene, SCENE_EXT_CORNER, Vector3(ex, ey_top, ez), Basis.IDENTITY, Vector3.ONE, mat)
	if has_px and has_py and has_nz:
		_spawn_joint(ext_corner_scene, SCENE_EXT_CORNER, Vector3(ex, ey_top, -ez), Basis(Vector3.UP, PI * 0.5), Vector3.ONE, mat)
	if has_nx and has_py and has_nz:
		_spawn_joint(ext_corner_scene, SCENE_EXT_CORNER, Vector3(-ex, ey_top, -ez), Basis(Vector3.UP, PI), Vector3.ONE, mat)
	if has_nx and has_py and has_pz:
		_spawn_joint(ext_corner_scene, SCENE_EXT_CORNER, Vector3(-ex, ey_top, ez), Basis(Vector3.UP, -PI * 0.5), Vector3.ONE, mat)

	if has_px and has_ny and has_nz:
		_spawn_joint(ext_corner_scene, SCENE_EXT_CORNER, Vector3(ex, ey_bot, -ez), b_ext_bot_corner, Vector3.ONE, mat)
	if has_px and has_ny and has_pz:
		_spawn_joint(ext_corner_scene, SCENE_EXT_CORNER, Vector3(ex, ey_bot, ez), Basis(Vector3.UP, -PI * 0.5) * b_ext_bot_corner, Vector3.ONE, mat)
	if has_nx and has_ny and has_pz:
		_spawn_joint(ext_corner_scene, SCENE_EXT_CORNER, Vector3(-ex, ey_bot, ez), Basis(Vector3.UP, PI) * b_ext_bot_corner, Vector3.ONE, mat)
	if has_nx and has_ny and has_nz:
		_spawn_joint(ext_corner_scene, SCENE_EXT_CORNER, Vector3(-ex, ey_bot, -ez), Basis(Vector3.UP, PI * 0.5) * b_ext_bot_corner, Vector3.ONE, mat)

	# 7) CONCORDÂNCIAS CÔNCAVAS EXTERNAS (encontro da torre/ala no convés ou quinas externas em L + terminais)
	_spawn_horizontal_ext_troughs(exterior_trough_mask, nb, half_x, half_z, inner_x, inner_z, r_in, r_ext, hide_pos_x_panel, mat)
	_spawn_vertical_ext_troughs(exterior_trough_mask, nb, cell_size, half_x, half_z, r_in, r_ext, hide_pos_x_panel, mat)
	_spawn_step_corners(nb, cell_size, r_ext, mat)


func _occ(nb: Dictionary, ox: int, oy: int, oz: int) -> bool:
	return nb.has(Vector3i(ox, oy, oz))


func _horz_ext_edge_span(
	nb: Dictionary,
	d: Vector3i,
	p: Vector3i,
	ydir: int,
	has_neg_p: bool,
	has_pos_p: bool,
	half_p: float,
	inner_p: float,
	r_in: float
) -> Vector2:
	var s_start := -inner_p if has_neg_p else -half_p
	if not has_neg_p and _occ(nb, -p.x + d.x, 0, -p.z + d.z) and not _occ(nb, -p.x, ydir, -p.z):
		s_start = -half_p + r_in
	var s_end := inner_p if has_pos_p else half_p
	if not has_pos_p and _occ(nb, p.x + d.x, 0, p.z + d.z) and not _occ(nb, p.x, ydir, p.z):
		s_end = half_p - r_in
	var span := s_end - s_start
	return Vector2((s_start + s_end) * 0.5, span)


func _build_fallback_neighbors(local_mask: int, convex_mask: int, ext_trough_mask: int) -> Dictionary:
	var nb := {Vector3i.ZERO: true}
	if (local_mask & CraftGridRules.NeighborBit.POS_X) != 0: nb[Vector3i(1, 0, 0)] = true
	if (local_mask & CraftGridRules.NeighborBit.NEG_X) != 0: nb[Vector3i(-1, 0, 0)] = true
	if (local_mask & CraftGridRules.NeighborBit.POS_Y) != 0: nb[Vector3i(0, 1, 0)] = true
	if (local_mask & CraftGridRules.NeighborBit.NEG_Y) != 0: nb[Vector3i(0, -1, 0)] = true
	if (local_mask & CraftGridRules.NeighborBit.POS_Z) != 0: nb[Vector3i(0, 0, 1)] = true
	if (local_mask & CraftGridRules.NeighborBit.NEG_Z) != 0: nb[Vector3i(0, 0, -1)] = true
	if (ext_trough_mask & 1) != 0: nb[Vector3i(1, -1, 0)] = true
	if (ext_trough_mask & 2) != 0: nb[Vector3i(-1, -1, 0)] = true
	if (ext_trough_mask & 4) != 0: nb[Vector3i(0, -1, 1)] = true
	if (ext_trough_mask & 8) != 0: nb[Vector3i(0, -1, -1)] = true
	if (ext_trough_mask & 16) != 0: nb[Vector3i(1, 0, 1)] = true
	if (ext_trough_mask & 32) != 0: nb[Vector3i(1, 0, -1)] = true
	if (ext_trough_mask & 64) != 0: nb[Vector3i(-1, 0, 1)] = true
	if (ext_trough_mask & 128) != 0: nb[Vector3i(-1, 0, -1)] = true
	if (convex_mask & 1) != 0: nb.erase(Vector3i(1, 0, 1))
	return nb


func _neighbors_signature(nb: Dictionary) -> String:
	var bits := 0
	var idx := 0
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				if nb.has(Vector3i(dx, dy, dz)):
					bits |= (1 << idx)
				idx += 1
	return String.num_int64(bits)


func _step_endcap_basis(d: Vector3i, ydir: int, n_wall_in: Vector3) -> Basis:
	var u_d := Vector3(float(d.x), 0.0, float(d.z))
	var u_y := Vector3(0.0, float(ydir), 0.0)
	if u_d.cross(n_wall_in).dot(u_y) > 0.0:
		return Basis(u_d, n_wall_in, u_y)
	return Basis(u_y, n_wall_in, u_d)


func _spawn_step_fillets(
	nb: Dictionary,
	cell_size: Vector3,
	r_in: float,
	r_ext: float,
	hide_pos_x_panel: bool,
	mat: Material
) -> void:
	var half_x := cell_size.x * 0.5
	var half_z := cell_size.z * 0.5
	var b_ceil_step := Basis(Vector3.BACK, PI * 0.5)
	var b_floor_step := Basis(Vector3.BACK, -PI * 0.5)
	var dir_defs := [
		[Vector3i(0, 0, 1), Vector3i(1, 0, 0), half_z, half_x, 0.0, true],
		[Vector3i(0, 0, -1), Vector3i(1, 0, 0), -half_z, half_x, PI, true],
		[Vector3i(1, 0, 0), Vector3i(0, 0, 1), half_x, half_z, PI * 0.5, false],
		[Vector3i(-1, 0, 0), Vector3i(0, 0, 1), -half_x, half_z, -PI * 0.5, false],
	]
	for dd in dir_defs:
		var d: Vector3i = dd[0]
		var p: Vector3i = dd[1]
		var edge_coord: float = dd[2]
		var half_perp: float = dd[3]
		var inner_perp := half_perp - r_ext
		var yaw: float = dd[4]
		var span_along_x: bool = dd[5]
		if not _occ(nb, d.x, 0, d.z):
			continue
		for ydir in [1, -1]:
			if not _occ(nb, 0, ydir, 0) or _occ(nb, d.x, ydir, d.z):
				continue
			var y_pos := cell_size.y if ydir > 0 else 0.0
			var limits := [0.0, 0.0]
			for end_idx in range(2):
				var sign_p := -1 if end_idx == 0 else 1
				var px := p.x * sign_p
				var pz := p.z * sign_p
				if _occ(nb, px, 0, pz) and _occ(nb, px + d.x, 0, pz + d.z):
					limits[end_idx] = half_perp * float(sign_p)
				elif not _occ(nb, px, 0, pz) and not _occ(nb, px, ydir, pz):
					var wall_p := inner_perp * float(sign_p)
					limits[end_idx] = wall_p - float(sign_p) * r_in
					var cap_pos := Vector3(wall_p, y_pos, edge_coord) if span_along_x else Vector3(edge_coord, y_pos, wall_p)
					var n_wall_in := Vector3(float(-px), 0.0, float(-pz))
					_spawn_joint(
						convex_endcap_scene,
						SCENE_CONVEX_ENDCAP,
						cap_pos,
						_step_endcap_basis(d, ydir, n_wall_in),
						Vector3.ONE,
						mat
					)
				else:
					limits[end_idx] = (half_perp - r_ext) * float(sign_p)

			var s_start: float = limits[0]
			var s_end: float = limits[1]
			var s_span := s_end - s_start
			if s_span <= 0.02:
				continue
			var s_mid := (s_start + s_end) * 0.5
			var pos := Vector3(s_mid, y_pos, edge_coord) if span_along_x else Vector3(edge_coord, y_pos, s_mid)
			var step_b := b_ceil_step if ydir > 0 else b_floor_step
			_spawn_joint(convex_corner_scene, SCENE_CONVEX_CORNER, pos, Basis(Vector3.UP, yaw) * step_b, Vector3(1.0, s_span, 1.0), mat)


func _spawn_horizontal_ext_troughs(
	trough_mask: int,
	nb: Dictionary,
	half_x: float,
	half_z: float,
	inner_x: float,
	inner_z: float,
	r_in: float,
	r_ext: float,
	hide_pos_x_panel: bool,
	mat: Material
) -> void:
	# [mask_bit, wall_dir(d), perp_dir(+p), yaw_taper, yaw_trough, wall_pos_axis, half_perp, block_px]
	var hdefs := [
		[4, Vector3i(0, 0, 1), Vector3i(1, 0, 0), 0.0, -PI * 0.5, Vector3(0.0, 0.0, half_z), half_x, false],
		[1, Vector3i(1, 0, 0), Vector3i(0, 0, -1), PI * 0.5, 0.0, Vector3(half_x, 0.0, 0.0), half_z, true],
		[8, Vector3i(0, 0, -1), Vector3i(-1, 0, 0), PI, PI * 0.5, Vector3(0.0, 0.0, -half_z), half_x, false],
		[2, Vector3i(-1, 0, 0), Vector3i(0, 0, 1), -PI * 0.5, PI, Vector3(-half_x, 0.0, 0.0), half_z, false],
	]
	for hd in hdefs:
		var bit: int = hd[0]
		if (trough_mask & bit) == 0:
			continue
		var d: Vector3i = hd[1]
		var p: Vector3i = hd[2]
		var yaw_taper: float = hd[3]
		var yaw_trough: float = hd[4]
		var base_wall: Vector3 = hd[5]
		var half_perp: float = hd[6]
		var is_px_wall: bool = hd[7]
		var has_wall := not _occ(nb, d.x, 0, d.z)
		if not has_wall:
			continue
		var tan_vec := Vector3(float(p.x), 0.0, float(p.z))

		# Extremo negativo (-p em relação ao quadro local da parede)
		var s_start := -half_perp
		if _occ(nb, -p.x, 0, -p.z):
			if _occ(nb, -p.x + d.x, 0, -p.z + d.z):
				s_start = -half_perp + r_in
		else:
			var has_neg_perp_trough := (not _occ(nb, -p.x, 0, -p.z)) and _occ(nb, -p.x, -1, -p.z)
			if has_neg_perp_trough:
				s_start = -half_perp + r_ext
			elif _occ(nb, -p.x + d.x, 0, -p.z + d.z):
				s_start = -half_perp
			else:
				s_start = -half_perp + r_ext
				var neg_deck_continues := _occ(nb, -p.x + d.x, -1, -p.z + d.z)
				_spawn_joint(
					ext_trough_taper_scene if neg_deck_continues else ext_trough_taper_edge_scene,
					SCENE_EXT_TROUGH_TAPER if neg_deck_continues else SCENE_EXT_TROUGH_TAPER_EDGE,
					base_wall + tan_vec * s_start,
					Basis(Vector3.UP, yaw_taper),
					Vector3.ONE,
					mat
				)

		# Extremo positivo (+p em relação ao quadro local da parede)
		var s_end := half_perp
		if _occ(nb, p.x, 0, p.z):
			if _occ(nb, p.x + d.x, 0, p.z + d.z):
				s_end = half_perp - r_in
		else:
			var has_pos_perp_trough := (not _occ(nb, p.x, 0, p.z)) and _occ(nb, p.x, -1, p.z)
			if has_pos_perp_trough:
				s_end = half_perp - r_ext
			elif _occ(nb, p.x + d.x, 0, p.z + d.z):
				s_end = half_perp
			else:
				s_end = half_perp - r_ext
				var pos_deck_continues := _occ(nb, p.x + d.x, -1, p.z + d.z)
				_spawn_joint(
					ext_trough_taper_r_scene if pos_deck_continues else ext_trough_taper_edge_r_scene,
					SCENE_EXT_TROUGH_TAPER_R if pos_deck_continues else SCENE_EXT_TROUGH_TAPER_EDGE_R,
					base_wall + tan_vec * s_end,
					Basis(Vector3.UP, yaw_taper),
					Vector3.ONE,
					mat
				)

		if is_px_wall and hide_pos_x_panel:
			var door_hw := 0.64
			if s_start < -door_hw - 0.02:
				var end_a := minf(s_end, -door_hw)
				if end_a - s_start > 0.02:
					_spawn_joint(ext_trough_scene, SCENE_EXT_TROUGH, base_wall + tan_vec * ((s_start + end_a) * 0.5), Basis(Vector3.UP, yaw_trough), Vector3(1.0, 1.0, end_a - s_start), mat)
			if s_end > door_hw + 0.02:
				var start_b := maxf(s_start, door_hw)
				if s_end - start_b > 0.02:
					_spawn_joint(ext_trough_scene, SCENE_EXT_TROUGH, base_wall + tan_vec * ((start_b + s_end) * 0.5), Basis(Vector3.UP, yaw_trough), Vector3(1.0, 1.0, s_end - start_b), mat)
		else:
			var span := s_end - s_start
			if span > 0.02:
				var s_mid := (s_start + s_end) * 0.5
				_spawn_joint(
					ext_trough_scene,
					SCENE_EXT_TROUGH,
					base_wall + tan_vec * s_mid,
					Basis(Vector3.UP, yaw_trough),
					Vector3(1.0, 1.0, span),
					mat
				)

	# 4 cantos convexos onde duas calhas horizontais da própria célula se encontram
	var corner_wraps := [
		[4, 2, Vector3(-inner_x, 0.0, half_z), 0.0],
		[1, 4, Vector3(half_x, 0.0, inner_z), PI * 0.5],
		[8, 1, Vector3(inner_x, 0.0, -half_z), PI],
		[2, 8, Vector3(-half_x, 0.0, -inner_z), -PI * 0.5],
	]
	for cw in corner_wraps:
		var b1: int = cw[0]
		var b2: int = cw[1]
		if (trough_mask & b1) != 0 and (trough_mask & b2) != 0:
			_spawn_joint(
				ext_trough_corner_scene,
				SCENE_EXT_TROUGH_CORNER,
				cw[2],
				Basis(Vector3.UP, cw[3]),
				Vector3.ONE,
				mat
			)


func _spawn_vertical_ext_troughs(
	trough_mask: int,
	nb: Dictionary,
	cell_size: Vector3,
	half_x: float,
	half_z: float,
	r_in: float,
	r_ext: float,
	_hide_pos_x_panel: bool,
	mat: Material
) -> void:
	var b_vert := Basis(Vector3.RIGHT, PI * 0.5)
	var vdefs := [
		[16, 1, 1, Vector3(half_x, 0.0, half_z), PI * 0.5, 0.0, PI * 0.5],
		[32, 1, -1, Vector3(half_x, 0.0, -half_z), 0.0, -PI * 0.5, 0.0],
		[64, -1, 1, Vector3(-half_x, 0.0, half_z), PI, PI * 0.5, PI],
		[128, -1, -1, Vector3(-half_x, 0.0, -half_z), -PI * 0.5, PI, -PI * 0.5],
	]
	for vd in vdefs:
		var vbit: int = vd[0]
		if (trough_mask & vbit) == 0:
			continue
		var sx: int = vd[1]
		var sz: int = vd[2]
		var pxz: Vector3 = vd[3]
		var yaw_top: float = vd[4]
		var yaw_bot: float = vd[5]
		var cc_yaw: float = vd[6]

		var d_self := _occ(nb, 0, -1, 0)
		var d_air := _occ(nb, sx, -1, 0)
		var d_wall := _occ(nb, sx, -1, sz)

		var vy_start := 0.0
		if not d_self and not d_wall:
			vy_start = r_ext
			_spawn_joint(
				ext_trough_endcap_scene,
				SCENE_EXT_TROUGH_ENDCAP,
				Vector3(pxz.x, r_ext, pxz.z),
				Basis(Vector3.UP, yaw_bot) * Basis(Vector3.RIGHT, PI),
				Vector3.ONE,
				mat
			)
		elif d_self and d_wall and d_air:
			vy_start = r_in
			_spawn_joint(
				concave_corner_scene,
				SCENE_CONCAVE_CORNER,
				pxz,
				Basis(Vector3.UP, cc_yaw),
				Vector3.ONE,
				mat
			)
		elif d_self and not d_wall and not d_air:
			vy_start = r_ext
			var bot_self_zcont := (sx * sz) < 0
			_spawn_joint(
				ext_trough_step_cap_zcont_scene if bot_self_zcont else ext_trough_step_cap_xcont_scene,
				SCENE_EXT_TROUGH_STEP_CAP_ZCONT if bot_self_zcont else SCENE_EXT_TROUGH_STEP_CAP_XCONT,
				Vector3(pxz.x, r_ext, pxz.z),
				Basis(Vector3.UP, yaw_bot) * Basis(Vector3.RIGHT, PI),
				Vector3.ONE,
				mat
			)
		elif not d_self and d_wall and not _occ(nb, 0, -1, sz):
			vy_start = r_ext
			var bot_wall_zcont := (sx * sz) > 0
			_spawn_joint(
				ext_trough_step_cap_zcont_scene if bot_wall_zcont else ext_trough_step_cap_xcont_scene,
				SCENE_EXT_TROUGH_STEP_CAP_ZCONT if bot_wall_zcont else SCENE_EXT_TROUGH_STEP_CAP_XCONT,
				Vector3(pxz.x, r_ext, pxz.z),
				Basis(Vector3.UP, yaw_bot) * Basis(Vector3.RIGHT, PI),
				Vector3.ONE,
				mat
			)

		var u_self := _occ(nb, 0, 1, 0)
		var u_wall := _occ(nb, sx, 1, sz)
		var vy_end := cell_size.y
		if not u_self and not u_wall:
			vy_end = cell_size.y - r_ext
			_spawn_joint(
				ext_trough_endcap_scene,
				SCENE_EXT_TROUGH_ENDCAP,
				Vector3(pxz.x, cell_size.y - r_ext, pxz.z),
				Basis(Vector3.UP, yaw_top),
				Vector3.ONE,
				mat
			)
		elif u_self and not u_wall and not _occ(nb, sx, 1, 0):
			vy_end = cell_size.y - r_ext
			var top_self_zcont := (sx * sz) > 0
			_spawn_joint(
				ext_trough_step_cap_zcont_scene if top_self_zcont else ext_trough_step_cap_xcont_scene,
				SCENE_EXT_TROUGH_STEP_CAP_ZCONT if top_self_zcont else SCENE_EXT_TROUGH_STEP_CAP_XCONT,
				Vector3(pxz.x, cell_size.y - r_ext, pxz.z),
				Basis(Vector3.UP, yaw_top),
				Vector3.ONE,
				mat
			)
		elif not u_self and u_wall and not _occ(nb, 0, 1, sz):
			vy_end = cell_size.y - r_ext
			var top_wall_zcont := (sx * sz) < 0
			_spawn_joint(
				ext_trough_step_cap_zcont_scene if top_wall_zcont else ext_trough_step_cap_xcont_scene,
				SCENE_EXT_TROUGH_STEP_CAP_ZCONT if top_wall_zcont else SCENE_EXT_TROUGH_STEP_CAP_XCONT,
				Vector3(pxz.x, cell_size.y - r_ext, pxz.z),
				Basis(Vector3.UP, yaw_top),
				Vector3.ONE,
				mat
			)

		var vy_span := vy_end - vy_start
		if vy_span > 0.02:
			var vy_mid := (vy_start + vy_end) * 0.5
			_spawn_joint(
				ext_trough_scene,
				SCENE_EXT_TROUGH,
				Vector3(pxz.x, vy_mid, pxz.z),
				Basis(Vector3.UP, yaw_top) * b_vert,
				Vector3(1.0, 1.0, vy_span),
				mat
			)


func _spawn_step_corners(
	nb: Dictionary,
	cell_size: Vector3,
	r_ext: float,
	mat: Material
) -> void:
	var half_x := cell_size.x * 0.5
	var half_z := cell_size.z * 0.5
	var ex := half_x - r_ext
	var ez := half_z - r_ext
	var b_bot_flip := Basis(Vector3.RIGHT, PI)
	# [wall_dir(d), step_dir(p), yaw, anchor_x, anchor_z, top_is_m]
	var sc_defs := [
		[Vector3i(1, 0, 0), Vector3i(0, 0, -1), 0.0, ex, -half_z, false],
		[Vector3i(1, 0, 0), Vector3i(0, 0, 1), 0.0, ex, half_z, true],
		[Vector3i(0, 0, -1), Vector3i(-1, 0, 0), PI * 0.5, -half_x, -ez, false],
		[Vector3i(0, 0, -1), Vector3i(1, 0, 0), PI * 0.5, half_x, -ez, true],
		[Vector3i(-1, 0, 0), Vector3i(0, 0, 1), PI, -ex, half_z, false],
		[Vector3i(-1, 0, 0), Vector3i(0, 0, -1), PI, -ex, -half_z, true],
		[Vector3i(0, 0, 1), Vector3i(1, 0, 0), -PI * 0.5, half_x, ez, false],
		[Vector3i(0, 0, 1), Vector3i(-1, 0, 0), -PI * 0.5, -half_x, ez, true],
	]
	for sc in sc_defs:
		var d: Vector3i = sc[0]
		var p: Vector3i = sc[1]
		if _occ(nb, d.x, 0, d.z):
			continue
		if not _occ(nb, p.x, 0, p.z) or _occ(nb, p.x + d.x, 0, p.z + d.z):
			continue
		var yaw: float = sc[2]
		var ax: float = sc[3]
		var az: float = sc[4]
		var top_is_m: bool = sc[5]
		for ydir in [1, -1]:
			if not _occ(nb, 0, ydir, 0) or _occ(nb, d.x, ydir, d.z) or _occ(nb, p.x, ydir, p.z):
				continue
			var use_m := top_is_m if ydir > 0 else not top_is_m
			var basis_rot := Basis(Vector3.UP, yaw) if ydir > 0 else (Basis(Vector3.UP, yaw) * b_bot_flip)
			var y_pos := cell_size.y if ydir > 0 else 0.0
			_spawn_joint(
				ext_step_corner_m_scene if use_m else ext_step_corner_scene,
				SCENE_EXT_STEP_CORNER_M if use_m else SCENE_EXT_STEP_CORNER,
				Vector3(ax, y_pos, az),
				basis_rot,
				Vector3.ONE,
				mat
			)


func _ensure_container() -> void:
	if _trim_container == null or not is_instance_valid(_trim_container):
		_trim_container = get_node_or_null("GeneratedTrim") as Node3D
		if _trim_container == null:
			_trim_container = Node3D.new()
			_trim_container.name = "GeneratedTrim"
			add_child(_trim_container)


func _resolve_scene(override_scene: PackedScene, fallback_path: String) -> PackedScene:
	if override_scene != null:
		return override_scene
	if _scene_cache.has(fallback_path):
		return _scene_cache[fallback_path] as PackedScene
	if ResourceLoader.exists(fallback_path):
		var loaded := load(fallback_path) as PackedScene
		_scene_cache[fallback_path] = loaded
		return loaded
	return null


func _resolve_homogeneous_material() -> Material:
	if joint_material != null:
		return joint_material
	if cove_material != null:
		return cove_material
	if _default_mat_cache == null and ResourceLoader.exists(DEFAULT_MAT_PATH):
		_default_mat_cache = load(DEFAULT_MAT_PATH) as Material
	return _default_mat_cache


func _spawn_joint(
	override_scene: PackedScene,
	fallback_path: String,
	pos: Vector3,
	basis_rot: Basis,
	local_scale: Vector3,
	mat: Material
) -> void:
	var scene := _resolve_scene(override_scene, fallback_path)
	if scene == null:
		return
	var inst := scene.instantiate() as Node3D
	if inst == null:
		return
	inst.transform = Transform3D(basis_rot.scaled_local(local_scale), pos)
	if mat != null:
		_apply_material_recursive(inst, mat)
	_trim_container.add_child(inst)


func _apply_material_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat
	for child in node.get_children():
		_apply_material_recursive(child, mat)
