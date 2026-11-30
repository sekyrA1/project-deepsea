class_name BioInteractiveObject3D
extends StaticBody3D
## Objetos biologicos interagiveis nos biomas (Low-Poly Suspense Arcade):
## - OXYGEN_VENT_POD: Bolsa coralina que recarrega O2 (+55) e HP (+15) em EVA (recarga em 12s)
## - LUMINOUS_SPORE_BULB: Bulbo bioluminescente que acende um clarão de 45s e solta loot
## - ACID_GLAND_SAC: Glandula volatil (risco/recompensa: libera Ambar Biotoxico + nuvem de recuo)

enum BioType {
	OXYGEN_VENT_POD = 0,
	LUMINOUS_SPORE_BULB = 1,
	ACID_GLAND_SAC = 2,
}

const SCENE_BIO_AMBER: String = "res://game/submarine_coop/items/item_bio_amber.tscn"
const SCENE_SCRAP_PEARL: String = "res://game/submarine_coop/items/item_scrap_pearl.tscn"

@export var bio_type: BioType = BioType.OXYGEN_VENT_POD
@export var accent_color: Color = Color(0.24, 0.96, 0.88, 1.0)

var is_ready_to_use: bool = true
var _cooldown_remaining: float = 0.0
var _flare_remaining: float = 0.0
var _interactable: Interactable3D = null
var _bulb_mesh: MeshInstance3D = null
var _glow_light: OmniLight3D = null
var _sfx: SpatialSoundEmitter3D = null
var _time: float = 0.0

static var _shared_base_mat: StandardMaterial3D = null
static var _shared_base_mesh: CylinderMesh = null
static var _shared_bulb_mesh: SphereMesh = null
static var _shared_col_shape: SphereShape3D = null
static var _shared_inter_shape: SphereShape3D = null
static var _shared_bulb_mats: Dictionary = {}


func _ready() -> void:
	add_to_group(&"bio_interactables")
	collision_layer = 1
	collision_mask = 0
	_build_visuals_and_interaction()


func _process(delta: float) -> void:
	_time += delta
	if _cooldown_remaining > 0.0:
		_cooldown_remaining = maxf(0.0, _cooldown_remaining - delta)
		if _cooldown_remaining <= 0.0 and bio_type == BioType.OXYGEN_VENT_POD:
			is_ready_to_use = true
			_apply_state_visuals()

	if _flare_remaining > 0.0:
		_flare_remaining = maxf(0.0, _flare_remaining - delta)
		if _glow_light != null:
			if _flare_remaining > 0.0:
				_glow_light.visible = true
				_glow_light.light_energy = 6.5
				_glow_light.omni_range = 42.0
			else:
				_glow_light.visible = false

	if _bulb_mesh != null and is_ready_to_use:
		var pulse: float = 1.0 + sin(_time * 3.0) * 0.06
		_bulb_mesh.scale = Vector3(pulse, 1.0 / sqrt(pulse), pulse)


func _on_interacted(interactor: Node) -> void:
	if not is_ready_to_use:
		return

	match bio_type:
		BioType.OXYGEN_VENT_POD:
			is_ready_to_use = false
			_cooldown_remaining = 12.0
			_refill_interactor_oxygen(interactor)
		BioType.LUMINOUS_SPORE_BULB:
			is_ready_to_use = false
			_flare_remaining = 45.0
			if _glow_light == null:
				_glow_light = OmniLight3D.new()
				_glow_light.position = Vector3(0.0, 1.4, 0.0)
				_glow_light.light_color = Color(1.0, 0.68, 0.22, 1.0)
				_glow_light.shadow_enabled = false
				_glow_light.distance_fade_enabled = true
				_glow_light.distance_fade_begin = 46.0
				_glow_light.distance_fade_length = 16.0
				add_child(_glow_light)
			_glow_light.visible = true
			_glow_light.light_energy = 6.5
			_glow_light.omni_range = 42.0
			if _is_authoritative():
				_spawn_bio_drop(SCENE_SCRAP_PEARL)
		BioType.ACID_GLAND_SAC:
			is_ready_to_use = false
			if _is_authoritative():
				_spawn_bio_drop(SCENE_BIO_AMBER)
			if interactor != null:
				if interactor.has_method(&"take_damage"):
					interactor.call(&"take_damage", 10.0, "Estouro de Glândula Ácida")
				if interactor.has_method(&"apply_external_jolt"):
					interactor.call(&"apply_external_jolt", Vector3.UP * 5.0, 0.35)

	if _sfx != null:
		_sfx.play_sfx()
	_apply_state_visuals()


func _refill_interactor_oxygen(interactor: Node) -> void:
	if interactor == null:
		return
	var vitals: PlayerVitals3D = null
	if interactor is PlayerVitals3D:
		vitals = interactor as PlayerVitals3D
	elif "vitals" in interactor and interactor.get("vitals") is PlayerVitals3D:
		vitals = interactor.get("vitals") as PlayerVitals3D
	else:
		vitals = interactor.find_child("PlayerVitals3D", true, false) as PlayerVitals3D
	if vitals != null:
		vitals.current_oxygen = minf(vitals.max_oxygen, vitals.current_oxygen + 55.0)
		vitals.heal(15.0)
		vitals.oxygen_changed.emit(vitals.current_oxygen, vitals.max_oxygen, vitals.get_oxygen_ratio())


