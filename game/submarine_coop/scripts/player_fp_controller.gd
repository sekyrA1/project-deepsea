class_name PlayerFPController
extends Node
## Controlador de entrada específico do jogo para o jogador em 1ª pessoa.
## Conecta teclado/mouse aos addons modulares (ModularFPCharacter, RayInteractor3D, CraftPilotSeat3D)
## e aplica autoridade multiplayer + bloqueio quando a UI de Lobby/Fim de Jogo está aberta.

const UnderwaterAudioMuffleScript := preload("res://game/submarine_coop/scripts/underwater_audio_muffle.gd")
const StationCatalogScript := preload("res://game/submarine_coop/data/station_kit_catalog.gd")
const PauseMenuScript := preload("res://game/submarine_coop/scripts/pause_menu_ui.gd")
const DiegeticOnboardingScript := preload("res://game/submarine_coop/scripts/diegetic_onboarding_board_3d.gd")

@export var character: ModularFPCharacter
@export var ray_interactor: RayInteractor3D
@export var flashlight: SpotLight3D
@export var head_camera: Camera3D
@export var hud_layer: CanvasLayer
@export var body_mesh: MeshInstance3D
@export var helmet_mesh: MeshInstance3D
@export var network_sync: MultiplayerSynchronizer
@export var grid_builder: CraftGridBuilder3D
@export var character_ik: CharacterIKAnimator3D
@export var voice_chat: ProximityVoiceChat3D
@export var mouse_sensitivity: float = 0.0024

var bound_pilot_seat: CraftPilotSeat3D = null
var bound_periscope: CraftPeriscope3D = null
var _match_manager: Node = null
var _item_sync: Node = null
var _pause_menu: PauseMenuScript = null


func _is_local_authority() -> bool:
	if not multiplayer.has_multiplayer_peer() or multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	if character == null:
		return is_multiplayer_authority()
	return character.is_multiplayer_authority()


func _is_ui_blocking() -> bool:
	if not is_inside_tree():
		return false
	for raw_node in get_tree().get_nodes_in_group(&"ui_blocking_input"):
		var node: Node = raw_node as Node
		if node is CanvasItem and (node as CanvasItem).visible:
			return true
		if node is CanvasLayer and (node as CanvasLayer).visible:
			return true
	return false


func set_mouse_sensitivity(value: float) -> void:
	mouse_sensitivity = clampf(value, PauseMenuScript.MIN_SENSITIVITY, PauseMenuScript.MAX_SENSITIVITY)


func _get_pause_menu() -> PauseMenuScript:
	if _pause_menu != null and is_instance_valid(_pause_menu):
		return _pause_menu
	if not is_inside_tree():
		return null
	for raw_pm in get_tree().get_nodes_in_group(PauseMenuScript.GROUP_PAUSE_MENUS):
		if raw_pm is PauseMenuScript and is_instance_valid(raw_pm):
			_pause_menu = raw_pm as PauseMenuScript
			return _pause_menu
	return null


func _ensure_pause_and_onboarding() -> void:
	if not is_inside_tree() or not _is_local_authority():
		return
	var mgr: CoopMatchManager = _get_match_manager() as CoopMatchManager
	_pause_menu = PauseMenuScript.ensure_for_tree(get_tree(), null, mgr, null)
	DiegeticOnboardingScript.ensure_cabin_board_mounted(get_tree())


func _get_match_manager() -> Node:
	if _match_manager != null and is_instance_valid(_match_manager):
		return _match_manager
	if not is_inside_tree():
		return null
	var managers := get_tree().get_nodes_in_group(&"match_managers")
	if not managers.is_empty():
		_match_manager = managers[0]
	return _match_manager


func _get_item_sync() -> Node:
	if _item_sync != null and is_instance_valid(_item_sync):
		return _item_sync
	if not is_inside_tree():
		return null
	var syncs := get_tree().get_nodes_in_group(&"coop_item_syncs")
	if not syncs.is_empty():
		_item_sync = syncs[0]
	return _item_sync


