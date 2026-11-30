@tool
class_name FeatureSpawnerBuiltin
extends BiomeFeatureSpawner
## Dispara geradores procedurais nativos do Project Delta (ecologia viva, estruturas interativas e landmarks tematicos)
## de forma 100% declarativa dentro do .tres do bioma!

enum BuiltinKind {
	# Ecologia & Estruturas Interativas
	FISH_SCHOOL = 0,
	PASSIVE_MANTA = 1,
	THERMAL_GEYSER = 2,
	CRYO_GEYSER = 3,
	SURFACE_SOS_FLARE = 4,
	ANCIENT_BEACON = 5,
	HULL_VAULT = 6,
	VOID_PILLAR = 7,
	CARNIVOROUS_PLANT = 8,
	BIO_INTERACTABLE = 9,
	MIMIC_CHEST = 10,
	RARE_RELIC_SHRINE = 11,
	HIDDEN_CHEST = 12,
	# Landmarks Tematicos de Bioma
	LANDMARK_BUOY = 20,
	LANDMARK_LIGHTHOUSE_OR_BUOY = 21,
	LANDMARK_WRECK_RIBS = 22,
	LANDMARK_HANGING_ICEBERGS = 23,
	LANDMARK_GIANT_MUSHROOM = 24,
	LANDMARK_ELECTRO_PYLON = 25,
	LANDMARK_THERMAL_VENT = 26,
	LANDMARK_BONE_RIBS = 27,
	LANDMARK_VOID_MONOLITHS = 28,
	LANDMARK_CRYSTAL_BEACON = 29,
}

@export var builtin_kind: BuiltinKind = BuiltinKind.FISH_SCHOOL
@export var bio_primary_type: int = 0 # 0=O2, 1=SporeBulb, 2=AcidGland
@export var bio_secondary_type: int = 1
@export var guaranteed_shrine_excalibur_cell: Vector2i = Vector2i(1, -2)
@export var surface_sample_retries: int = 6
