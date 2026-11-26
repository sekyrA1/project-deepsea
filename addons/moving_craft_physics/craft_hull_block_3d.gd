@tool
class_name CraftHullBlock3D
extends Node3D
## Placa/bloco modular de casco danificável e consertável para células do Grid 3D.
## Suporta redimensionamento por face (X/Y/Z), reparo por dentro e por fora e vazamento físico ao romper.

@export var panel_size: Vector3 = Vector3(2.0, 2.5, 0.14):
	set(value):
		panel_size = value
		if is_node_ready():
			_apply_dimensions()

@export var inward_normal: Vector3 = Vector3(0.0, 0.0, 1.0):
	set(value):
		inward_normal = value
		if is_node_ready():
			_apply_dimensions()

@export var interact_thickness_margin: float = 0.22:
	set(value):
		interact_thickness_margin = value
		if is_node_ready():
			_apply_dimensions()

@export var is_window: bool = false:
	set(value):
		is_window = value
		if is_node_ready():
			_apply_dimensions()

@export_range(0.14, 0.8, 0.01) var window_border_width: float = 0.26:
	set(value):
		window_border_width = value
		if is_node_ready():
			_apply_dimensions()

@export_range(0.0, 0.65, 0.01) var window_bottom_ratio: float = 0.0:
	set(value):
		window_bottom_ratio = value
		if is_node_ready():
			_apply_dimensions()

@export_flags("-U", "+U", "-V", "+V") var edge_trim_mask: int = 0:
	set(value):
		edge_trim_mask = value
		if is_node_ready():
			_apply_dimensions()

@export_flags("-U/+V", "+U/+V", "-U/-V", "+U/-V") var corner_cut_mask: int = 0:
	set(value):
		corner_cut_mask = value
		if is_node_ready():
			_apply_dimensions()

@export_range(0.0, 0.35, 0.01) var trim_inset: float = 0.14:
	set(value):
		trim_inset = value
		if is_node_ready():
			_apply_dimensions()

@export var glass_material: Material
@export var frame_trim_material: Material

@export_group("Referências Internas")
@export var health_component: HealthComponent
@export var repairable_node: RepairableNode
@export var leak_modifier: ResourceModifierNode
@export var breach_hazard: PhysicalHazardArea3D
@export var breach_particles: GPUParticles3D
@export var hull_collider: CollisionShape3D
@export var repair_interact_shape: CollisionShape3D
@export var intact_mesh: MeshInstance3D
@export var damaged_mesh: MeshInstance3D
@export var broken_mesh: MeshInstance3D
@export var intact_material_override: Material:
	set(value):
		intact_material_override = value
		if is_node_ready():
			_apply_dimensions()

var is_face_active: bool = true
var _window_visuals: Node3D
var _cached_glass_material: Material
var _cached_trim_material: Material


func _ready() -> void:
	_apply_dimensions()
	set_face_active(is_face_active and visible)


func set_window_enabled(enabled: bool) -> void:
	if is_window == enabled and (_window_visuals != null) == enabled:
		return
	is_window = enabled
	if is_node_ready():
		_apply_dimensions()


func set_edge_trim_mask(mask: int, inset: float = 0.14, corner_cuts: int = 0) -> void:
	if edge_trim_mask == mask and is_equal_approx(trim_inset, inset) and corner_cut_mask == corner_cuts:
		return
	edge_trim_mask = mask
	trim_inset = inset
	corner_cut_mask = corner_cuts
	if is_node_ready():
		_apply_dimensions()


func _compute_trimmed_bounds(nrm: Vector3) -> Dictionary:
	var axes := _get_face_axes(nrm)
	var u_axis: Vector3 = axes["u"]
	var v_axis: Vector3 = axes["v"]
	var t_axis: Vector3 = axes["t"]
	var raw_u := absf(panel_size.dot(u_axis))
	var raw_v := absf(panel_size.dot(v_axis))
	var thickness := maxf(0.06, absf(panel_size.dot(t_axis)))
	var inset := maxf(0.0, trim_inset)
	var u0 := -raw_u * 0.5 + (inset if (edge_trim_mask & 1) != 0 else 0.0)
	var u1 := raw_u * 0.5 - (inset if (edge_trim_mask & 2) != 0 else 0.0)
	var v0 := -raw_v * 0.5 + (inset if (edge_trim_mask & 4) != 0 else 0.0)
	var v1 := raw_v * 0.5 - (inset if (edge_trim_mask & 8) != 0 else 0.0)
	var su := maxf(0.08, u1 - u0)
	var sv := maxf(0.08, v1 - v0)
	var center_uv := u_axis * ((u0 + u1) * 0.5) + v_axis * ((v0 + v1) * 0.5)
	var visual_size := u_axis * su + v_axis * sv + t_axis * thickness
	return {
		"u": u_axis,
		"v": v_axis,
		"t": t_axis,
		"center_uv": center_uv,
		"visual_size": visual_size,
	}