func _is_remote_client() -> bool:
	return (
		multiplayer.has_multiplayer_peer()
		and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
		and not multiplayer.is_server()
	)


func _ready() -> void:
	var local_auth := _is_local_authority()
	if network_sync != null and character != null:
		network_sync.set_multiplayer_authority(character.get_multiplayer_authority())

	if not local_auth:
		set_physics_process(false)
		set_process_unhandled_input(false)
		if head_camera != null:
			head_camera.current = false
			var pp_remote := head_camera.get_node_or_null("PostProcessCartoon") as MeshInstance3D
			if pp_remote != null:
				pp_remote.visible = false
		if hud_layer != null:
			hud_layer.visible = false
		if ray_interactor != null:
			ray_interactor.enabled = false
			if ray_interactor.hand_holder != null:
				ray_interactor.hand_holder.network_proxy_mode = _is_remote_client()
		if grid_builder != null:
			grid_builder.set_builder_enabled(false)
		# Torna corpo e capacete visíveis na layer padrão para os colegas de tripulação
		if body_mesh != null:
			body_mesh.layers = 1
		if helmet_mesh != null:
			helmet_mesh.layers = 1
		if character_ik != null:
			character_ik.refresh_visibility_for_authority(false)
		return

	if head_camera != null:
		head_camera.make_current()
		var pp_local := head_camera.get_node_or_null("PostProcessCartoon") as MeshInstance3D
		if pp_local != null:
			pp_local.visible = true
	if hud_layer != null:
		hud_layer.visible = true
	if ray_interactor != null and ray_interactor.hand_holder != null:
		ray_interactor.hand_holder.network_proxy_mode = _is_remote_client()
	if character_ik != null:
		character_ik.refresh_visibility_for_authority(true)
	if grid_builder != null and not grid_builder.expansion_requested.is_connected(_on_grid_expansion_requested):
		grid_builder.expansion_requested.connect(_on_grid_expansion_requested)
	if grid_builder != null and not grid_builder.window_change_requested.is_connected(_on_grid_window_change_requested):
		grid_builder.window_change_requested.connect(_on_grid_window_change_requested)
	if grid_builder != null and not grid_builder.station_change_requested.is_connected(_on_grid_station_change_requested):
		grid_builder.station_change_requested.connect(_on_grid_station_change_requested)
	if grid_builder != null and not grid_builder.thruster_change_requested.is_connected(_on_grid_thruster_change_requested):
		grid_builder.thruster_change_requested.connect(_on_grid_thruster_change_requested)

	if voice_chat == null and character != null:
		voice_chat = character.find_child("ProximityVoiceChat", true, false) as ProximityVoiceChat3D

	if character != null and character.find_child("UnderwaterAudioMuffle", false, false) == null:
		var muffle := UnderwaterAudioMuffleScript.new()
		muffle.name = "UnderwaterAudioMuffle"
		muffle.character = character
		add_child(muffle)

	add_to_group(PauseMenuScript.GROUP_FP_CONTROLLERS)
	mouse_sensitivity = PauseMenuScript.get_mouse_sensitivity(get_tree(), mouse_sensitivity)
	call_deferred(&"_ensure_pause_and_onboarding")

	if not _is_ui_blocking():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if character != null:
		character.pilot_seat_bound.connect(on_bind_pilot_seat)
		character.pilot_seat_unbound.connect(on_unbind_pilot_seat)
		character.periscope_bound.connect(on_bind_periscope)
		character.periscope_unbound.connect(on_unbind_periscope)
		character.jolted.connect(_on_character_jolted)


