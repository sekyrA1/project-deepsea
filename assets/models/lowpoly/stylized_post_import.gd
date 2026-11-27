@tool
extends EditorScenePostImport


func _post_import(scene: Node) -> Object:
	_patch_materials(scene)
	return scene


func _patch_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.mesh.surface_get_material(s)
				if mat is BaseMaterial3D:
					var bmat := mat as BaseMaterial3D
					bmat.vertex_color_use_as_albedo = true
					bmat.vertex_color_is_srgb = false
					if bmat.resource_name.begins_with("ST_Glass") or bmat.albedo_color.a < 0.99:
						bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for c in node.get_children():
		_patch_materials(c)
