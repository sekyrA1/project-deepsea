@tool
class_name FeatureSpawnerScene
extends BiomeFeatureSpawner
## Instancia qualquer PackedScene (ou sorteia de uma lista de caminhos) conforme as regras do .tres!
## Ideal para adicionar novas criaturas, reliquias, estruturas custom (.tscn) ou armadilhas sem mexer em codigo.

@export var scene: PackedScene = null
@export var scene_paths: PackedStringArray = PackedStringArray()
@export var random_yaw: bool = true
@export var scale_enemy_hp_by_tier: bool = false
@export var clamp_below_ceiling_margin: float = 4.0


func pick_scene_path(rng: RandomNumberGenerator) -> String:
	if scene_paths.is_empty():
		return ""
	return scene_paths[rng.randi_range(0, scene_paths.size() - 1)]
