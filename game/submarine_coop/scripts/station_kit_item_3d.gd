class_name StationKitItem3D
extends RigidBody3D
## Item físico portátil que representa uma estação industrial desmontada/alocável.

const CatalogScript := preload("res://game/submarine_coop/data/station_kit_catalog.gd")

@export var station_scene_path: String = "res://game/submarine_coop/stations/station_bilge_pump.tscn"

@onready var _grabbable: Grabbable3D = $Grabbable3D
@onready var _accent_band: MeshInstance3D = $AccentBand


func _ready() -> void:
	configure_for_station(station_scene_path)


func configure_for_station(scene_path: String) -> void:
	station_scene_path = scene_path
	set_meta(&"station_scene_path", scene_path)

	var entry: Dictionary = CatalogScript.get_entry(scene_path)
	var kit_label: String = str(entry.get("kit_name", "Kit de Estação"))
	var accent: Color = entry.get("accent", Color(0.25, 0.88, 1.0, 1.0))

	if _grabbable != null:
		var def := ItemDefinition.new()
		def.item_id = StringName("station_kit_" + scene_path.get_file().get_basename())
		def.display_name = kit_label
		def.tags = [&"station_kit", &"heavy"]
		def.throw_impulse = 4.5
		_grabbable.definition = def
		_grabbable.set_meta(&"station_scene_path", scene_path)

	if _accent_band != null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = accent
		mat.emission_enabled = true
		mat.emission = accent
		mat.emission_energy_multiplier = 0.65
		_accent_band.material_override = mat