func _unhandled_input(event: InputEvent) -> void:
	if not _is_local_authority():
		return

	var pause_menu: PauseMenuScript = _get_pause_menu()

	if _is_ui_blocking():
		if voice_chat != null:
			voice_chat.set_ptt_pressed(false)
		if pause_menu != null and pause_menu.is_open() and event.is_action_pressed(&"ui_cancel"):
			pause_menu.handle_cancel()
			var vp_close: Viewport = get_viewport()
			if vp_close != null:
				vp_close.set_input_as_handled()
			return
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if bound_periscope != null:
			bound_periscope.apply_look_delta(
				-event.relative.x * mouse_sensitivity,
				-event.relative.y * mouse_sensitivity
			)
		elif character != null:
			character.apply_look_delta(
				-event.relative.x * mouse_sensitivity,
				-event.relative.y * mouse_sensitivity
			)

	if event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		if bound_periscope != null:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				bound_periscope.adjust_zoom(1.0)
				return
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				bound_periscope.adjust_zoom(-1.0)
				return

	if event.is_action_pressed(&"ui_cancel"):
		if hud_layer != null and hud_layer.has_method(&"is_equipment_panel_open") and bool(hud_layer.call(&"is_equipment_panel_open")):
			hud_layer.call(&"close_equipment_panel")
			var vp_eq: Viewport = get_viewport()
			if vp_eq != null:
				vp_eq.set_input_as_handled()
			return
		if hud_layer != null and hud_layer.has_method(&"is_voice_settings_open") and bool(hud_layer.call(&"is_voice_settings_open")):
			hud_layer.call(&"close_voice_settings")
			var vp_voice: Viewport = get_viewport()
			if vp_voice != null:
				vp_voice.set_input_as_handled()
			return
		if pause_menu == null:
			pause_menu = PauseMenuScript.ensure_for_tree(get_tree(), null, _get_match_manager() as CoopMatchManager, null)
		if pause_menu != null and pause_menu.open_pause():
			if voice_chat != null:
				voice_chat.set_ptt_pressed(false)
			var vp_open: Viewport = get_viewport()
			if vp_open != null:
				vp_open.set_input_as_handled()
			return
		Input.mouse_mode = (
			Input.MOUSE_MODE_VISIBLE
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			else Input.MOUSE_MODE_CAPTURED
		)

	if event is InputEventKey and not event.echo and event.pressed and event.keycode == KEY_F8:
		if hud_layer != null and hud_layer.has_method(&"toggle_voice_settings"):
			hud_layer.call(&"toggle_voice_settings")
			return

	if event is InputEventKey and not event.echo and event.pressed and (event.keycode == KEY_TAB or event.keycode == KEY_I):
		if hud_layer != null and hud_layer.has_method(&"toggle_equipment_panel"):
			hud_layer.call(&"toggle_equipment_panel")
			var vp_tab: Viewport = get_viewport()
			if vp_tab != null:
				vp_tab.set_input_as_handled()
			return

	if hud_layer != null and hud_layer.has_method(&"is_equipment_panel_open") and bool(hud_layer.call(&"is_equipment_panel_open")):
		return

	if hud_layer != null and hud_layer.has_method(&"is_voice_settings_open") and hud_layer.call(&"is_voice_settings_open"):
		return

	if event.is_action_pressed(&"toggle_flashlight") and flashlight != null:
		flashlight.visible = not flashlight.visible

	if event is InputEventKey and not event.echo:
		var kev := event as InputEventKey
		var k := kev.keycode
		if k == KEY_V and voice_chat != null:
			voice_chat.set_ptt_pressed(kev.pressed)
			return
		if kev.pressed:
			if k == KEY_1 or k == KEY_KP_1:
				_select_hotbar_slot(0)
				return
			elif k == KEY_2 or k == KEY_KP_2:
				_select_hotbar_slot(1)
				return
			elif k == KEY_3 or k == KEY_KP_3:
				_select_hotbar_slot(2)
				return
			elif k == KEY_M and voice_chat != null:
				var open_now := voice_chat.toggle_open_mic()
				_show_hud_notice("Microfone Aberto [M]" if open_now else "Voz Push-To-Talk [V]")
				return
			elif _try_handle_emote_key(k):
				return
			elif k == KEY_B:
				var eq_inv_b: PlayerEquipmentInventory3D = _get_equipment_inventory()
				if eq_inv_b != null:
					eq_inv_b.store_held_item_in_backpack()
				return
			elif k == KEY_R:
				if _try_reload_held_weapon():
					return
				if grid_builder != null and grid_builder.is_holding_station_kit():
					grid_builder.rotate_station_preview()
					return
				if grid_builder != null and grid_builder.is_holding_thruster_kit():
					grid_builder.rotate_thruster_preview()
					return
				if hud_layer != null and hud_layer.has_method(&"get_sonar_scanner"):
					var sc := hud_layer.call(&"get_sonar_scanner") as SonarScanner3D
					if sc != null:
						sc.cycle_filter()

	if bound_pilot_seat != null and event.is_action_pressed(&"use_held_item"):
		for cannon in get_tree().get_nodes_in_group(&"submarine_cannons"):
			if cannon.has_method(&"try_fire"):
				cannon.call(&"try_fire", character)
				break

	if event.is_action_pressed(&"interact"):
		if bound_pilot_seat != null:
			bound_pilot_seat.exit_seat()
			_forward_pilot_inputs_to_host(0.0, 0.0, 0.0)
		elif bound_periscope != null:
			bound_periscope.exit_periscope()
		elif ray_interactor != null:
			_hook_client_interactable(ray_interactor.focused_interactable)
			ray_interactor.begin_primary_interact()
			if character_ik != null:
				character_ik.notify_primary_interact_started()
	elif event.is_action_released(&"interact"):
		if ray_interactor != null:
			ray_interactor.end_primary_interact()
		if character_ik != null:
			character_ik.notify_primary_interact_ended()

	if bound_pilot_seat == null and ray_interactor != null:
		var is_client := _is_remote_client()
		var item_sync := _get_item_sync() if is_client else null
		if event.is_action_pressed(&"grab_drop"):
			var hand := ray_interactor.hand_holder
			var was_holding := hand != null and hand.is_holding_item()
			var can_grab_focused := ray_interactor.focused_grabbable != null and hand != null and hand.has_free_slot()
			var vel := character.velocity if character != null else Vector3.ZERO
			if is_client and item_sync != null:
				if can_grab_focused:
					item_sync.call(&"client_request_grab", ray_interactor.focused_grabbable)
				elif was_holding:
					item_sync.call(&"client_request_drop", vel)
			else:
				ray_interactor.toggle_grab(vel)
			if character_ik != null:
				character_ik.notify_grab_or_drop_requested(was_holding and not can_grab_focused)
		elif event.is_action_pressed(&"throw_item"):
			var vel := character.velocity if character != null else Vector3.ZERO
			if is_client and item_sync != null:
				var aim_dir := -ray_interactor.global_transform.basis.z
				item_sync.call(&"client_request_throw", aim_dir, vel)
			else:
				ray_interactor.throw_held(vel)
			if character_ik != null:
				character_ik.notify_throw_requested()
		elif event.is_action_pressed(&"use_held_item"):
			if grid_builder != null and grid_builder.attempt_build_at_aim():
				return
			var held_use: Grabbable3D = ray_interactor.hand_holder.held_item if (ray_interactor.hand_holder != null) else null
			if held_use != null and held_use.is_equippable():
				var eq_inv_u: PlayerEquipmentInventory3D = _get_equipment_inventory()
				if eq_inv_u != null and eq_inv_u.equip_held_item():
					return
			ray_interactor.use_held()
			if is_client and item_sync != null:
				item_sync.call(&"client_request_use_held")
			if character_ik != null:
				character_ik.notify_use_held_item()


