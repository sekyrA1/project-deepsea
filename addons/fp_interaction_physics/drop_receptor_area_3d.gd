class_name DropReceptorArea3D
extends Area3D
## Receptor físico universal ("Cesta / Boca de Fornalha / Triturador / Slot de Bateria").
## Aceita qualquer RigidBody3D com Grabbable3D que possua a `accepted_tag` (inclusive arremessado de longe!).

signal item_received(grabbable: Grabbable3D)

@export var accepted_tag: StringName = &"fuel"
@export var consume_on_receive: bool = true


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	for child in body.get_children():
		if child is Grabbable3D:
			var grabbable := child as Grabbable3D
			if grabbable.has_tag(accepted_tag):
				item_received.emit(grabbable)
				if consume_on_receive:
					grabbable.consume_safely()
			break
