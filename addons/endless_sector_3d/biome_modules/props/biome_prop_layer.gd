@tool
class_name BiomePropLayer
extends Resource
## Camada configuravel de scatter MultiMeshInstance3D em um .tres de bioma.
## Permite misturar rochas, corais, algas com shader de balanco, cristais, cogumelos ou qualquer Mesh custom!

enum MeshPreset {
	ROCK = 0,
	CORAL = 1,
	KELP = 2,
	CRYSTAL = 3,
	MUSHROOM = 4,
	CUSTOM_MESH = 5,
}

enum ColorSource {
	ROCK_BLEND = 0,
	BIO_ACCENT_BLEND = 1,
	BIO_LIGHTENED = 2,
	ACCENT_PURE = 3,
	CUSTOM_COLOR = 4,
}

@export var enabled: bool = true
@export var layer_name: String = "PropsLayer"
@export var mesh_preset: MeshPreset = MeshPreset.ROCK
@export var custom_mesh: Mesh = null
@export var use_kelp_sway_shader: bool = false

@export_group("Distribuicao")
@export var probability: float = 0.25
@export var max_slope: float = 0.95
@export var min_y: float = -9999.0
@export var max_y: float = 114.0
@export var ignore_slope_check: bool = false
@export var min_scale: float = 2.0
@export var max_scale: float = 5.5
@export var height_scale_range: Vector2 = Vector2(0.85, 1.75)
@export var tilt_radians: float = 0.22
@export var y_embed_factor: float = 0.0

@export_group("Material")
@export var roughness: float = 0.85
@export var metallic: float = 0.05
@export var emission_energy: float = 0.0
@export var color_source: ColorSource = ColorSource.ROCK_BLEND
@export var custom_color: Color = Color(0.8, 0.8, 0.8, 1.0)
