class_name SonarBeacon3D
extends Node3D
## Sinalizador de radar 3D reutilizável para POIs, Portais, Lojas, Bosses ou Perigos.

enum Category {
	ENEMY,
	LOOT,
	HAZARD,
	WAYPOINT,
	BOSS,
}

@export var category: Category = Category.WAYPOINT
@export var label: String = "Sinal"
@export var is_active: bool = true
@export var max_detect_distance: float = 0.0 # 0 = usa scan_range do SonarScanner3D


func _ready() -> void:
	add_to_group(&"sonar_beacons")
