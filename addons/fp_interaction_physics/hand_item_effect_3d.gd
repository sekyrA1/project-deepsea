class_name HandItemEffect3D
extends Node
## Efeito modular acionado ao usar um Grabbable3D na mão (Clique Esquerdo).
## Permite criar Lanternas (liga/desliga luz) ou Extintores/Propulsores (jato + recuo físico) sem scripts dedicados!

@export var grabbable: Grabbable3D
@export var toggle_light: Light3D
@export var burst_particles: GPUParticles3D
@export var recoil_strength: float = 0.0
@export var recoil_only_in_fluid_mode: bool = false


func _ready() -> void:
	if grabbable == null:
		grabbable = get_parent().get_node_or_null("Grabbable3D") as Grabbable3D
	if grabbable != null:
		grabbable.activated_in_hand.connect(_on_activated)


func _on_activated(holder: Node3D) -> void:
	if toggle_light != null:
		toggle_light.visible = not toggle_light.visible

	if burst_particles != null:
		burst_particles.restart()
		burst_particles.emitting = true

	if recoil_strength > 0.0 and holder != null:
		if recoil_only_in_fluid_mode and "current_locomotion_mode" in holder:
			if holder.get("current_locomotion_mode") == &"walk":
				return
		var aim_back := Vector3.ZERO
		if grabbable != null and is_instance_valid(grabbable.body):
			aim_back = grabbable.body.global_transform.basis.z.normalized()
		elif holder is Node3D:
			aim_back = (holder as Node3D).global_transform.basis.z.normalized()

		if holder.has_method("apply_external_jolt"):
			holder.call("apply_external_jolt", aim_back * recoil_strength, 0.2, false)