func _apply_dimensions() -> void:
	var nrm := inward_normal.normalized() if not inward_normal.is_zero_approx() else Vector3(0.0, 0.0, 1.0)

	if hull_collider != null:
		var box_col := BoxShape3D.new()
		box_col.size = panel_size
		hull_collider.shape = box_col

	var bounds := _compute_trimmed_bounds(nrm)
	var u_axis: Vector3 = bounds["u"]
	var v_axis: Vector3 = bounds["v"]
	var t_axis: Vector3 = bounds["t"]
	var center_uv: Vector3 = bounds["center_uv"]
	var visual_size: Vector3 = bounds["visual_size"]
	var frame_mesh: Mesh
	if is_window:
		frame_mesh = _build_window_surround_mesh(nrm, visual_size, center_uv)
	elif edge_trim_mask == 0 and corner_cut_mask == 0:
		var box_mesh := BoxMesh.new()
		box_mesh.size = visual_size
		frame_mesh = box_mesh
	elif corner_cut_mask != 0:
		var st_cut := SurfaceTool.new()
		st_cut.begin(Mesh.PRIMITIVE_TRIANGLES)
		_append_corner_cut_box_to_surface_tool(st_cut, u_axis, v_axis, t_axis, center_uv, visual_size, corner_cut_mask, maxf(0.02, trim_inset))
		frame_mesh = st_cut.commit()
	else:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_append_box_to_surface_tool(st, center_uv, visual_size)
		frame_mesh = st.commit()

	for mesh_inst in [intact_mesh, damaged_mesh, broken_mesh]:
		if mesh_inst != null:
			mesh_inst.mesh = frame_mesh

	if intact_mesh != null and intact_material_override != null:
		intact_mesh.material_override = intact_material_override

	_sync_window_visuals(nrm, visual_size, center_uv)

	if repair_interact_shape != null:
		var inter_box := BoxShape3D.new()
		inter_box.size = panel_size + (nrm.abs() * interact_thickness_margin)
		repair_interact_shape.shape = inter_box

	if breach_particles != null:
		breach_particles.position = nrm * 0.08
		if breach_particles.process_material is ParticleProcessMaterial:
			var pmat := (breach_particles.process_material as ParticleProcessMaterial).duplicate() as ParticleProcessMaterial
			pmat.direction = nrm
			breach_particles.process_material = pmat

	if breach_hazard != null:
		breach_hazard.local_force_direction = nrm
		breach_hazard.position = nrm * 0.55


func set_face_active(active: bool) -> void:
	is_face_active = active
	visible = active
	if Engine.is_editor_hint():
		return

	if health_component != null:
		health_component.set_meta(&"hull_face_inactive", not active)
	if repairable_node != null:
		repairable_node.set_repair_enabled(active)

	if not active:
		if leak_modifier != null:
			leak_modifier.deactivate_modifier()
		if breach_hazard != null:
			breach_hazard.deactivate_hazard()


func _get_face_axes(nrm: Vector3) -> Dictionary:
	var n_abs := nrm.abs()
	var u_axis := Vector3.RIGHT
	var v_axis := Vector3.UP
	var t_axis := Vector3.BACK
	if n_abs.y >= n_abs.x and n_abs.y >= n_abs.z:
		u_axis = Vector3.RIGHT
		v_axis = Vector3.BACK
		t_axis = Vector3.UP
	elif n_abs.x >= n_abs.y and n_abs.x >= n_abs.z:
		u_axis = Vector3.BACK
		v_axis = Vector3.UP
		t_axis = Vector3.RIGHT
	return {"u": u_axis, "v": v_axis, "t": t_axis}


