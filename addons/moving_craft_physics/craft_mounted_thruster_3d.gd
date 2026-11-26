class_name CraftMountedThruster3D
extends Node3D
## Propulsor físico modular montado em uma face externa do casco (GridHullCell3D).
## Puramente visual (sem CollisionShape3D próprio para não interferir nos colisores do casco);
## a posição e direção do empuxo alimentam força linear e torque físico real no CraftThruster3D.

const MAT_HULL_PATH := "res://assets/materials/mat_hull_metal.tres"
const MAT_RIB_PATH := "res://assets/materials/mat_rib_hazard.tres"
const MAT_BUBBLE_VFX_PATH := "res://assets/vfx/materials/mat_vfx_bubble.tres"

var grid_coord: Vector3i = Vector3i.ZERO
var face_bit: int = CraftGridRules.NeighborBit.POS_Z
var orientation_mode: int = 0 # 0 = perpendicular à face (-outward), 1 = longitudinal avante/ré (0,0,-1)
var cell_rotation_steps_y: int = 0
var current_activation: float = 0.0

var _visual_built: bool = false
var _pod_pivot: Node3D = null
var _propeller_hub: Node3D = null
var _status_light_mat: StandardMaterial3D = null
var _cavitation_particles: GPUParticles3D = null


func _ready() -> void:
	_ensure_visuals()
	_apply_mount_transform()


func _process(delta: float) -> void:
	if _propeller_hub != null:
		var base_idle := 1.2
		var spin_speed := base_idle + current_activation * 26.0
		_propeller_hub.rotate_z(spin_speed * delta)
	if _status_light_mat != null:
		var mag := clampf(absf(current_activation), 0.0, 1.0)
		var col := Color(0.92, 0.56, 0.16) if current_activation >= -0.05 else Color(0.95, 0.28, 0.12)
		_status_light_mat.emission = col
		_status_light_mat.emission_energy_multiplier = 0.25 + mag * 0.95
	if _cavitation_particles != null:
		var mag := absf(current_activation)
		_cavitation_particles.emitting = mag > 0.05
		_cavitation_particles.amount_ratio = clampf(mag, 0.15, 1.0) if mag > 0.05 else 0.0


func configure_mount(
	coord: Vector3i,
	p_face_bit: int,
	p_orientation_mode: int,
	p_cell_rot_steps_y: int = 0
) -> void:
	grid_coord = coord
	face_bit = p_face_bit
	orientation_mode = posmod(p_orientation_mode, 2)
	cell_rotation_steps_y = posmod(p_cell_rot_steps_y, 4)
	_ensure_visuals()
	_apply_mount_transform()


func get_local_thrust_direction() -> Vector3:
	if orientation_mode == 1 and face_bit != CraftGridRules.NeighborBit.POS_Z and face_bit != CraftGridRules.NeighborBit.NEG_Z:
		return Vector3(0.0, 0.0, -1.0)
	return -outward_normal_from_face_bit(face_bit)


func get_local_force_point(cell_local_origin: Vector3, cell_size: Vector3) -> Vector3:
	var n := outward_normal_from_face_bit(face_bit)
	var center := cell_local_origin + Vector3(0.0, cell_size.y * 0.5, 0.0)
	return center + Vector3(n.x * cell_size.x * 0.5, n.y * cell_size.y * 0.5, n.z * cell_size.z * 0.5)


static func outward_normal_from_face_bit(bit: int) -> Vector3:
	match bit:
		CraftGridRules.NeighborBit.POS_X:
			return Vector3(1.0, 0.0, 0.0)
		CraftGridRules.NeighborBit.NEG_X:
			return Vector3(-1.0, 0.0, 0.0)
		CraftGridRules.NeighborBit.POS_Y:
			return Vector3(0.0, 1.0, 0.0)
		CraftGridRules.NeighborBit.NEG_Y:
			return Vector3(0.0, -1.0, 0.0)
		CraftGridRules.NeighborBit.POS_Z:
			return Vector3(0.0, 0.0, 1.0)
		CraftGridRules.NeighborBit.NEG_Z:
			return Vector3(0.0, 0.0, -1.0)
	return Vector3(0.0, 0.0, 1.0)


