@tool
class_name AbyssalBiomeRegistry
extends Resource
## Registro explicito (.tres) de todos os biomas ativos no mundo infinito.
## Para adicionar um novo bioma: crie um novo AbyssalBiomeDefinition (.tres) e adicione-o a este array!

@export var starter_biome: AbyssalBiomeDefinition = null
@export var starter_safe_radius: float = 320.0
@export var biomes: Array[AbyssalBiomeDefinition] = []


func get_active_biomes() -> Array[AbyssalBiomeDefinition]:
	var out: Array[AbyssalBiomeDefinition] = []
	for b in biomes:
		if b != null:
			out.append(b)
	return out


func pick_biome_for_distance(dist_origin: float, rng: RandomNumberGenerator) -> AbyssalBiomeDefinition:
	var active: Array[AbyssalBiomeDefinition] = get_active_biomes()
	if active.is_empty():
		return starter_biome
	if dist_origin < starter_safe_radius:
		return starter_biome if starter_biome != null else active[0]

	var eligible: Array[AbyssalBiomeDefinition] = []
	var weights: PackedFloat32Array = PackedFloat32Array()
	var total_weight: float = 0.0

	for b in active:
		if dist_origin < b.min_distance_from_bunker:
			continue
		if b.max_distance_from_bunker > 0.0 and dist_origin > b.max_distance_from_bunker:
			continue
		var w: float = maxf(0.01, b.spawn_weight)
		# Biomas profundos ganham peso maior em grandes distancias para escalar suspense/recompensa
		if dist_origin >= 1800.0 and b.danger_tier_base >= 3:
			w *= 1.8
		eligible.append(b)
		weights.append(w)
		total_weight += w

	if eligible.is_empty():
		return active[rng.randi_range(0, active.size() - 1)]

	var roll: float = rng.randf() * total_weight
	var acc: float = 0.0
	for i: int in range(eligible.size()):
		acc += weights[i]
		if roll <= acc:
			return eligible[i]
	return eligible[eligible.size() - 1]
