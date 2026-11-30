@tool
extends EditorPlugin
## Plugin de editor FP IK Animator Studio.
## Adiciona o dock inferior "FP IK Animator" e integra a cena @tool fp_ik_stage.tscn com a selecao 3D do Godot.

const STAGE_SCENE_PATH: String = "res://addons/fp_ik_animator/fp_ik_stage.tscn"

var _dock: FPIKAnimatorDock = null
var _bottom_btn: Button = null


func _enter_tree() -> void:
	_dock = FPIKAnimatorDock.new()
	_dock.request_open_stage.connect(_on_open_stage)
	_dock.request_select_handle.connect(_on_select_handle)
	_dock.request_filesystem_scan.connect(_on_filesystem_scan)
	_bottom_btn = add_control_to_bottom_panel(_dock, "FP IK Animator")
	scene_changed.connect(_on_scene_changed)
	_bind_current_scene_if_stage()


func _exit_tree() -> void:
	if scene_changed.is_connected(_on_scene_changed):
		scene_changed.disconnect(_on_scene_changed)
	if _dock != null:
		remove_control_from_bottom_panel(_dock)
		_dock.queue_free()
		_dock = null
	_bottom_btn = null


func _on_open_stage() -> void:
	if ResourceLoader.exists(STAGE_SCENE_PATH):
		EditorInterface.open_scene_from_path(STAGE_SCENE_PATH)
		call_deferred(&"_bind_current_scene_if_stage")


func _on_scene_changed(scene_root: Node) -> void:
	if _dock == null:
		return
	if scene_root is FPIKStage3D:
		_dock.set_stage(scene_root as FPIKStage3D)
	else:
		_dock.set_stage(null)


func _bind_current_scene_if_stage() -> void:
	var root: Node = EditorInterface.get_edited_scene_root()
	_on_scene_changed(root)


func _on_select_handle(handle_name: String) -> void:
	var root: Node = EditorInterface.get_edited_scene_root()
	if not (root is FPIKStage3D):
		return
	var target: Node = root.get_node_or_null("CameraOrigin/" + handle_name)
	if target == null:
		target = root.get_node_or_null("FingerRig/" + handle_name + "_Anchor/" + handle_name)
	if target == null:
		target = root.get_node_or_null("FingerRig/" + handle_name)
	if target != null:
		var sel: EditorSelection = EditorInterface.get_selection()
		sel.clear()
		sel.add_node(target)


func _on_filesystem_scan() -> void:
	var fs: EditorFileSystem = EditorInterface.get_resource_filesystem()
	if fs != null:
		fs.scan()