func _compute_window_layout(nrm: Vector3, visual_size: Vector3) -> Dictionary:
	var axes := _get_face_axes(nrm)
	var u_axis: Vector3 = axes["u"]
	var v_axis: Vector3 = axes["v"]
	var t_axis: Vector3 = axes["t"]
	var span_u := absf(visual_size.dot(u_axis))
	var span_v := absf(visual_size.dot(v_axis))
	var thickness := maxf(0.06, absf(visual_size.dot(t_axis)))
	var border_u := clampf(window_border_width, 0.16, span_u * 0.34)
	var border_v := clampf(window_border_width, 0.16, span_v * 0.34)
	var top_bar_v := border_v
	var bottom_bar_v := border_v
	if window_bottom_ratio > 0.001:
		bottom_bar_v = clampf(span_v * clampf(window_bottom_ratio, 0.0, 0.65), border_v, span_v - top_bar_v - 0.24)
	var inner_u := maxf(0.24, span_u - border_u * 2.0)
	var inner_v := maxf(0.24, span_v - top_bar_v - bottom_bar_v)
	var window_center_v_offset := (bottom_bar_v - top_bar_v) * 0.5
	return {
		"u": u_axis,
		"v": v_axis,
		"t": t_axis,
		"span_u": span_u,
		"span_v": span_v,
		"thickness": thickness,
		"border_u": border_u,
		"border_v": border_v,
		"top_bar_v": top_bar_v,
		"bottom_bar_v": bottom_bar_v,
		"inner_u": inner_u,
		"inner_v": inner_v,
		"window_center_v_offset": window_center_v_offset,
	}


func _build_window_surround_mesh(nrm: Vector3, visual_size: Vector3, center_uv: Vector3 = Vector3.ZERO) -> ArrayMesh:
	var layout := _compute_window_layout(nrm, visual_size)
	var u_axis: Vector3 = layout["u"]
	var v_axis: Vector3 = layout["v"]
	var t_axis: Vector3 = layout["t"]
	var span_u: float = layout["span_u"]
	var span_v: float = layout["span_v"]
	var thickness: float = layout["thickness"]
	var border_u: float = layout["border_u"]
	var top_bar_v: float = layout["top_bar_v"]
	var bottom_bar_v: float = layout["bottom_bar_v"]
	var inner_v: float = layout["inner_v"]
	var center_v_offset: float = layout["window_center_v_offset"]

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 4 barras do envoltório metálico perfurado ao redor do vão da janela
	var top_size := u_axis * span_u + v_axis * top_bar_v + t_axis * thickness
	var top_center := center_uv + v_axis * ((span_v - top_bar_v) * 0.5)
	_append_box_to_surface_tool(st, top_center, top_size)

	var bottom_size := u_axis * span_u + v_axis * bottom_bar_v + t_axis * thickness
	var bottom_center := center_uv - v_axis * ((span_v - bottom_bar_v) * 0.5)
	_append_box_to_surface_tool(st, bottom_center, bottom_size)

	var side_size := u_axis * border_u + v_axis * inner_v + t_axis * thickness
	var u_offset := (span_u - border_u) * 0.5
	var window_mid := center_uv + v_axis * center_v_offset
	_append_box_to_surface_tool(st, window_mid - u_axis * u_offset, side_size)
	_append_box_to_surface_tool(st, window_mid + u_axis * u_offset, side_size)

	return st.commit()


