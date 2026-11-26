@tool
class_name CraftSegment3D
extends Node3D
## Segmento modular encaixável de um veículo expansível (Proa, Anel de Corredor, Airlock, Popa).
## Pode ser combinado em qualquer quantidade e ordem pelo ModularCraftAssembler3D.

@export var segment_id: StringName = &"hull_ring"
@export var segment_length: float = 2.0
@export var interior_bounds_size: Vector3 = Vector3(2.35, 2.35, 2.0)
@export var interior_bounds_offset: Vector3 = Vector3(0.0, 1.22, 0.0)
@export var hull_colliders_body: StaticBody3D