func _get_equipment_inventory() -> PlayerEquipmentInventory3D:
	if character == null:
		return null
	var eq: PlayerEquipmentInventory3D = character.get_node_or_null("PlayerEquipmentInventory3D") as PlayerEquipmentInventory3D
	if eq != null and not eq.status_message.is_connected(_show_hud_notice):
		eq.status_message.connect(_show_hud_notice)
	return eq


func _try_reload_held_weapon() -> bool:
	if ray_interactor == null or ray_interactor.hand_holder == null or not ray_interactor.hand_holder.is_holding_item():
		return false
	var held: Grabbable3D = ray_interactor.hand_holder.held_item
	if held == null or not is_instance_valid(held.body):
		return false
	var mw: ModularWeapon3D = held.body.get_node_or_null("ModularWeapon3D") as ModularWeapon3D
	if mw == null or (not mw.needs_ammo_item() and not mw.uses_water_refill()):
		return false
	_get_equipment_inventory() # Garante sinal conectado
	var res: Dictionary = mw.try_reload(character)
	var reason: String = String(res.get("reason", ""))
	if not reason.is_empty():
		_show_hud_notice(reason)
	return true


func _on_grid_expansion_requested(coord: Vector3i, cell_scene_path: String, rotation_steps_y: int) -> void:
	var mgr := _get_match_manager()
	var hand := ray_interactor.hand_holder if ray_interactor != null else null
	if mgr != null and mgr.has_method(&"request_expand_hull"):
		mgr.call(&"request_expand_hull", coord, cell_scene_path, rotation_steps_y, hand)
	elif grid_builder != null:
		var assembler := grid_builder.get_assembler()
		if assembler != null and bool(assembler.can_place_cell(coord).get("valid", false)):
			if hand != null and grid_builder.require_held_kit:
				hand.consume_current_item()
			var scene_res: PackedScene = load(cell_scene_path) as PackedScene if not cell_scene_path.is_empty() else null
			assembler.try_add_cell(coord, scene_res, rotation_steps_y)