func _append_box_to_surface_tool(st: SurfaceTool, center: Vector3, box_size: Vector3) -> void:
	var h := box_size * 0.5
	var faces := [
		{"n": Vector3.RIGHT, "u": Vector3.BACK, "v": Vector3.UP, "d": h.x, "su": h.z, "sv": h.y},
		{"n": Vector3.LEFT, "u": Vector3.FORWARD, "v": Vector3.UP, "d": h.x, "su": h.z, "sv": h.y},
		{"n": Vector3.UP, "u": Vector3.RIGHT, "v": Vector3.BACK, "d": h.y, "su": h.x, "sv": h.z},
		{"n": Vector3.DOWN, "u": Vector3.RIGHT, "v": Vector3.FORWARD, "d": h.y, "su": h.x, "sv": h.z},
		{"n": Vector3.BACK, "u": Vector3.LEFT, "v": Vector3.UP, "d": h.z, "su": h.x, "sv": h.y},
		{"n": Vector3.FORWARD, "u": Vector3.RIGHT, "v": Vector3.UP, "d": h.z, "su": h.x, "sv": h.y},
	]
	for f in faces:
		var fn: Vector3 = f["n"]
		var fu: Vector3 = f["u"]
		var fv: Vector3 = f["v"]
		var face_center := center + fn * float(f["d"])
		var eu := fu * float(f["su"])
		var ev := fv * float(f["sv"])
		var p0 := face_center - eu - ev
		var p1 := face_center + eu - ev
		var p2 := face_center + eu + ev
		var p3 := face_center - eu + ev
		st.set_normal(fn)
		st.set_uv(Vector2(0.0, 1.0))
		st.add_vertex(p0)
		st.set_uv(Vector2(1.0, 1.0))
		st.add_vertex(p1)
		st.set_uv(Vector2(1.0, 0.0))
		st.add_vertex(p2)
		st.set_uv(Vector2(0.0, 1.0))
		st.add_vertex(p0)
		st.set_uv(Vector2(1.0, 0.0))
		st.add_vertex(p2)
		st.set_uv(Vector2(0.0, 0.0))
		st.add_vertex(p3)


func _append_corner_cut_box_to_surface_tool(
	st: SurfaceTool,
	u_axis: Vector3,
	v_axis: Vector3,
	t_axis: Vector3,
	center: Vector3,
	box_size: Vector3,
	cut_mask: int,
	cut_r: float
) -> void:
	var su := absf(box_size.dot(u_axis))
	var sv := absf(box_size.dot(v_axis))
	var thickness := maxf(0.06, absf(box_size.dot(t_axis)))
	var hu := su * 0.5
	var hv := sv * 0.5
	var ht := thickness * 0.5
	var r := clampf(cut_r, 0.02, minf(hu, hv) * 0.48)
	var segs := 8

	var poly: Array[Vector2] = []
	var poly_nrm: Array[Vector2] = []
	var corners := [
		[4, Vector2(-hu + r, -hv + r), PI, PI * 1.5, Vector2(-hu, -hv)],
		[8, Vector2(hu - r, -hv + r), PI * 1.5, TAU, Vector2(hu, -hv)],
		[2, Vector2(hu - r, hv - r), 0.0, PI * 0.5, Vector2(hu, hv)],
		[1, Vector2(-hu + r, hv - r), PI * 0.5, PI, Vector2(-hu, hv)],
	]
	for cd in corners:
		var bit: int = cd[0]
		if (cut_mask & bit) != 0:
			var c: Vector2 = cd[1]
			var a0: float = cd[2]
			var a1: float = cd[3]
			for k in range(segs + 1):
				var ang := lerpf(a0, a1, float(k) / float(segs))
				var dir := Vector2(cos(ang), sin(ang))
				poly.append(c + dir * r)
				poly_nrm.append(dir)
		else:
			var pt: Vector2 = cd[4]
			poly.append(pt)
			poly_nrm.append(Vector2.ZERO)

	var count := poly.size()
	var c_front := center + t_axis * ht
	var c_back := center - t_axis * ht
	for i in range(count):
		var a2: Vector2 = poly[i]
		var b2: Vector2 = poly[(i + 1) % count]
		if a2.distance_squared_to(b2) < 1e-10:
			continue
		var a_f := c_front + u_axis * a2.x + v_axis * a2.y
		var b_f := c_front + u_axis * b2.x + v_axis * b2.y
		var a_b := c_back + u_axis * a2.x + v_axis * a2.y
		var b_b := c_back + u_axis * b2.x + v_axis * b2.y
		var uva := Vector2(a2.x / su + 0.5, 0.5 - a2.y / sv)
		var uvb := Vector2(b2.x / su + 0.5, 0.5 - b2.y / sv)

		_add_hull_tri_cw(st, c_front, a_f, b_f, t_axis, Vector2(0.5, 0.5), uva, uvb)
		_add_hull_tri_cw(st, c_back, b_b, a_b, -t_axis, Vector2(0.5, 0.5), uvb, uva)

		var na2: Vector2 = poly_nrm[i]
		var nb2: Vector2 = poly_nrm[(i + 1) % count]
		var na: Vector3
		var nb: Vector3
		if na2 != Vector2.ZERO and nb2 != Vector2.ZERO:
			na = (u_axis * na2.x + v_axis * na2.y).normalized()
			nb = (u_axis * nb2.x + v_axis * nb2.y).normalized()
		else:
			var edge2 := b2 - a2
			var out2 := Vector2(edge2.y, -edge2.x).normalized()
			na = (u_axis * out2.x + v_axis * out2.y).normalized()
			nb = na
		var side_n := (na + nb).normalized()
		_add_hull_tri_cw(st, a_b, b_b, b_f, side_n, Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), na, nb, nb)
		_add_hull_tri_cw(st, a_b, b_f, a_f, side_n, Vector2(0, 1), Vector2(1, 0), Vector2(0, 0), na, nb, na)


