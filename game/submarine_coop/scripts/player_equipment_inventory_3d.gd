class_name PlayerEquipmentInventory3D
extends Node
## Sistema modular de Equipamentos/Roupas (Cabeça, Peitoral, Calça, Pés, Costas: Mochila ou Tanque O2)
## e Inventário da Mochila (para munições reais de recarga e itens de expedição).
## Anexa automaticamente malhas rigged (.glb feitas no Blender) ao Skeleton3D do MainCharacter
## e aplica modificadores reais de gameplay (velocidade de nado, O2, visão subaquática e armadura).

signal equipment_changed(slot_name: StringName, definition: ItemDefinition)
signal backpack_changed()
signal status_message(text: String)

const EQUIP_SLOTS: Array[StringName] = [&"head", &"chest", &"legs", &"feet", &"back"]
const SLOT_LABELS: Dictionary = {
	&"head": "Cabeça",
	&"chest": "Peitoral",
	&"legs": "Calça",
	&"feet": "Pés",
	&"back": "Costas (Mochila / O2)",
}

@export var character: ModularFPCharacter
@export var hand_holder: PhysicsHandHolder3D
@export var character_ik: CharacterIKAnimator3D
@export var vitals: PlayerVitals3D

## slot_name: StringName -> Dictionary { "definition": ItemDefinition, "scene_path": String, "stored_items": Array[Dictionary] }
var equipped_slots: Dictionary = {}
## Array[Dictionary]: { "definition": ItemDefinition, "scene_path": String, "count": int, "ammo_units": int }
var backpack_items: Array[Dictionary] = []

var _base_walk_speed: float = 5.2
var _base_swim_speed: float = 4.2
var _wearable_visuals: Dictionary = {} # slot_name -> Array[Node]


func _ready() -> void:
	add_to_group(&"player_equipment")
	if character == null:
		character = get_parent() as ModularFPCharacter
	if character != null:
		_base_walk_speed = character.walk_speed
		_base_swim_speed = character.swim_speed
		if hand_holder == null:
			hand_holder = character.hand_holder
		if vitals == null:
			vitals = character.get_node_or_null("PlayerVitals3D") as PlayerVitals3D
		if character_ik == null:
			character_ik = character.get_node_or_null("MainCharacterRig") as CharacterIKAnimator3D
	for slot: StringName in EQUIP_SLOTS:
		equipped_slots[slot] = {}
	_recalculate_stats()


func get_slot_display_name(slot_name: StringName) -> String:
	return String(SLOT_LABELS.get(slot_name, String(slot_name)))


func get_equipped_definition(slot_name: StringName) -> ItemDefinition:
	var entry: Dictionary = equipped_slots.get(slot_name, {}) as Dictionary
	return entry.get("definition", null) as ItemDefinition


func is_slot_occupied(slot_name: StringName) -> bool:
	return get_equipped_definition(slot_name) != null


func get_backpack_capacity() -> int:
	var back_def: ItemDefinition = get_equipped_definition(&"back")
	if back_def == null:
		return 0
	return maxi(0, back_def.backpack_slot_count)


func has_backpack() -> bool:
	return get_backpack_capacity() > 0


func get_backpack_used_slots() -> int:
	return backpack_items.size()


func get_total_ammo_available(ammo_type: StringName) -> int:
	if ammo_type == &"":
		return 0
	var total: int = 0
	for entry: Dictionary in backpack_items:
		var def: ItemDefinition = entry.get("definition", null) as ItemDefinition
		if def != null and def.ammo_type == ammo_type:
			total += int(entry.get("ammo_units", 0))
	if hand_holder != null:
		hand_holder.ensure_slots_initialized()
		for i: int in range(hand_holder.slots.size()):
			var slot_item: Grabbable3D = hand_holder.slots[i]
			if slot_item != null and is_instance_valid(slot_item) and slot_item.get_ammo_type() == ammo_type:
				total += slot_item.get_ammo_units()
	return total


