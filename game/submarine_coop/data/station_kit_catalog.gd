class_name StationKitCatalog
extends RefCounted
## Catálogo central de estações industriais alocáveis e realocáveis do submarino.

const STATION_KIT_SCENE_PATH := "res://game/submarine_coop/items/item_station_kit.tscn"

const ENTRIES := {
	"res://game/submarine_coop/stations/station_bilge_pump.tscn": {
		"name": "Bombeador Manual",
		"kit_name": "Kit: Bombeador",
		"accent": Color(0.22, 0.78, 0.96, 1.0),
		"allowed_sockets": [&"SocketWallLeft", &"SocketWallRight", &"SocketFloorCenter"],
		"ghost_size": Vector3(0.75, 1.15, 0.75),
	},
	"res://game/submarine_coop/stations/station_helm_console.tscn": {
		"name": "Console de Leme",
		"kit_name": "Kit: Leme",
		"accent": Color(0.95, 0.74, 0.22, 1.0),
		"allowed_sockets": [&"SocketFloorCenter"],
		"ghost_size": Vector3(0.95, 1.25, 0.85),
	},
	"res://game/submarine_coop/stations/station_furnace.tscn": {
		"name": "Fornalha a Vapor",
		"kit_name": "Kit: Fornalha",
		"accent": Color(1.0, 0.42, 0.18, 1.0),
		"allowed_sockets": [&"SocketFloorCenter"],
		"ghost_size": Vector3(1.05, 1.45, 0.95),
	},
	"res://game/submarine_coop/stations/station_coal_bin.tscn": {
		"name": "Caixa de Carvão",
		"kit_name": "Kit: Caixa de Carvão",
		"accent": Color(0.45, 0.48, 0.54, 1.0),
		"allowed_sockets": [&"SocketWallLeft", &"SocketWallRight", &"SocketFloorCenter"],
		"ghost_size": Vector3(0.75, 0.85, 0.75),
	},
	"res://game/submarine_coop/stations/station_tool_rack.tscn": {
		"name": "Prateleira de Ferramentas",
		"kit_name": "Kit: Prateleira Ferramentas",
		"accent": Color(0.28, 0.88, 0.62, 1.0),
		"allowed_sockets": [&"SocketWallLeft", &"SocketWallRight"],
		"ghost_size": Vector3(0.65, 1.25, 0.85),
	},
	"res://game/submarine_coop/stations/station_weapon_rack.tscn": {
		"name": "Prateleira de Armas",
		"kit_name": "Kit: Prateleira Armas",
		"accent": Color(0.86, 0.34, 0.34, 1.0),
		"allowed_sockets": [&"SocketFloorCenter", &"SocketWallLeft", &"SocketWallRight"],
		"ghost_size": Vector3(0.85, 1.25, 0.75),
	},
	"res://game/submarine_coop/stations/station_hull_rack.tscn": {
		"name": "Prateleira de Casco",
		"kit_name": "Kit: Prateleira Casco",
		"accent": Color(0.88, 0.66, 0.24, 1.0),
		"allowed_sockets": [&"SocketWallLeft", &"SocketWallRight"],
		"ghost_size": Vector3(0.65, 1.25, 0.85),
	},
	"res://game/submarine_coop/stations/station_periscope.tscn": {
		"name": "Periscópio",
		"kit_name": "Kit: Periscópio",
		"accent": Color(0.32, 0.92, 0.88, 1.0),
		"allowed_sockets": [&"SocketFloorCenter"],
		"ghost_size": Vector3(0.75, 1.75, 0.75),
	},
}


static func is_relocatable(station_scene_path: String) -> bool:
	return ENTRIES.has(station_scene_path)


static func get_entry(station_scene_path: String) -> Dictionary:
	return ENTRIES.get(station_scene_path, {})


static func get_display_name(station_scene_path: String) -> String:
	var e: Dictionary = ENTRIES.get(station_scene_path, {})
	if e.is_empty():
		return station_scene_path.get_file().get_basename()
	return str(e.get("name", "Estação"))


static func is_socket_compatible(station_scene_path: String, socket_name: StringName) -> bool:
	var e: Dictionary = ENTRIES.get(station_scene_path, {})
	if e.is_empty():
		return false
	var allowed: Array = e.get("allowed_sockets", [])
	return socket_name in allowed


static func get_ghost_size(station_scene_path: String) -> Vector3:
	var e: Dictionary = ENTRIES.get(station_scene_path, {})
	return e.get("ghost_size", Vector3(0.8, 1.2, 0.8))


static func spawn_station_kit_item(parent: Node, world_pos: Vector3, station_scene_path: String) -> Node3D:
	if parent == null or not ResourceLoader.exists(STATION_KIT_SCENE_PATH):
		return null
	var kit_scene := load(STATION_KIT_SCENE_PATH) as PackedScene
	if kit_scene == null:
		return null
	var inst := kit_scene.instantiate() as Node3D
	if inst == null:
		return null
	inst.set(&"station_scene_path", station_scene_path)
	parent.add_child(inst)
	inst.global_position = world_pos
	if inst.has_method(&"configure_for_station"):
		inst.call(&"configure_for_station", station_scene_path)
	return inst