func _on_grid_window_change_requested(coord: Vector3i, face_bit: int, enabled: bool, refund_kit: bool) -> void:
	var mgr := _get_match_manager()
	var hand := ray_interactor.hand_holder if ray_interactor != null else null
	if mgr != null and mgr.has_method(&"request_set_window"):
		mgr.call(&"request_set_window", coord, face_bit, enabled, refund_kit, hand)
	elif grid_builder != null:
		var assembler := grid_builder.get_assembler()
		if assembler != null and assembler.try_set_window(coord, face_bit, enabled):
			if enabled and hand != null and grid_builder.require_held_kit:
				hand.consume_current_item()
			elif not enabled and refund_kit and ResourceLoader.exists("res://game/submarine_coop/items/item_window_kit.tscn"):
				var kit_scene := load("res://game/submarine_coop/items/item_window_kit.tscn") as PackedScene
				if kit_scene != null:
					var inst := kit_scene.instantiate() as Node3D
					if inst != null and get_tree().current_scene != null:
						get_tree().current_scene.add_child(inst)
						if hand != null:
							inst.global_position = hand.global_position + Vector3(0.0, 0.15, 0.0)


func _on_grid_station_change_requested(
	coord: Vector3i,
	socket_name: StringName,
	station_scene_path: String,
	rotation_steps_y: int
) -> void:
	var mgr := _get_match_manager()
	var hand := ray_interactor.hand_holder if ray_interactor != null else null
	if mgr != null and mgr.has_method(&"request_set_station"):
		mgr.call(&"request_set_station", coord, socket_name, station_scene_path, rotation_steps_y, hand)
	elif grid_builder != null:
		var assembler := grid_builder.get_assembler()
		if assembler == null:
			return
		var check := assembler.can_set_socket_station(coord, socket_name, station_scene_path)
		if not bool(check.get("valid", false)):
			return
		var old_path: String = str(check.get("station_scene_path", ""))
		if not assembler.try_set_socket_station(coord, socket_name, station_scene_path, rotation_steps_y):
			return
		if not station_scene_path.is_empty():
			if hand != null and grid_builder.require_held_kit:
				hand.consume_current_item()
		elif not old_path.is_empty():
			var drop_pos := hand.global_position + Vector3(0.0, 0.15, 0.0) if hand != null else assembler.craft_body.to_global(assembler.grid_coord_to_local_pos(coord))
			var host := get_tree().current_scene if get_tree().current_scene != null else get_tree().root
			StationCatalogScript.spawn_station_kit_item(host, drop_pos, old_path)