## Consome unidades de munição reais primeiro da mochila equipada e depois dos outros slots da hotbar.
func consume_ammo_for_reload(ammo_type: StringName, requested_units: int) -> int:
	if ammo_type == &"" or requested_units <= 0:
		return 0
	var remaining: int = requested_units
	var consumed: int = 0

	# 1. Consome da mochila primeiro
	var bp_changed: bool = false
	var i: int = backpack_items.size() - 1
	while i >= 0 and remaining > 0:
		var entry: Dictionary = backpack_items[i]
		var def: ItemDefinition = entry.get("definition", null) as ItemDefinition
		if def != null and def.ammo_type == ammo_type:
			var avail: int = int(entry.get("ammo_units", 0))
			if avail > 0:
				var take: int = mini(avail, remaining)
				avail -= take
				remaining -= take
				consumed += take
				bp_changed = true
				if avail <= 0:
					backpack_items.remove_at(i)
				else:
					entry["ammo_units"] = avail
					var per_item: int = maxi(1, def.ammo_amount)
					entry["count"] = int(ceil(float(avail) / float(per_item)))
					backpack_items[i] = entry
		i -= 1
	if bp_changed:
		backpack_changed.emit()

	# 2. Se ainda faltar, consome de caixas/feixes nos outros slots da hotbar
	if remaining > 0 and hand_holder != null:
		hand_holder.ensure_slots_initialized()
		for s_idx: int in range(hand_holder.slots.size()):
			if remaining <= 0:
				break
			var slot_item: Grabbable3D = hand_holder.slots[s_idx]
			if slot_item == null or not is_instance_valid(slot_item):
				continue
			if slot_item == hand_holder.held_item:
				continue
			if slot_item.get_ammo_type() == ammo_type:
				var taken: int = slot_item.consume_ammo_units(remaining)
				remaining -= taken
				consumed += taken

	return consumed


func equip_held_item() -> bool:
	if hand_holder == null or not hand_holder.is_holding_item():
		return false
	var item: Grabbable3D = hand_holder.held_item
	if item == null or not item.is_equippable():
		return false
	return equip_grabbable(item)


func equip_grabbable(item: Grabbable3D) -> bool:
	if item == null or not is_instance_valid(item) or item.definition == null:
		return false
	var def: ItemDefinition = item.definition
	var slot: StringName = def.equip_slot
	if not EQUIP_SLOTS.has(slot):
		return false

	var scene_path: String = item.get_world_scene_path()
	var incoming_stored: Array[Dictionary] = []
	for d: Dictionary in item.stored_backpack_items:
		incoming_stored.append(d.duplicate(true))

	# Se ja existe equipamento nesse slot, devolve-o ao mundo (preservando itens se for mochila!)
	if is_slot_occupied(slot):
		unequip_slot(slot, false)

	# Remove item fisico da mao/mundo pois agora esta equipado no corpo
	if hand_holder != null and hand_holder.slots.has(item):
		hand_holder.consume_item(item)
	elif is_instance_valid(item.body):
		item.body.queue_free()

	equipped_slots[slot] = {
		"definition": def,
		"scene_path": scene_path,
	}

	# Se equipou uma mochila que ja tinha itens guardados dentro, restaura-os
	if slot == &"back" and def.backpack_slot_count > 0 and not incoming_stored.is_empty():
		for st: Dictionary in incoming_stored:
			if backpack_items.size() < def.backpack_slot_count:
				backpack_items.append(st)
		backpack_changed.emit()

	_attach_wearable_visual(slot, def)
	_recalculate_stats()
	equipment_changed.emit(slot, def)
	status_message.emit("Equipado: %s (%s)" % [def.display_name, get_slot_display_name(slot)])
	return true