func _spawn_bio_drop(scene_path: String) -> void:
	if not ResourceLoader.exists(scene_path):
		return
	var ps: PackedScene = load(scene_path) as PackedScene
	if ps == null:
		return
	var inst := ps.instantiate() as Node3D
	if inst == null:
		return
	inst.set_meta(&"_dynamic_sync", true)
	var parent_t: Node = get_tree().current_scene if get_tree() != null else null
	if parent_t == null:
		parent_t = get_parent()
	if parent_t != null:
		parent_t.add_child(inst)
		inst.global_position = global_position + Vector3(0.0, 1.4, 0.0)
		if inst is RigidBody3D:
			(inst as RigidBody3D).apply_central_impulse(Vector3(0.4, 1.8, 0.2))


func _apply_state_visuals() -> void:
	if _interactable != null:
		_interactable.is_enabled = is_ready_to_use
	if _bulb_mesh != null:
		_bulb_mesh.scale = Vector3.ONE if is_ready_to_use else Vector3(0.62, 0.45, 0.62)
	if _glow_light != null and _flare_remaining <= 0.0:
		_glow_light.visible = false


func _build_visuals_and_interaction() -> void:
	var prompt: String = "[E] Extrair Oxigênio Coralino (+O2)"
	var col_light: Color = accent_color
	match bio_type:
		BioType.OXYGEN_VENT_POD:
			prompt = "[E] Respirar Bolsa de Oxigênio (+O2 / +HP)"
			col_light = Color(0.22, 0.96, 0.88, 1.0)
		BioType.LUMINOUS_SPORE_BULB:
			prompt = "[E] Estourar Bulbo Luminoso (Clarão + Loot)"
			col_light = Color(1.0, 0.68, 0.22, 1.0)
		BioType.ACID_GLAND_SAC:
			prompt = "[E] Colher Glândula Ácida (Âmbar / Risco)"
			col_light = Color(0.55, 1.0, 0.16, 1.0)

	if _shared_base_mat == null:
		_shared_base_mat = StandardMaterial3D.new()
		_shared_base_mat.albedo_color = Color(0.14, 0.18, 0.18, 1.0)
		_shared_base_mat.roughness = 0.90
		_shared_col_shape = SphereShape3D.new()
		_shared_col_shape.radius = 0.85
		_shared_inter_shape = SphereShape3D.new()
		_shared_inter_shape.radius = 1.55
		_shared_base_mesh = CylinderMesh.new()
		_shared_base_mesh.top_radius = 0.72
		_shared_base_mesh.bottom_radius = 1.05
		_shared_base_mesh.height = 0.75
		_shared_base_mesh.radial_segments = 6
		_shared_bulb_mesh = SphereMesh.new()
		_shared_bulb_mesh.radius = 0.72
		_shared_bulb_mesh.height = 1.3
		_shared_bulb_mesh.radial_segments = 6
		_shared_bulb_mesh.rings = 3

	var bkey: int = int(bio_type)
	var bulb_mat: StandardMaterial3D = _shared_bulb_mats.get(bkey, null) as StandardMaterial3D
	if bulb_mat == null:
		bulb_mat = StandardMaterial3D.new()
		bulb_mat.albedo_color = col_light
		bulb_mat.roughness = 0.38
		bulb_mat.emission_enabled = true
		bulb_mat.emission = col_light
		bulb_mat.emission_energy_multiplier = 2.2
		_shared_bulb_mats[bkey] = bulb_mat

	var col := CollisionShape3D.new()
	col.shape = _shared_col_shape
	col.position = Vector3(0.0, 0.85, 0.0)
	add_child(col)

	var base_mi := MeshInstance3D.new()
	base_mi.mesh = _shared_base_mesh
	base_mi.material_override = _shared_base_mat
	base_mi.position = Vector3(0.0, 0.38, 0.0)
	add_child(base_mi)

	_bulb_mesh = MeshInstance3D.new()
	_bulb_mesh.mesh = _shared_bulb_mesh
	_bulb_mesh.material_override = bulb_mat
	_bulb_mesh.position = Vector3(0.0, 1.15, 0.0)
	add_child(_bulb_mesh)

	_interactable = Interactable3D.new()
	_interactable.name = "BioInteractable"
	_interactable.collision_layer = 16
	_interactable.collision_mask = 0
	_interactable.action_prompt = prompt
	_interactable.hold_duration = 0.45
	var icol := CollisionShape3D.new()
	icol.shape = _shared_inter_shape
	icol.position = Vector3(0.0, 1.1, 0.0)
	_interactable.add_child(icol)
	add_child(_interactable)
	_interactable.interaction_completed.connect(_on_interacted)

	_sfx = SpatialSoundEmitter3D.new()
	_sfx.name = "BioPopSound"
	_sfx.preset_id = &"creature_pop"
	_sfx.base_volume_db = 0.0
	_sfx.max_distance = 22.0
	add_child(_sfx)


func _is_authoritative() -> bool:
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()
