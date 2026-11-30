class_name SurfaceSosFlare3D
extends Node3D
## Sinalizador SOS de Ilha de Superficie Low-Poly:
## Marca ilhas emergentes no Arquipelago Nebuloso com coluna de fumaca e sinalizador vermelho ascendente.

var _flare_orb: MeshInstance3D = null
var _flare_light: OmniLight3D = null
var _beacon: SonarBeacon3D = null
var _time: float = 0.0


func _ready() -> void:
	add_to_group(&"surface_sos_flares")
	_build_visuals()


func _process(delta: float) -> void:
	_time += delta
	var cycle: float = fmod(_time * 0.35, 1.0)
	if _flare_orb != null:
		_flare_orb.position.y = 1.4 + cycle * 28.0
		_flare_orb.position.x = sin(_time * 2.2) * (0.4 + cycle * 1.6)
	if _flare_light != null:
		_flare_light.position.y = 2.2 + cycle * 26.0
		_flare_light.light_energy = (5.5 - cycle * 2.8) + sin(_time * 10.0) * 0.6


func _build_visuals() -> void:
	var metal_mat := StandardMaterial3D.new()
	metal_mat.albedo_color = Color(0.28, 0.18, 0.14, 1.0)
	metal_mat.roughness = 0.78

	var red_glow := StandardMaterial3D.new()
	red_glow.albedo_color = Color(1.0, 0.22, 0.14, 1.0)
	red_glow.emission_enabled = true
	red_glow.emission = Color(1.0, 0.22, 0.12, 1.0)
	red_glow.emission_energy_multiplier = 3.2

	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.albedo_color = Color(0.75, 0.34, 0.28, 0.45)
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.roughness = 0.95

	var base := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.35
	bm.bottom_radius = 0.95
	bm.height = 1.2
	bm.radial_segments = 6
	base.mesh = bm
	base.material_override = metal_mat
	base.position = Vector3(0.0, 0.6, 0.0)
	add_child(base)

	var smoke := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 2.1
	sm.bottom_radius = 0.35
	sm.height = 24.0
	sm.radial_segments = 6
	smoke.mesh = sm
	smoke.material_override = smoke_mat
	smoke.position = Vector3(0.0, 13.0, 0.0)
	add_child(smoke)

	_flare_orb = MeshInstance3D.new()
	var om := SphereMesh.new()
	om.radius = 0.48
	om.height = 0.95
	om.radial_segments = 6
	om.rings = 3
	_flare_orb.mesh = om
	_flare_orb.material_override = red_glow
	_flare_orb.position = Vector3(0.0, 2.0, 0.0)
	add_child(_flare_orb)

	_flare_light = OmniLight3D.new()
	_flare_light.position = Vector3(0.0, 3.0, 0.0)
	_flare_light.light_color = Color(1.0, 0.25, 0.14, 1.0)
	_flare_light.light_energy = 5.0
	_flare_light.omni_range = 65.0
	_flare_light.shadow_enabled = false
	_flare_light.distance_fade_enabled = true
	_flare_light.distance_fade_begin = 85.0
	_flare_light.distance_fade_length = 25.0
	add_child(_flare_light)

	_beacon = SonarBeacon3D.new()
	_beacon.name = "SosSonarBeacon"
	_beacon.category = SonarBeacon3D.Category.WAYPOINT
	_beacon.label = "Sinal SOS de Superfície"
	_beacon.is_active = true
	add_child(_beacon)