func _apply_mount_transform() -> void:
	var local_bit := CraftGridRules.rotate_face_bit_y(face_bit, -cell_rotation_steps_y)
	var local_n := outward_normal_from_face_bit(local_bit)
	# Posição no centro do painel externo dentro da célula (2.0 x 2.5 x 2.0)
	position = Vector3(
		local_n.x * 1.0,
		1.25 + local_n.y * 1.25,
		local_n.z * 1.0
	)
	var up_ref := Vector3.UP if absf(local_n.y) < 0.9 else Vector3.FORWARD
	look_at_from_position(position, position + local_n, up_ref)

	if _pod_pivot != null:
		if orientation_mode == 1 and face_bit != CraftGridRules.NeighborBit.POS_Z and face_bit != CraftGridRules.NeighborBit.NEG_Z:
			# Alinha o bocal/hélice ao longo do eixo longitudinal do submarino (-Z em craft space)
			var thrust_world_local := get_local_thrust_direction()
			var cell_rot := Basis(Vector3.UP, -float(cell_rotation_steps_y) * PI * 0.5)
			var thrust_in_cell := cell_rot * thrust_world_local
			var thrust_in_mount := (transform.basis.inverse() * thrust_in_cell).normalized()
			if thrust_in_mount.length_squared() > 0.001:
				var pod_up := Vector3.FORWARD if absf(thrust_in_mount.z) > 0.9 else Vector3.BACK
				if absf(thrust_in_mount.dot(pod_up)) > 0.92:
					pod_up = Vector3.UP
				_pod_pivot.position = Vector3(0.0, 0.0, -0.34)
				_pod_pivot.basis = Basis.looking_at(thrust_in_mount, pod_up)
		else:
			_pod_pivot.position = Vector3.ZERO
			_pod_pivot.basis = Basis.IDENTITY


