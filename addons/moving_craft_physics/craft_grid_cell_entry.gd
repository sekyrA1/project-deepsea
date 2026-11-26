@tool
class_name CraftGridCellEntry
extends Resource
## Entrada serializável de uma célula dentro de um CraftGridBlueprint.
## Define coordenada no grid 3D, cena opcional, orientação (passos de 90° em Y) e ocupantes dos sockets.

@export var coord: Vector3i = Vector3i.ZERO
@export var cell_id: StringName = &"hull_cell"
@export var cell_scene: PackedScene
@export_range(0, 3) var rotation_steps_y: int = 0
@export var socket_occupants: Dictionary = {}
@export var window_faces_mask: int = 0
@export var thruster_faces: Dictionary = {} # int face_bit -> int orientation_mode