func unequip_slot(slot: StringName, try_grab_to_hand: bool = true) -> bool:
	if not is_slot_occupied(slot):
		return false
	var entry: Dictionary = equipped_slots[slot] as Dictionary
	var def: ItemDefinition = entry.get("definition", null) as ItemDefinition
	var scene_path: String = String(entry.get("scene_path", ""))

	# Salva itens da mochila dentro do objeto da mochila se estiver desequipando a mochila
	var saved_bp_items: Array[Dictionary] = []
	if slot == &"back" and not backpack_items.is_empty():
		for bp_e: Dictionary in backpack_items:
			saved_bp_items.append(bp_e.duplicate(true))
		backpack_items.clear()
		backpack_changed.emit()

	equipped_slots[slot] = {}
	_detach_wearable_visual(slot)
	_recalculate_stats()
	equipment_changed.emit(slot, null)

	var spawned: Grabbable3D = _spawn_world_item(scene_path, def, -1, saved_bp_items)
	if spawned != null and try_grab_to_hand and hand_holder != null and hand_holder.has_free_slot():
		hand_holder.grab_item(spawned)
	if def != null:
		status_message.emit("Desequipado: %s" % def.display_name)
	return true


func store_held_item_in_backpack() -> bool:
	if hand_holder == null or not hand_holder.is_holding_item():
		status_message.emit("Segure um item para guardar na mochila.")
		return false
	var item: Grabbable3D = hand_holder.held_item
	return store_grabbable_in_backpack(item)


func store_grabbable_in_backpack(item: Grabbable3D) -> bool:
	if item == null or not is_instance_valid(item) or item.definition == null:
		return false
	var cap: int = get_backpack_capacity()
	if cap <= 0:
		status_message.emit("Equipe uma Mochila no slot Costas para guardar itens!")
		return false
	if item.definition.backpack_slot_count > 0:
		status_message.emit("Não é possível guardar uma mochila dentro de outra mochila.")
		return false

	var def: ItemDefinition = item.definition
	var scene_path: String = item.get_world_scene_path()
	var item_ammo: int = item.get_ammo_units()

	# Tenta empilhar se for item de municao
	if def.ammo_type != &"":
		var max_stack: int = maxi(1, def.max_stack_in_backpack)
		var max_units: int = max_stack * maxi(1, def.ammo_amount)
		for idx: int in range(backpack_items.size()):
			var existing: Dictionary = backpack_items[idx]
			var ex_def: ItemDefinition = existing.get("definition", null) as ItemDefinition
			if ex_def != null and ex_def.item_id == def.item_id:
				var cur_units: int = int(existing.get("ammo_units", 0))
				if cur_units + item_ammo <= max_units:
					existing["ammo_units"] = cur_units + item_ammo
					existing["count"] = int(existing.get("count", 1)) + 1
					backpack_items[idx] = existing
					if hand_holder != null and hand_holder.slots.has(item):
						hand_holder.consume_item(item)
					elif is_instance_valid(item.body):
						item.body.queue_free()
					backpack_changed.emit()
					status_message.emit("Guardado na mochila: %s (%d un.)" % [def.display_name, int(existing["ammo_units"])])
					return true

	if backpack_items.size() >= cap:
		status_message.emit("Mochila cheia (%d/%d)!" % [backpack_items.size(), cap])
		return false

	backpack_items.append({
		"definition": def,
		"scene_path": scene_path,
		"count": 1,
		"ammo_units": item_ammo,
	})
	if hand_holder != null and hand_holder.slots.has(item):
		hand_holder.consume_item(item)
	elif is_instance_valid(item.body):
		item.body.queue_free()
	backpack_changed.emit()
	status_message.emit("Guardado na mochila: %s (%d/%d)" % [def.display_name, backpack_items.size(), cap])
	return true


