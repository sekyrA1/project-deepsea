class_name ProceduralStationDecorator3D
extends Node3D
## Gerador procedural temático de arquitetura e decoração para a cápsula da estação.
## Aplica paletas de iluminação/materiais e constrói costelas, tubulações, mesa tática e mobílias sem obstruir NPC/Loja.

enum StationTheme {
	INDUSTRIAL_REFINERY = 0,
	BIOLUM_LAB = 1,
	SUNKEN_SALVAGE = 2,
	THERMAL_FOUNDRY = 3,
}

const THEME_CONFIGS := {
	StationTheme.INDUSTRIAL_REFINERY: {
		"name": "DOCA REFINARIA ATLAS",
		"shell": Color(0.14, 0.15, 0.14, 1.0),
		"trim": Color(0.38, 0.20, 0.08, 1.0),
		"floor": Color(0.085, 0.09, 0.085, 1.0),
		"accent": Color(0.92, 0.56, 0.18, 1.0),
		"light": Color(1.0, 0.62, 0.24, 1.0),
		"door_light": Color(1.0, 0.54, 0.14, 1.0),
		"seal": Color(0.32, 0.26, 0.18, 0.18),
	},
	StationTheme.BIOLUM_LAB: {
		"name": "ENTREPOSTO NEREUS",
		"shell": Color(0.13, 0.16, 0.16, 1.0),
		"trim": Color(0.24, 0.28, 0.26, 1.0),
		"floor": Color(0.08, 0.095, 0.095, 1.0),
		"accent": Color(0.76, 0.72, 0.48, 1.0),
		"light": Color(0.84, 0.88, 0.82, 1.0),
		"door_light": Color(0.95, 0.64, 0.24, 1.0),
		"seal": Color(0.22, 0.30, 0.28, 0.18),
	},
	StationTheme.SUNKEN_SALVAGE: {
		"name": "ENTREPOSTO ABISSAL",
		"shell": Color(0.13, 0.14, 0.13, 1.0),
		"trim": Color(0.42, 0.24, 0.09, 1.0),
		"floor": Color(0.08, 0.085, 0.08, 1.0),
		"accent": Color(0.88, 0.58, 0.20, 1.0),
		"light": Color(0.96, 0.72, 0.38, 1.0),
		"door_light": Color(1.0, 0.56, 0.18, 1.0),
		"seal": Color(0.26, 0.24, 0.18, 0.18),
	},
	StationTheme.THERMAL_FOUNDRY: {
		"name": "FORJA VULCANO",
		"shell": Color(0.12, 0.11, 0.11, 1.0),
		"trim": Color(0.36, 0.16, 0.08, 1.0),
		"floor": Color(0.075, 0.07, 0.07, 1.0),
		"accent": Color(0.95, 0.44, 0.14, 1.0),
		"light": Color(1.0, 0.54, 0.22, 1.0),
		"door_light": Color(1.0, 0.42, 0.14, 1.0),
		"seal": Color(0.30, 0.18, 0.12, 0.18),
	},
}

@export var auto_configure_on_ready: bool = true
@export var default_sector_index: int = 1
@export var default_seed: int = 4242

var current_theme: int = StationTheme.INDUSTRIAL_REFINERY
var current_theme_name: String = "REFINARIA ATLAS"

var _arch_root: Node3D
var _props_root: Node3D
var _hull_mat: StandardMaterial3D
var _trim_mat: StandardMaterial3D
var _floor_mat: StandardMaterial3D
var _accent_mat: StandardMaterial3D
var _glass_mat: StandardMaterial3D
var _crate_mat: StandardMaterial3D


func _ready() -> void:
	add_to_group(&"station_decorators")
	if auto_configure_on_ready:
		configure_station(default_sector_index, default_seed)