func _ensure_visuals() -> void:
	if _visual_built:
		return
	_visual_built = true

	var mat_hull: Material = load(MAT_HULL_PATH) as Material if ResourceLoader.exists(MAT_HULL_PATH) else null
	var mat_rib: Material = load(MAT_RIB_PATH) as Material if ResourceLoader.exists(MAT_RIB_PATH) else null

	# Flange interna na parede/piso/teto (visível de dentro para identificar e remover com a chave)
	var inner_flange := MeshInstance3D.new()
	var flange_mesh := CylinderMesh.new()
	flange_mesh.top_radius = 0.24
	flange_mesh.bottom_radius = 0.28
	flange_mesh.height = 0.10
	flange_mesh.radial_segments = 28
	inner_flange.mesh = flange_mesh
	inner_flange.material_override = mat_rib
	inner_flange.rotation_degrees.x = 90.0
	inner_flange.position = Vector3(0.0, 0.0, 0.05)
	add_child(inner_flange)

	_status_light_mat = StandardMaterial3D.new()
	_status_light_mat.albedo_color = Color(0.92, 0.56, 0.16)
	_status_light_mat.emission_enabled = true
	_status_light_mat.emission = Color(0.92, 0.56, 0.16)
	_status_light_mat.emission_energy_multiplier = 0.35

	var inner_led := MeshInstance3D.new()
	var led_mesh := CylinderMesh.new()
	led_mesh.top_radius = 0.11
	led_mesh.bottom_radius = 0.11
	led_mesh.height = 0.04
	led_mesh.radial_segments = 24
	inner_led.mesh = led_mesh
	inner_led.material_override = _status_light_mat
	inner_led.rotation_degrees.x = 90.0
	inner_led.position = Vector3(0.0, 0.0, 0.095)
	add_child(inner_led)

	# Haste de montagem externa
	var strut := MeshInstance3D.new()
	var strut_mesh := CylinderMesh.new()
	strut_mesh.top_radius = 0.11
	strut_mesh.bottom_radius = 0.14
	strut_mesh.height = 0.36
	strut_mesh.radial_segments = 24
	strut.mesh = strut_mesh
	strut.material_override = mat_hull
	strut.rotation_degrees.x = 90.0
	strut.position = Vector3(0.0, 0.0, -0.18)
	add_child(strut)

	# Pivot do pod propulsor (-Z do mount aponta para fora do casco)
	_pod_pivot = Node3D.new()
	_pod_pivot.name = "PodPivot"
	add_child(_pod_pivot)

	var core := MeshInstance3D.new()
	var core_mesh := CylinderMesh.new()
	core_mesh.top_radius = 0.16
	core_mesh.bottom_radius = 0.19
	core_mesh.height = 0.42
	core_mesh.radial_segments = 28
	core.mesh = core_mesh
	core.material_override = mat_hull
	core.rotation_degrees.x = 90.0
	core.position = Vector3(0.0, 0.0, -0.28)
	_pod_pivot.add_child(core)

	var shroud := MeshInstance3D.new()
	var shroud_mesh := TorusMesh.new()
	shroud_mesh.inner_radius = 0.31
	shroud_mesh.outer_radius = 0.38
	shroud_mesh.rings = 32
	shroud_mesh.ring_segments = 14
	shroud.mesh = shroud_mesh
	shroud.material_override = mat_rib
	shroud.rotation_degrees.x = 90.0
	shroud.position = Vector3(0.0, 0.0, -0.46)
	_pod_pivot.add_child(shroud)

	_propeller_hub = Node3D.new()
	_propeller_hub.name = "PropellerHub"
	_propeller_hub.position = Vector3(0.0, 0.0, -0.46)
	_pod_pivot.add_child(_propeller_hub)

	var spinner := MeshInstance3D.new()
	var spin_mesh := SphereMesh.new()
	spin_mesh.radius = 0.10
	spin_mesh.height = 0.20
	spin_mesh.radial_segments = 24
	spin_mesh.rings = 12
	spinner.mesh = spin_mesh
	spinner.material_override = mat_rib
	_propeller_hub.add_child(spinner)

	var blade_mesh := BoxMesh.new()
	blade_mesh.size = Vector3(0.11, 0.28, 0.028)
	for i in range(3):
		var blade_holder := Node3D.new()
		blade_holder.rotation_degrees.z = float(i) * 120.0
		var blade := MeshInstance3D.new()
		blade.mesh = blade_mesh
		blade.material_override = mat_hull
		blade.position = Vector3(0.0, 0.16, 0.0)
		blade.rotation_degrees.y = 26.0
		blade_holder.add_child(blade)
		_propeller_hub.add_child(blade_holder)

	_cavitation_particles = GPUParticles3D.new()
	_cavitation_particles.name = "CavitationParticles"
	_cavitation_particles.position = Vector3(0.0, 0.0, -0.58)
	_cavitation_particles.emitting = false
	_cavitation_particles.amount = 36
	_cavitation_particles.lifetime = 0.72
	var cav_mat := ParticleProcessMaterial.new()
	cav_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	cav_mat.emission_ring_axis = Vector3(0.0, 0.0, 1.0)
	cav_mat.emission_ring_height = 0.06
	cav_mat.emission_ring_radius = 0.24
	cav_mat.emission_ring_inner_radius = 0.06
	cav_mat.direction = Vector3(0.0, 0.0, -1.0)
	cav_mat.spread = 22.0
	cav_mat.initial_velocity_min = 2.4
	cav_mat.initial_velocity_max = 5.2
	cav_mat.gravity = Vector3(0.0, 0.95, 0.0)
	cav_mat.damping_min = 1.8
	cav_mat.damping_max = 3.0
	cav_mat.scale_min = 0.12
	cav_mat.scale_max = 0.26
	var cav_grad := Gradient.new()
	cav_grad.offsets = PackedFloat32Array([0.0, 0.18, 0.75, 1.0])
	cav_grad.colors = PackedColorArray([
		Color(0.75, 0.95, 1.0, 0.0),
		Color(0.72, 0.94, 1.0, 0.68),
		Color(0.58, 0.86, 0.94, 0.35),
		Color(0.50, 0.78, 0.88, 0.0),
	])
	var cav_gtex := GradientTexture1D.new()
	cav_gtex.gradient = cav_grad
	cav_mat.color_ramp = cav_gtex
	_cavitation_particles.process_material = cav_mat
	var cav_quad := QuadMesh.new()
	cav_quad.size = Vector2(0.32, 0.32)
	if ResourceLoader.exists(MAT_BUBBLE_VFX_PATH):
		cav_quad.material = load(MAT_BUBBLE_VFX_PATH) as Material
	_cavitation_particles.draw_pass_1 = cav_quad
	_pod_pivot.add_child(_cavitation_particles)
