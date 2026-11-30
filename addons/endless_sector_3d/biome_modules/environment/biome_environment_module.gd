@tool
class_name BiomeEnvironmentModule
extends Resource
## Modulo plugavel de efeito ambiental continuo enquanto o submarino/jogador navega pelo bioma.
## Permite criar biomas com correntes direcionais, pulsos EMP, calor extremo, corrosao ou neblina especial no .tres!

enum EffectKind {
	NONE = 0,
	DIRECTIONAL_CURRENT = 1,
	THERMAL_PRESSURE = 2,
	SONAR_INTERFERENCE = 3,
	CORROSIVE_WATER = 4,
}

@export var enabled: bool = true
@export var effect_kind: EffectKind = EffectKind.NONE
@export var intensity: float = 1.0
@export var current_direction: Vector3 = Vector3(1.0, 0.0, 0.25)


func apply_environment_tick(
	_director: Node,
	_submarine: Node3D,
	_delta: float,
	_blend_weight: float
) -> void:
	if not enabled or _submarine == null or not is_instance_valid(_submarine):
		return
	match effect_kind:
		EffectKind.DIRECTIONAL_CURRENT:
			if _submarine is RigidBody3D:
				var dir: Vector3 = current_direction.normalized()
				(_submarine as RigidBody3D).apply_central_force(dir * (intensity * 180.0 * _blend_weight))
		_:
			pass
