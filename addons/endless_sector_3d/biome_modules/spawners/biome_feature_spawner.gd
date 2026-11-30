@tool
class_name BiomeFeatureSpawner
extends Resource
## Classe base para regras declarativas de spawn em chunks LOD0 (landmarks, ecologia, estruturas, inimigos, loot).
## Integrada ao sistema de fila diferida por frame e aos filtros de playtest (disable_enemies / disable_hazards).

enum SpawnCategory {
	LANDMARK = 0,
	PEACEFUL_ECOLOGY = 1,
	STRUCTURE = 2,
	ENEMY = 3,
	HAZARD = 4,
	LOOT = 5,
}

@export var enabled: bool = true
@export var spawner_name: String = "Feature"
@export var category: SpawnCategory = SpawnCategory.STRUCTURE
@export_range(0.0, 1.0, 0.01) var spawn_chance: float = 0.40
@export var min_count: int = 1
@export var max_count: int = 1
@export var min_y: float = -9999.0
@export var max_y: float = 117.0
@export var height_offset_range: Vector2 = Vector2(0.0, 0.0)
@export var stamp_margin: float = 12.0
@export var scatter_radius_ratio: float = 0.78
@export var guaranteed_cells: Array[Vector2i] = []


func is_allowed_in_mode(disable_enemies: bool, disable_hazards: bool) -> bool:
	if not enabled:
		return false
	if disable_enemies and category == SpawnCategory.ENEMY:
		return false
	if disable_hazards and category == SpawnCategory.HAZARD:
		return false
	return true


func is_guaranteed_cell(cell_xz: Vector2i) -> bool:
	return guaranteed_cells.has(cell_xz)