func configure_station(sector_idx: int, seed_val: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(seed_val) + sector_idx * 3571
	var theme_offset := posmod(absi(seed_val), 4)
	current_theme = posmod(sector_idx - 1 + theme_offset, 4)
	var cfg: Dictionary = THEME_CONFIGS.get(current_theme, THEME_CONFIGS[StationTheme.INDUSTRIAL_REFINERY])
	current_theme_name = str(cfg.get("name", "ESTAÇÃO ABISSAL"))

	_build_theme_materials(cfg)
	_apply_palette_to_capsule(cfg, sector_idx)
	_clear_generated_roots()
	_build_architecture(cfg)
	_build_procedural_props(rng, cfg)


func get_generated_prop_count() -> int:
	if _props_root == null:
		return 0
	return _props_root.get_child_count()


func _build_theme_materials(cfg: Dictionary) -> void:
	_hull_mat = StandardMaterial3D.new()
	_hull_mat.albedo_color = cfg["shell"]
	_hull_mat.metallic = 0.45
	_hull_mat.roughness = 0.78

	_trim_mat = StandardMaterial3D.new()
	_trim_mat.albedo_color = cfg["trim"]
	_trim_mat.metallic = 0.38
	_trim_mat.roughness = 0.74

	_floor_mat = StandardMaterial3D.new()
	_floor_mat.albedo_color = cfg["floor"]
	_floor_mat.metallic = 0.32
	_floor_mat.roughness = 0.86

	_accent_mat = StandardMaterial3D.new()
	_accent_mat.albedo_color = cfg["accent"]
	_accent_mat.emission_enabled = true
	_accent_mat.emission = cfg["accent"]
	_accent_mat.emission_energy_multiplier = 0.42

	_glass_mat = StandardMaterial3D.new()
	_glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var ac: Color = cfg["accent"]
	_glass_mat.albedo_color = Color(ac.r * 0.4, ac.g * 0.45, ac.b * 0.42, 0.22)
	_glass_mat.roughness = 0.18
	_glass_mat.metallic = 0.12

	_crate_mat = StandardMaterial3D.new()
	_crate_mat.albedo_color = (cfg["trim"] as Color).darkened(0.35)
	_crate_mat.metallic = 0.22
	_crate_mat.roughness = 0.84


func _apply_palette_to_capsule(cfg: Dictionary, sector_idx: int) -> void:
	var capsule := get_parent()
	if capsule == null:
		return

	var shell_nodes := [
		"HullBody/RoofCol/RoofMesh",
		"HullBody/BackWallCol/Mesh",
		"HullBody/NorthEndWallCol/Mesh",
		"HullBody/SouthEndWallCol/Mesh",
		"HullBody/FrontSouthWallCol/Mesh",
		"HullBody/FrontNorthLowerWall/Mesh",
		"HullBody/FrontNorthUpperWall/Mesh",
		"CapsuleDomeRoofVisual",
	]
	for p in shell_nodes:
		var m := capsule.get_node_or_null(p) as MeshInstance3D
		if m != null:
			m.material_override = _hull_mat

	var floor_mesh := capsule.get_node_or_null("HullBody/FloorCol/FloorMesh") as MeshInstance3D
	if floor_mesh != null:
		floor_mesh.material_override = _floor_mat

	var lintel_mesh := capsule.get_node_or_null("HullBody/DoorLintelCol/Mesh") as MeshInstance3D
	if lintel_mesh != null:
		lintel_mesh.material_override = _trim_mat

	var seal_mesh := capsule.get_node_or_null("AirlockHydroSeal") as MeshInstance3D
	if seal_mesh != null:
		var seal_mat := StandardMaterial3D.new()
		seal_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		seal_mat.albedo_color = cfg["seal"]
		seal_mat.emission_enabled = true
		seal_mat.emission = cfg["accent"]
		seal_mat.emission_energy_multiplier = 0.95
		seal_mesh.material_override = seal_mat

	for light_name in ["InteriorLightA", "InteriorLightB"]:
		var ol := capsule.get_node_or_null(light_name) as OmniLight3D
		if ol != null:
			ol.light_color = cfg["light"]

	var door_light := capsule.get_node_or_null("DoorBeaconLight") as OmniLight3D
	if door_light != null:
		door_light.light_color = cfg["door_light"]

	var sign_lbl := capsule.get_node_or_null("EntranceSignLabel3D") as Label3D
	if sign_lbl != null:
		sign_lbl.modulate = cfg["accent"]
		sign_lbl.text = "SETOR %02d — %s\n(AR SECO) DOCA DE EXTRAÇÃO" % [sector_idx, current_theme_name]


func _clear_generated_roots() -> void:
	for existing in [_arch_root, _props_root]:
		if existing != null and is_instance_valid(existing):
			existing.queue_free()
	_arch_root = Node3D.new()
	_arch_root.name = "GeneratedArchitecture"
	add_child(_arch_root)

	_props_root = Node3D.new()
	_props_root.name = "GeneratedProps"
	add_child(_props_root)


func _build_architecture(_cfg: Dictionary) -> void:
	# 1. Costelas estruturais internas com filetes LED temáticos
	for z_pos in [-5.1, -1.9, 1.9, 5.1]:
		var rib := Node3D.new()
		rib.position = Vector3(0.0, 0.0, z_pos)
		_arch_root.add_child(rib)
		_add_box(rib, Vector3(-3.95, 2.0, 0.0), Vector3(0.28, 4.0, 0.32), _trim_mat)
		_add_box(rib, Vector3(3.95, 2.0, 0.0), Vector3(0.28, 4.0, 0.32), _trim_mat)
		_add_box(rib, Vector3(0.0, 3.85, 0.0), Vector3(8.1, 0.28, 0.34), _trim_mat)
		_add_box(rib, Vector3(-3.78, 2.1, 0.0), Vector3(0.06, 2.8, 0.08), _accent_mat)
		_add_box(rib, Vector3(3.78, 2.1, 0.0), Vector3(0.06, 2.8, 0.08), _accent_mat)

	# 2. Tubulação aérea no teto + luminárias suspensas
	for pipe_x in [-1.8, 1.6]:
		_add_cylinder(_arch_root, Vector3(pipe_x, 3.68, 0.0), 0.11, 12.6, _trim_mat, Vector3(PI * 0.5, 0.0, 0.0))
	for lamp_z in [-3.4, 0.0, 3.4]:
		_add_box(_arch_root, Vector3(-0.3, 3.92, lamp_z), Vector3(2.2, 0.12, 0.26), _trim_mat)
		_add_box(_arch_root, Vector3(-0.3, 3.84, lamp_z), Vector3(1.9, 0.05, 0.16), _accent_mat)

	# 3. Passarela central do piso (flush e decorativa, sem colisão elevada)
	for grate_z in [-3.2, -1.6, 0.0, 1.6, 3.2]:
		_add_box(_arch_root, Vector3(-0.6, 0.012, grate_z), Vector3(2.8, 0.024, 1.2), _trim_mat)
		_add_box(_arch_root, Vector3(-0.6, 0.026, grate_z), Vector3(2.4, 0.008, 0.85), _floor_mat)

	# 4. Moldura iluminada da comporta de entrada (x = -4.2)
	_add_box(_arch_root, Vector3(-4.15, 1.55, -1.9), Vector3(0.35, 3.1, 0.22), _trim_mat)
	_add_box(_arch_root, Vector3(-4.15, 1.55, 1.9), Vector3(0.35, 3.1, 0.22), _trim_mat)
	_add_box(_arch_root, Vector3(-4.02, 1.55, -1.85), Vector3(0.08, 2.8, 0.08), _accent_mat)
	_add_box(_arch_root, Vector3(-4.02, 1.55, 1.85), Vector3(0.08, 2.8, 0.08), _accent_mat)

	# 5. Detalhes externos da cápsula (tanques laterais e torre de comunicações)
	_add_cylinder(_arch_root, Vector3(0.0, 5.4, -4.6), 0.16, 2.4, _trim_mat)
	_add_cylinder(_arch_root, Vector3(0.0, 6.8, -4.6), 0.05, 1.6, _accent_mat)
	_add_cylinder(_arch_root, Vector3(4.95, 2.0, -3.5), 0.48, 3.4, _trim_mat)
	_add_cylinder(_arch_root, Vector3(4.95, 2.0, 3.5), 0.48, 3.4, _trim_mat)


func _build_procedural_props(rng: RandomNumberGenerator, _cfg: Dictionary) -> void:
	# Peça central entre NPC (z = +3.2) e Loja (z = -2.8), encostada a leste (x = 3.0)
	_spawn_centerpiece_console(Vector3(3.0, 0.0, 0.2))

	# Sockets seguros longe da passagem Entrada(-4.4,0) <-> Centro(-0.6,0) <-> NPC/Loja
	var sockets := [
		{"pos": Vector3(-2.6, 0.0, -5.6), "rot_y": 0.0},
		{"pos": Vector3(0.2, 0.0, -5.6), "rot_y": 0.0},
		{"pos": Vector3(-3.3, 0.0, -3.6), "rot_y": PI * 0.5},
		{"pos": Vector3(-3.2, 0.0, 3.6), "rot_y": PI * 0.5},
		{"pos": Vector3(-2.4, 0.0, 5.6), "rot_y": PI},
		{"pos": Vector3(0.3, 0.0, 5.6), "rot_y": PI},
	]

	var theme_bias := _get_theme_prop_pool()
	for i in sockets.size():
		var slot: Dictionary = sockets[i]
		var prop_type: int = theme_bias[(i + rng.randi_range(0, theme_bias.size() - 1)) % theme_bias.size()]
		var prop_root := Node3D.new()
		prop_root.name = "StationProp_%d" % i
		prop_root.position = slot["pos"]
		prop_root.rotation.y = float(slot["rot_y"])
		_props_root.add_child(prop_root)

		match prop_type:
			0:
				_build_specimen_vat(prop_root)
			1:
				_build_cargo_stack(prop_root, rng)
			2:
				_build_workbench_station(prop_root)
			3:
				_build_telemetry_rack(prop_root)
			4:
				_build_oxygen_cylinder_rack(prop_root)
			_:
				_build_crew_bench_and_locker(prop_root)


func _get_theme_prop_pool() -> Array[int]:
	match current_theme:
		StationTheme.BIOLUM_LAB:
			return [0, 3, 0, 2, 4, 3]
		StationTheme.INDUSTRIAL_REFINERY:
			return [1, 4, 2, 1, 3, 4]
		StationTheme.SUNKEN_SALVAGE:
			return [1, 2, 5, 1, 4, 2]
		StationTheme.THERMAL_FOUNDRY:
			return [4, 1, 3, 2, 4, 1]
	return [1, 2, 3, 4, 0, 5]


func _spawn_centerpiece_console(pos: Vector3) -> void:
	var console := StaticBody3D.new()
	console.name = "CenterpieceHoloTable"
	console.collision_layer = 1
	console.collision_mask = 0
	console.position = pos
	_props_root.add_child(console)

	_add_box_col(console, Vector3(0.0, 0.45, 0.0), Vector3(1.4, 0.9, 1.8), _hull_mat)
	_add_box(console, Vector3(0.0, 0.94, 0.0), Vector3(1.5, 0.08, 1.9), _trim_mat)
	_add_cylinder(console, Vector3(0.0, 1.28, 0.0), 0.34, 0.56, _glass_mat)
	_add_cylinder(console, Vector3(0.0, 1.28, 0.0), 0.14, 0.42, _accent_mat)


func _build_specimen_vat(root: Node3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	_add_cylinder_col(body, Vector3(0.0, 0.2, 0.0), 0.52, 0.4, _hull_mat)
	_add_cylinder(body, Vector3(0.0, 1.15, 0.0), 0.44, 1.5, _glass_mat)
	_add_cylinder(body, Vector3(0.0, 1.15, 0.0), 0.16, 1.1, _accent_mat)
	_add_cylinder(body, Vector3(0.0, 2.0, 0.0), 0.5, 0.24, _trim_mat)


func _build_cargo_stack(root: Node3D, rng: RandomNumberGenerator) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	_add_box_col(body, Vector3(-0.35, 0.4, 0.0), Vector3(0.85, 0.8, 0.85), _crate_mat)
	_add_box_col(body, Vector3(0.45, 0.35, 0.05), Vector3(0.7, 0.7, 0.7), _trim_mat)
	if rng.randf() > 0.25:
		_add_box(body, Vector3(-0.25, 1.05, 0.0), Vector3(0.55, 0.5, 0.55), _hull_mat)


func _build_workbench_station(root: Node3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	_add_box_col(body, Vector3(0.0, 0.45, 0.0), Vector3(1.5, 0.9, 0.72), _hull_mat)
	_add_box(body, Vector3(0.0, 0.92, 0.0), Vector3(1.58, 0.08, 0.78), _trim_mat)
	_add_box(body, Vector3(0.0, 1.45, -0.28), Vector3(1.4, 0.9, 0.08), _hull_mat)
	_add_box(body, Vector3(-0.35, 1.42, -0.22), Vector3(0.52, 0.36, 0.05), _accent_mat)


func _build_telemetry_rack(root: Node3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	_add_box_col(body, Vector3(0.0, 1.05, 0.0), Vector3(1.15, 2.1, 0.65), _hull_mat)
	for row_y in [0.55, 1.05, 1.55]:
		_add_box(body, Vector3(0.0, row_y, 0.34), Vector3(0.85, 0.16, 0.04), _accent_mat)


func _build_oxygen_cylinder_rack(root: Node3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	_add_box_col(body, Vector3(0.0, 0.12, 0.0), Vector3(1.3, 0.24, 0.55), _hull_mat)
	for cx in [-0.4, 0.0, 0.4]:
		_add_cylinder(body, Vector3(cx, 0.85, 0.0), 0.16, 1.25, _trim_mat)
		_add_cylinder(body, Vector3(cx, 1.52, 0.0), 0.07, 0.16, _accent_mat)


func _build_crew_bench_and_locker(root: Node3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	_add_box_col(body, Vector3(-0.35, 0.26, 0.12), Vector3(0.95, 0.48, 0.52), _trim_mat)
	_add_box_col(body, Vector3(0.48, 1.0, -0.05), Vector3(0.62, 2.0, 0.6), _hull_mat)


func _add_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)


func _add_cylinder(
	parent: Node3D,
	pos: Vector3,
	radius: float,
	height: float,
	mat: Material,
	rot_euler: Vector3 = Vector3.ZERO
) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 24
	cm.material = mat
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot_euler
	parent.add_child(mi)


func _add_box_col(parent: StaticBody3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = pos
	parent.add_child(col)
	_add_box(col, Vector3.ZERO, size, mat)


func _add_cylinder_col(parent: StaticBody3D, pos: Vector3, radius: float, height: float, mat: Material) -> void:
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	col.shape = shape
	col.position = pos
	parent.add_child(col)
	_add_cylinder(col, Vector3.ZERO, radius, height, mat)
