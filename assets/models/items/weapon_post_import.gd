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
					if bmat.resource_name.begins_with("ST_Glass") or bmat.albedo_color.a < 0.99:
						bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						bmat.cull_mode = BaseMaterial3D.CULL_BACK
						bmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
						if bmat.resource_name == "ST_Glass_CyanPlastic":
							bmat.render_priority = 2
							bmat.emission_energy_multiplier *= 0.45
						elif bmat.resource_name in ["ST_Glass_WaterLiquid", "ST_Glass_WaterMeniscus", "ST_Glass_AirBubbles"]:
							bmat.render_priority = 1
						else:
							bmat.render_priority = 0
							bmat.emission_energy_multiplier *= 0.45
	for c in node.get_children():
		_patch_materials(c)