func withdraw_backpack_item(index: int, try_grab_to_hand: bool = true) -> bool:
	if index < 0 or index >= backpack_items.size():
		return false
	var entry: Dictionary = backpack_items[index]
	var def: ItemDefinition = entry.get("definition", null) as ItemDefinition
	var scene_path: String = String(entry.get("scene_path", ""))
	var count: int = int(entry.get("count", 1))
	var total_units: int = int(entry.get("ammo_units", 0))
	var spawn_units: int = -1

	if def != null and def.ammo_type != &"" and count > 1:
		var per_item: int = maxi(1, def.ammo_amount)
		spawn_units = mini(per_item, total_units)
		entry["ammo_units"] = maxi(0, total_units - spawn_units)
		entry["count"] = count - 1
		if int(entry["ammo_units"]) <= 0 or int(entry["count"]) <= 0:
			backpack_items.remove_at(index)
		else:
			backpack_items[index] = entry
	else:
		spawn_units = total_units if (def != null and def.ammo_type != &"") else -1
		backpack_items.remove_at(index)

	backpack_changed.emit()

	var spawned: Grabbable3D = _spawn_world_item(scene_path, def, spawn_units, [])
	if spawned != null and try_grab_to_hand and hand_holder != null and hand_holder.has_free_slot():
		hand_holder.grab_item(spawned)
	if def != null:
		status_message.emit("Retirado da mochila: %s" % def.display_name)
	return true


func get_stat_summary() -> Dictionary:
	var bonus_o2: float = 0.0
	var drain_mult: float = 1.0
	var bonus_swim: float = 0.0
	var bonus_walk: float = 0.0
	var armor_red: float = 0.0
	var diving_mask: bool = false
	for slot: StringName in EQUIP_SLOTS:
		var def: ItemDefinition = get_equipped_definition(slot)
		if def == null:
			continue
		bonus_o2 += def.bonus_max_oxygen
		drain_mult *= clampf(def.oxygen_drain_multiplier, 0.25, 2.0)
		bonus_swim += def.bonus_swim_speed
		bonus_walk += def.bonus_walk_speed
		armor_red += def.damage_reduction
		if def.grants_diving_mask:
			diving_mask = true
	return {
		"bonus_max_oxygen": bonus_o2,
		"oxygen_drain_multiplier": clampf(drain_mult, 0.30, 2.0),
		"bonus_swim_speed": bonus_swim,
		"bonus_walk_speed": bonus_walk,
		"damage_reduction": clampf(armor_red, 0.0, 0.75),
		"grants_diving_mask": diving_mask,
		"backpack_capacity": get_backpack_capacity(),
	}


func _recalculate_stats() -> void:
	var stats: Dictionary = get_stat_summary()
	if character != null:
		character.walk_speed = maxf(2.0, _base_walk_speed + float(stats["bonus_walk_speed"]))
		character.swim_speed = maxf(2.0, _base_swim_speed + float(stats["bonus_swim_speed"]))
	if vitals != null:
		vitals.apply_equipment_modifiers(
			float(stats["bonus_max_oxygen"]),
			float(stats["oxygen_drain_multiplier"]),
			float(stats["damage_reduction"]),
			bool(stats["grants_diving_mask"])
		)


func _spawn_world_item(scene_path: String, def: ItemDefinition, ammo_units: int, stored_bp: Array[Dictionary]) -> Grabbable3D:
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		return null
	var ps: PackedScene = load(scene_path) as PackedScene
	if ps == null:
		return null
	var inst: Node = ps.instantiate()
	var parent_target: Node = get_tree().current_scene
	if parent_target == null:
		parent_target = get_tree().root
	parent_target.add_child(inst)
	if inst is Node3D:
		var drop_origin: Vector3 = character.global_position + Vector3.UP * 1.15 - character.global_transform.basis.z * 0.65 if character != null else Vector3.ZERO
		(inst as Node3D).global_position = drop_origin
	var grab: Grabbable3D = inst.get_node_or_null("Grabbable3D") as Grabbable3D
	if grab != null:
		if ammo_units >= 0:
			grab.remaining_ammo_units = ammo_units
		if not stored_bp.is_empty():
			grab.stored_backpack_items = stored_bp
		if def != null and grab.definition == null:
			grab.definition = def
	return grab