func _on_grid_thruster_change_requested(
	coord: Vector3i,
	face_bit: int,
	enabled: bool,
	orientation_mode: int,
	refund_kit: bool
) -> void:
	var mgr := _get_match_manager()
	var hand := ray_interactor.hand_holder if ray_interactor != null else null
	if mgr != null and mgr.has_method(&"request_set_thruster"):
		mgr.call(&"request_set_thruster", coord, face_bit, enabled, orientation_mode, refund_kit, hand)
	elif grid_builder != null:
		var assembler := grid_builder.get_assembler()
		if assembler != null and assembler.try_set_thruster(coord, face_bit, enabled, orientation_mode):
			if enabled and hand != null and grid_builder.require_held_kit:
				hand.consume_current_item()
			elif not enabled and refund_kit and ResourceLoader.exists("res://game/submarine_coop/items/item_thruster_kit.tscn"):
				var kit_scene := load("res://game/submarine_coop/items/item_thruster_kit.tscn") as PackedScene
				if kit_scene != null:
					var inst := kit_scene.instantiate() as Node3D
					if inst != null and get_tree().current_scene != null:
						get_tree().current_scene.add_child(inst)
						if hand != null:
							inst.global_position = hand.global_position + Vector3(0.0, 0.15, 0.0)


var _hooked_interactable: Interactable3D = null


func _hook_client_interactable(target: Interactable3D) -> void:
	if multiplayer.is_server() or not multiplayer.has_multiplayer_peer() or multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return
	if _hooked_interactable == target:
		return
	if _hooked_interactable != null and is_instance_valid(_hooked_interactable):
		if _hooked_interactable.interaction_completed.is_connected(_on_client_interactable_completed):
			_hooked_interactable.interaction_completed.disconnect(_on_client_interactable_completed)
	_hooked_interactable = target
	if _hooked_interactable != null and not _hooked_interactable.interaction_completed.is_connected(_on_client_interactable_completed):
		_hooked_interactable.interaction_completed.connect(_on_client_interactable_completed)


func _on_client_interactable_completed(_interactor: Node) -> void:
	if _hooked_interactable == null or not is_instance_valid(_hooked_interactable):
		return
	var mgr := _get_match_manager()
	if mgr != null and mgr.has_method(&"request_remote_interact"):
		mgr.call(&"request_remote_interact", _hooked_interactable.get_path())


func _forward_pilot_inputs_to_host(throttle: float, steer: float, vertical: float) -> void:
	if multiplayer.is_server():
		return
	var mgr := _get_match_manager()
	if mgr != null and mgr.has_method(&"send_pilot_inputs_to_host"):
		mgr.call(&"send_pilot_inputs_to_host", throttle, steer, vertical)


func _physics_process(delta: float) -> void:
	if character == null or not _is_local_authority():
		return

	if _is_ui_blocking():
		if voice_chat != null:
			voice_chat.set_ptt_pressed(false)
		if character_ik != null:
			character_ik.set_voice_speaking_level(0.0)
		if grid_builder != null:
			grid_builder.set_builder_enabled(false)
		if bound_pilot_seat != null:
			bound_pilot_seat.set_pilot_inputs(0.0, 0.0, 0.0)
			_forward_pilot_inputs_to_host(0.0, 0.0, 0.0)
		character.step_movement(delta, Vector2.ZERO, 0.0, false)
		return

	if voice_chat != null and character_ik != null:
		character_ik.set_voice_speaking_level(voice_chat.current_voice_level if voice_chat.is_speaking else 0.0)

	if grid_builder != null:
		grid_builder.set_builder_enabled(bound_pilot_seat == null and bound_periscope == null)

	var input_2d := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_backward")
	var vertical := Input.get_axis(&"crouch_or_down", &"jump_or_up")

	if bound_pilot_seat != null:
		# No manche: W/S = avante/ré, A/D = leme esq/dir, Espaço/C = subir/descer
		bound_pilot_seat.set_pilot_inputs(-input_2d.y, -input_2d.x, vertical)
		_forward_pilot_inputs_to_host(-input_2d.y, -input_2d.x, vertical)
		# Mantém move_and_slide ativo com input zero para acompanhar o piso do submarino
		character.step_movement(delta, Vector2.ZERO, 0.0, false)
	elif bound_periscope != null:
		character.step_movement(delta, Vector2.ZERO, 0.0, false)
	else:
		var jump_pressed := Input.is_action_just_pressed(&"jump_or_up")
		character.step_movement(delta, input_2d, vertical, jump_pressed)