func _add_hull_tri_cw(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	ref_n: Vector3,
	uv0: Vector2,
	uv1: Vector2,
	uv2: Vector2,
	n0: Vector3 = Vector3.ZERO,
	n1: Vector3 = Vector3.ZERO,
	n2: Vector3 = Vector3.ZERO
) -> void:
	var cn := (p1 - p0).cross(p2 - p0)
	if cn.length_squared() < 1e-14:
		return
	var vn0 := n0 if n0 != Vector3.ZERO else ref_n
	var vn1 := n1 if n1 != Vector3.ZERO else ref_n
	var vn2 := n2 if n2 != Vector3.ZERO else ref_n
	if cn.dot(ref_n) < 0.0:
		st.set_normal(vn0); st.set_uv(uv0); st.add_vertex(p0)
		st.set_normal(vn1); st.set_uv(uv1); st.add_vertex(p1)
		st.set_normal(vn2); st.set_uv(uv2); st.add_vertex(p2)
	else:
		st.set_normal(vn0); st.set_uv(uv0); st.add_vertex(p0)
		st.set_normal(vn2); st.set_uv(uv2); st.add_vertex(p2)
		st.set_normal(vn1); st.set_uv(uv1); st.add_vertex(p1)


func _sync_window_visuals(nrm: Vector3, visual_size: Vector3, center_uv: Vector3 = Vector3.ZERO) -> void:
	if _window_visuals != null and is_instance_valid(_window_visuals):
		if _window_visuals.get_parent() == self:
			remove_child(_window_visuals)
		_window_visuals.queue_free()
		_window_visuals = null

	if not is_window:
		return

	var layout := _compute_window_layout(nrm, visual_size)
	var u_axis: Vector3 = layout["u"]
	var v_axis: Vector3 = layout["v"]
	var t_axis: Vector3 = layout["t"]
	var thickness: float = layout["thickness"]
	var inner_u: float = layout["inner_u"]
	var inner_v: float = layout["inner_v"]
	var center_v_offset: float = layout["window_center_v_offset"]

	var container := Node3D.new()
	container.name = "WindowVisuals"
	container.position = center_uv + v_axis * center_v_offset
	add_child(container)
	_window_visuals = container

	var g_mat := _resolve_glass_material()
	var trim_mat := _resolve_trim_material()

	# Vidro blindado translúcido permitindo visão do oceano
	var glass_mesh := BoxMesh.new()
	glass_mesh.size = u_axis * (inner_u + 0.04) + v_axis * (inner_v + 0.04) + t_axis * 0.036
	var glass_inst := MeshInstance3D.new()
	glass_inst.name = "WindowGlassPane"
	glass_inst.mesh = glass_mesh
	if g_mat != null:
		glass_inst.material_override = g_mat
	glass_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	container.add_child(glass_inst)

	# Moldura chanfrada/curva homogênea integrada no mesmo metal do casco (sem cilindros amarelos)
	var bezel_inst := MeshInstance3D.new()
	bezel_inst.name = "WindowHomogeneousBezel"
	bezel_inst.mesh = _build_homogeneous_window_bezel(u_axis, v_axis, t_axis, inner_u, inner_v, thickness)
	if trim_mat != null:
		bezel_inst.material_override = trim_mat
	container.add_child(bezel_inst)