func _detach_wearable_visual(slot: StringName) -> void:
	if not _wearable_visuals.has(slot):
		return
	var nodes: Array = _wearable_visuals[slot] as Array
	for n: Variant in nodes:
		if n is Node and is_instance_valid(n):
			(n as Node).queue_free()
	_wearable_visuals.erase(slot)


func _attach_wearable_visual(slot: StringName, def: ItemDefinition) -> void:
	_detach_wearable_visual(slot)
	if def == null or def.wearable_rigged_scene == null:
		return
	if character_ik == null and character != null:
		character_ik = character.get_node_or_null("MainCharacterRig") as CharacterIKAnimator3D
	if character_ik == null:
		return
	var target_sk: Skeleton3D = character_ik.get_skeleton()
	if target_sk == null or not is_instance_valid(target_sk):
		return

	var inst: Node = def.wearable_rigged_scene.instantiate()
	if inst == null:
		return

	var is_local_head: bool = (slot == &"head") and character_ik._is_local_authority()
	var layer_mask: int = 2 if is_local_head else 1
	var attached_nodes: Array[Node] = []

	# Coleta todos os MeshInstance3D do .glb rigged e rebinda diretamente ao Skeleton3D vivo do jogador
	var meshes: Array[Node] = inst.find_children("*", "MeshInstance3D", true, false)
	for raw_m: Node in meshes:
		var src_mi: MeshInstance3D = raw_m as MeshInstance3D
		if src_mi == null or src_mi.mesh == null:
			continue
		var new_mi := MeshInstance3D.new()
		new_mi.name = "Wear_%s_%s" % [String(slot), src_mi.name]
		new_mi.mesh = src_mi.mesh
		new_mi.material_override = src_mi.material_override
		for s_i: int in range(src_mi.get_surface_override_material_count()):
			var sm: Material = src_mi.get_surface_override_material(s_i)
			if sm != null:
				new_mi.set_surface_override_material(s_i, sm)
		new_mi.layers = layer_mask
		new_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

		if src_mi.skin != null:
			var remapped_skin: Skin = _remap_skin_to_skeleton(src_mi.skin, target_sk)
			target_sk.add_child(new_mi)
			new_mi.transform = Transform3D.IDENTITY
			new_mi.skin = remapped_skin
			new_mi.skeleton = NodePath("..")
			attached_nodes.append(new_mi)
		else:
			# Fallback para acessório rígido sem skin: prende via BoneAttachment3D no osso correspondente
			var bone_name: StringName = &"Head" if slot == &"head" else (&"UpperChest" if slot == &"back" or slot == &"chest" else &"Hips")
			if target_sk.find_bone(bone_name) >= 0:
				var ba := BoneAttachment3D.new()
				ba.name = "WearAttach_%s_%s" % [String(slot), src_mi.name]
				ba.bone_name = bone_name
				target_sk.add_child(ba)
				ba.add_child(new_mi)
				new_mi.transform = src_mi.transform
				attached_nodes.append(ba)
			else:
				new_mi.queue_free()

	inst.queue_free()
	if not attached_nodes.is_empty():
		_wearable_visuals[slot] = attached_nodes


func _remap_skin_to_skeleton(src_skin: Skin, target_sk: Skeleton3D) -> Skin:
	var out_skin := Skin.new()
	var count: int = src_skin.get_bind_count()
	for i: int in range(count):
		var bname: StringName = src_skin.get_bind_name(i)
		var bpose: Transform3D = src_skin.get_bind_pose(i)
		var bidx: int = target_sk.find_bone(bname)
		if bidx >= 0:
			out_skin.add_named_bind(bname, bpose)
		else:
			out_skin.add_bind(0, bpose)
	return out_skin
