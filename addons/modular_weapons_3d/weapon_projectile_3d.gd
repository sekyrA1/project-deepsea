class_name WeaponProjectile3D
extends RigidBody3D
## Projétil físico modular disparado por ModularWeapon3D.
## Suporta trajetória reta ou com gravidade reduzida, impacto único com WeaponHitUtils,
## partículas de acerto, áudio espacial opcional e permanência temporária no cenário (ex: cenoura-isca / grampo).

signal impacted(hit_body: Node, hit_pos: Vector3, result: Dictionary)

@export var lifetime_sec: float = 4.5
@export var post_hit_linger_sec: float = 0.08 # > 0 mantém o projétil preso brevemente (ex: isca/grampo)
@export var stick_on_impact: bool = false
@export var impact_particles: GPUParticles3D
@export var impact_sound: SpatialSoundEmitter3D

var weapon_definition: WeaponDefinition
var attacker: Node3D
var shot_direction: Vector3 = Vector3.FORWARD

var _has_impacted: bool = false
var _life_remaining: float = 4.5


func _ready() -> void:
	add_to_group(&"weapon_projectiles")
	collision_layer = 0 # Evita que projéteis colidam entre si no mesmo disparo ou em grampos presos
	contact_monitor = true
	max_contacts_reported = 4
	continuous_cd = true
	body_entered.connect(_on_body_entered)


func setup(weapon_def: WeaponDefinition, p_attacker: Node3D, p_shooter_body: Node3D, dir: Vector3) -> void:
	weapon_definition = weapon_def
	attacker = p_attacker
	shot_direction = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	_life_remaining = lifetime_sec

	if attacker is PhysicsBody3D:
		add_collision_exception_with(attacker)
	if p_shooter_body is PhysicsBody3D:
		add_collision_exception_with(p_shooter_body)

	if weapon_def != null:
		gravity_scale = weapon_def.projectile_gravity_scale
		linear_velocity = shot_direction * weapon_def.projectile_speed
		if weapon_def.lure_group != &"":
			add_to_group(weapon_def.lure_group)
	else:
		linear_velocity = shot_direction * 20.0

	if not shot_direction.is_zero_approx():
		look_at(global_position + shot_direction, Vector3.UP)


func _physics_process(delta: float) -> void:
	_life_remaining -= delta
	if _life_remaining <= 0.0 and is_inside_tree():
		queue_free()


func _on_body_entered(body: Node) -> void:
	if _has_impacted or body == attacker:
		return
	_has_impacted = true

	var hit_pos := global_position
	var hit_normal := -shot_direction
	var result := WeaponHitUtils.apply_hit(weapon_definition, body, hit_pos, hit_normal, shot_direction, attacker)
	impacted.emit(body, hit_pos, result)

	if impact_particles != null:
		impact_particles.restart()
		impact_particles.emitting = true
	if impact_sound != null:
		if weapon_definition != null and weapon_definition.hit_sound_preset != &"":
			impact_sound.stream = ProceduralSoundLibrary.get_stream(weapon_definition.hit_sound_preset, false)
		impact_sound.play_sfx()

	if stick_on_impact and post_hit_linger_sec > 0.0:
		set_deferred(&"freeze", true)
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		_life_remaining = minf(_life_remaining, post_hit_linger_sec)
	else:
		_life_remaining = minf(_life_remaining, maxf(0.05, post_hit_linger_sec))