func _build_homogeneous_window_bezel(
	u_axis: Vector3,
	v_axis: Vector3,
	t_axis: Vector3,
	inner_u: float,
	inner_v: float,
	thickness: float
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var hu := inner_u * 0.5
	var hv := inner_v * 0.5
	var corner_r := minf(0.11, minf(hu * 0.35, hv * 0.35))
	var path_pts: Array[Vector2] = []
	var path_out: Array[Vector2] = []

	var corners := [
		{"c": Vector2(hu - corner_r, hv - corner_r), "a0": 0.0, "a1": PI * 0.5},
		{"c": Vector2(-hu + corner_r, hv - corner_r), "a0": PI * 0.5, "a1": PI},
		{"c": Vector2(-hu + corner_r, -hv + corner_r), "a0": PI, "a1": PI * 1.5},
		{"c": Vector2(hu - corner_r, -hv + corner_r), "a0": PI * 1.5, "a1": TAU},
	]
	var arc_segs := 5
	for cd in corners:
		var c: Vector2 = cd["c"]
		var a0: float = cd["a0"]
		var a1: float = cd["a1"]
		for k in range(arc_segs + 1):
			var ang := lerpf(a0, a1, float(k) / float(arc_segs))
			var dir := Vector2(cos(ang), sin(ang))
			path_pts.append(c + dir * corner_r)
			path_out.append(dir)
	path_pts.append(path_pts[0])
	path_out.append(path_out[0])

	# Perfil arredondado do rebordo: acompanha a espessura da chapa e recua suavemente até o vidro
	var ht := thickness * 0.5
	var lip := 0.022
	var frame_out := 0.045
	var prof: Array[Vector2] = [
		Vector2(frame_out, -ht + 0.005),
		Vector2(frame_out, -(ht + lip)),
		Vector2(0.0, -(ht + lip)),
		Vector2(-0.032, -0.018),
		Vector2(-0.032, 0.018),
		Vector2(0.0, ht + lip),
		Vector2(frame_out, ht + lip),
		Vector2(frame_out, ht - 0.005),
	]

	var ring_count := path_pts.size()
	var prof_count := prof.size()
	for i in range(ring_count - 1):
		var pA: Vector2 = path_pts[i]
		var pB: Vector2 = path_pts[i + 1]
		var outA: Vector2 = path_out[i]
		var outB: Vector2 = path_out[i + 1]
		for j in range(prof_count - 1):
			var s0: Vector2 = prof[j]
			var s1: Vector2 = prof[j + 1]
			var v00: Vector3 = u_axis * (pA.x + outA.x * s0.x) + v_axis * (pA.y + outA.y * s0.x) + t_axis * s0.y
			var v10: Vector3 = u_axis * (pB.x + outB.x * s0.x) + v_axis * (pB.y + outB.y * s0.x) + t_axis * s0.y
			var v01: Vector3 = u_axis * (pA.x + outA.x * s1.x) + v_axis * (pA.y + outA.y * s1.x) + t_axis * s1.y
			var v11: Vector3 = u_axis * (pB.x + outB.x * s1.x) + v_axis * (pB.y + outB.y * s1.x) + t_axis * s1.y

			var e1: Vector3 = v10 - v00
			var e2: Vector3 = v01 - v00
			var fn: Vector3 = e1.cross(e2)
			if fn.length_squared() < 1e-10:
				continue
			var ds: Vector2 = s1 - s0
			var radial_out: Vector3 = (u_axis * (outA.x + outB.x) + v_axis * (outA.y + outB.y)).normalized()
			var expected_n: Vector3 = (radial_out * (-ds.y) + t_axis * ds.x).normalized()
			st.set_normal(expected_n)
			if fn.dot(expected_n) < 0.0:
				st.add_vertex(v00); st.add_vertex(v10); st.add_vertex(v01)
				st.add_vertex(v10); st.add_vertex(v11); st.add_vertex(v01)
			else:
				st.add_vertex(v00); st.add_vertex(v01); st.add_vertex(v10)
				st.add_vertex(v10); st.add_vertex(v01); st.add_vertex(v11)

	return st.commit()


func _resolve_glass_material() -> Material:
	if glass_material != null:
		return glass_material
	if _cached_glass_material == null and ResourceLoader.exists("res://assets/materials/mat_cockpit_glass.tres"):
		_cached_glass_material = load("res://assets/materials/mat_cockpit_glass.tres") as Material
	return _cached_glass_material


func _resolve_trim_material() -> Material:
	if frame_trim_material != null:
		return frame_trim_material
	if intact_material_override != null:
		return intact_material_override
	if _cached_trim_material == null and ResourceLoader.exists("res://assets/materials/mat_hull_metal.tres"):
		_cached_trim_material = load("res://assets/materials/mat_hull_metal.tres") as Material
	return _cached_trim_material
