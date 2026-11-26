@tool
class_name CraftSocket3D
extends Marker3D
## Ponto de encaixe padronizado dentro de um segmento modular de veículo.
## Permite posicionar estações (Fornalha, Bomba, Painel Elétrico, Canos) em qualquer anel do casco.

@export var socket_type: StringName = &"wall_module"
@export var optional_occupant_scene: PackedScene
