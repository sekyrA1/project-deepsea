@tool
class_name ModularCraftAssembler3D
extends Node
## Montador Modular e Expansível de Veículos (Submarino, Dirigível, Nave, Trem).
## Instancia uma lista ordenada de CraftSegment3D (ex: [Proa, Airlock, Corredor, Corredor, Popa]),
## unifica colisores grossos no craft_body, gera o volume interno da PhysicsEnvironmentZone3D,
## redimensiona o plano de água e auto-conecta módulos aos ResourceContainerNodes por resource_id!

signal craft_assembled(total_length: float, segment_count: int)

@export var craft_body: PhysicsBody3D
@export var segments_parent: Node3D
@export var environment_zone: PhysicsEnvironmentZone3D
@export var thruster: CraftThruster3D
@export var impact_propagator: CraftImpactPropagator3D
@export var flood_water_plane: Node3D
@export var base_flood_plane_length: float = 2.0

@export_group("Blueprint Expansível do Veículo")
@export var segment_scenes: Array[PackedScene] = []:
	set(value):
		segment_scenes = value
		if is_inside_tree() and Engine.is_editor_hint():
			call_deferred("assemble_craft")

@export var auto_assemble_on_ready: bool = true

var total_craft_length: float = 0.0


func _ready() -> void:
	if auto_assemble_on_ready:
		assemble_craft.call_deferred()


func assemble_craft() -> void:
	if segments_parent == null or craft_body == null:
		return

	_clear_generated_nodes()

	var instantiated_segments: Array[CraftSegment3D] = []
	total_craft_length = 0.0

	for scene in segment_scenes:
		if scene == null:
			continue
		var instance := scene.instantiate()
		if instance is CraftSegment3D:
			var seg := instance as CraftSegment3D
			instantiated_segments.append(seg)
			total_craft_length += seg.segment_length
		else:
			instance.queue_free()

	# Centraliza o veículo no eixo Z (Proa em -Z, Popa em +Z) para o pivô de giro ficar sempre no centro
	var cursor_z := -total_craft_length * 0.5
	for seg in instantiated_segments:
		var seg_center_z := cursor_z + (seg.segment_length * 0.5)
		seg.position = Vector3(0.0, 0.0, seg_center_z)
		segments_parent.add_child(seg)
		cursor_z += seg.segment_length

		if not Engine.is_editor_hint():
			_promote_segment_hull_colliders(seg)
			_append_interior_zone_box(seg)
			_spawn_socket_occupants(seg)

	if not Engine.is_editor_hint():
		_resize_flood_plane()
		_autowire_modular_components()

	craft_assembled.emit(total_craft_length, instantiated_segments.size())


func _clear_generated_nodes() -> void:
	for child in segments_parent.get_children():
		segments_parent.remove_child(child)
		child.queue_free()

	for child in craft_body.get_children():
		if child.has_meta(&"_generated_craft_col"):
			craft_body.remove_child(child)
			child.queue_free()

	if environment_zone != null:
		for child in environment_zone.get_children():
			if child.has_meta(&"_generated_zone_col"):
				environment_zone.remove_child(child)
				child.queue_free()


func _promote_segment_hull_colliders(seg: CraftSegment3D) -> void:
	if seg.hull_colliders_body == null:
		return
	var seg_local_xform := segments_parent.transform * seg.transform * seg.hull_colliders_body.transform
	for col in seg.hull_colliders_body.get_children():
		if col is CollisionShape3D:
			var src := col as CollisionShape3D
			var cloned := CollisionShape3D.new()
			cloned.name = "%s_%s" % [seg.name, src.name]
			cloned.shape = src.shape
			cloned.transform = seg_local_xform * src.transform
			cloned.set_meta(&"_generated_craft_col", true)
			craft_body.add_child(cloned)
	seg.hull_colliders_body.queue_free()
	seg.hull_colliders_body = null


func _append_interior_zone_box(seg: CraftSegment3D) -> void:
	if environment_zone == null:
		return
	var box_col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = seg.interior_bounds_size
	box_col.shape = box
	box_col.position = seg.position + seg.interior_bounds_offset
	box_col.set_meta(&"_generated_zone_col", true)
	environment_zone.add_child(box_col)


func _spawn_socket_occupants(seg: CraftSegment3D) -> void:
	var sockets: Array[Node] = []
	_collect_by_class(seg, CraftSocket3D, sockets)
	for node in sockets:
		var socket := node as CraftSocket3D
		if socket.optional_occupant_scene != null and socket.get_child_count() == 0:
			var occ := socket.optional_occupant_scene.instantiate()
			socket.add_child(occ)


func _resize_flood_plane() -> void:
	if flood_water_plane != null and base_flood_plane_length > 0.0:
		flood_water_plane.scale.z = maxf(0.5, (total_craft_length - 0.6) / base_flood_plane_length)


func _autowire_modular_components() -> void:
	var containers_by_id: Dictionary = {}
	for child in craft_body.get_children():
		if child is ResourceContainerNode:
			var rc := child as ResourceContainerNode
			containers_by_id[rc.resource_id] = rc

	var all_nodes: Array[Node] = []
	_collect_all_nodes(craft_body, all_nodes)

	for node in all_nodes:
		if node is ResourceModifierNode:
			var mod := node as ResourceModifierNode
			if mod.target_container == null and mod.target_resource_id != &"" and containers_by_id.has(mod.target_resource_id):
				mod.target_container = containers_by_id[mod.target_resource_id]

		elif node is ResourceThresholdListener:
			var listener := node as ResourceThresholdListener
			if listener.target_container == null and listener.target_resource_id != &"" and containers_by_id.has(listener.target_resource_id):
				listener.bind_container(containers_by_id[listener.target_resource_id])

		elif node is ProceduralPartAnimator3D:
			var anim := node as ProceduralPartAnimator3D
			if anim.bind_thruster_speed and thruster != null:
				if not thruster.speed_ratio_changed.is_connected(anim.set_ratio):
					thruster.speed_ratio_changed.connect(anim.set_ratio)
			elif anim.bind_resource_id != &"" and containers_by_id.has(anim.bind_resource_id):
				var rc := containers_by_id[anim.bind_resource_id] as ResourceContainerNode
				if not rc.value_changed.is_connected(anim.on_resource_value_changed):
					rc.value_changed.connect(anim.on_resource_value_changed)
				anim.on_resource_value_changed(rc.current_value, rc.max_value, rc.get_ratio())

		elif node is CraftPilotSeat3D:
			var seat := node as CraftPilotSeat3D
			if seat.thruster == null and thruster != null:
				seat.thruster = thruster

		elif node is HealthComponent:
			var hc := node as HealthComponent
			if impact_propagator != null and not impact_propagator.breakable_modules.has(hc):
				impact_propagator.breakable_modules.append(hc)
			if thruster != null and thruster.propulsion_jam_module == null and hc.is_in_group(&"propulsion_jam_modules"):
				thruster.propulsion_jam_module = hc


func _collect_all_nodes(root_node: Node, out: Array[Node]) -> void:
	for child in root_node.get_children():
		out.append(child)
		_collect_all_nodes(child, out)


func _collect_by_class(root_node: Node, target_script: Variant, out: Array[Node]) -> void:
	for child in root_node.get_children():
		if is_instance_of(child, target_script):
			out.append(child)
		_collect_by_class(child, target_script, out)