func on_bind_pilot_seat(seat: Node) -> void:
	if seat is CraftPilotSeat3D:
		bound_pilot_seat = seat as CraftPilotSeat3D


func on_unbind_pilot_seat(seat: Node) -> void:
	if bound_pilot_seat == seat:
		bound_pilot_seat = null
		_forward_pilot_inputs_to_host(0.0, 0.0, 0.0)


func on_bind_periscope(periscope: Node) -> void:
	if periscope is CraftPeriscope3D:
		bound_periscope = periscope as CraftPeriscope3D


func on_unbind_periscope(periscope: Node) -> void:
	if bound_periscope == periscope:
		bound_periscope = null
		if head_camera != null:
			head_camera.current = true


func _select_hotbar_slot(slot_idx: int) -> void:
	if ray_interactor == null or ray_interactor.hand_holder == null:
		return
	if ray_interactor.hand_holder.select_slot(slot_idx):
		if _is_remote_client():
			var item_sync := _get_item_sync()
			if item_sync != null:
				item_sync.call(&"client_request_select_slot", slot_idx)


func _try_handle_emote_key(keycode: Key) -> bool:
	if character_ik == null or bound_pilot_seat != null:
		return false
	if keycode == KEY_B:
		var chosen := character_ik.cycle_next_hand_emote()
		if chosen != CharacterIKAnimator3D.ActionGesture.NONE:
			_show_hud_notice("Emote: %s" % CharacterIKAnimator3D.get_emote_title(chosen), 1.3)
		return true
	const EMOTE_KEYS := {
		KEY_4: CharacterIKAnimator3D.ActionGesture.EMOTE_WAVE,
		KEY_KP_4: CharacterIKAnimator3D.ActionGesture.EMOTE_WAVE,
		KEY_5: CharacterIKAnimator3D.ActionGesture.EMOTE_THUMBS_UP,
		KEY_KP_5: CharacterIKAnimator3D.ActionGesture.EMOTE_THUMBS_UP,
		KEY_6: CharacterIKAnimator3D.ActionGesture.EMOTE_POINT,
		KEY_KP_6: CharacterIKAnimator3D.ActionGesture.EMOTE_POINT,
		KEY_7: CharacterIKAnimator3D.ActionGesture.EMOTE_SALUTE,
		KEY_KP_7: CharacterIKAnimator3D.ActionGesture.EMOTE_SALUTE,
		KEY_8: CharacterIKAnimator3D.ActionGesture.EMOTE_PEACE,
		KEY_KP_8: CharacterIKAnimator3D.ActionGesture.EMOTE_PEACE,
		KEY_9: CharacterIKAnimator3D.ActionGesture.EMOTE_CHEER,
		KEY_KP_9: CharacterIKAnimator3D.ActionGesture.EMOTE_CHEER,
	}
	if not EMOTE_KEYS.has(keycode):
		return false
	var gesture: int = int(EMOTE_KEYS[keycode])
	if character_ik.trigger_hand_emote(gesture):
		_show_hud_notice("Emote: %s" % CharacterIKAnimator3D.get_emote_title(gesture), 1.3)
	return true


func _show_hud_notice(text: String, duration: float = 1.6) -> void:
	if hud_layer != null and hud_layer.has_method(&"show_transient_notice"):
		hud_layer.call(&"show_transient_notice", text, duration)


func _on_character_jolted(_impulse: Vector3, disarmed: bool) -> void:
	if disarmed and bound_pilot_seat != null:
		bound_pilot_seat.exit_seat()
		_forward_pilot_inputs_to_host(0.0, 0.0, 0.0)
