class_name RadarDisplayControl
extends Control
## Widget HUD circular de Radar Sonar desenhado proceduralmente via _draw().

@export var scanner: SonarScanner3D

var _info_label: Label


func _ready() -> void:
	custom_minimum_size = Vector2(184, 212)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_info_label = Label.new()
	_info_label.position = Vector2(0, 174)
	_info_label.size = Vector2(184, 38)
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info_label.add_theme_font_size_override(&"font_size", 11)
	add_child(_info_label)


func _process(_delta: float) -> void:
	if scanner != null and not is_instance_valid(scanner):
		scanner = null
	queue_redraw()
	if _info_label != null and scanner != null:
		var counts := scanner.last_counts
		var interf_tag: String = " | INTERF." if scanner.biome_interference >= 0.15 else ""
		_info_label.text = "[R] %s | %dm%s\nLoot:%d | Inim:%d | Mina:%d" % [
			scanner.get_filter_label(),
			int(scanner.get_effective_range()),
			interf_tag,
			int(counts.get("loot", 0)),
			int(counts.get("enemy", 0)) + int(counts.get("boss", 0)),
			int(counts.get("hazard", 0)),
		]


func _draw() -> void:
	var radius := 78.0
	var center := Vector2(size.x * 0.5, 86.0)

	# Fundo circular abissal e borda
	draw_circle(center, radius + 3.0, Color(0.02, 0.08, 0.11, 0.85))
	draw_arc(center, radius + 2.0, 0.0, TAU, 48, Color(0.18, 0.78, 0.72, 0.9), 2.0)
	draw_arc(center, radius * 0.66, 0.0, TAU, 36, Color(0.14, 0.52, 0.5, 0.4), 1.0)
	draw_arc(center, radius * 0.33, 0.0, TAU, 28, Color(0.14, 0.52, 0.5, 0.4), 1.0)
	draw_line(center + Vector2(-radius, 0), center + Vector2(radius, 0), Color(0.14, 0.52, 0.5, 0.35), 1.0)
	draw_line(center + Vector2(0, -radius), center + Vector2(0, radius), Color(0.14, 0.52, 0.5, 0.35), 1.0)

	if scanner != null:
		var sweep_dir := Vector2(sin(scanner.sweep_angle_rad), -cos(scanner.sweep_angle_rad))
		draw_line(center, center + sweep_dir * radius, Color(0.28, 1.0, 0.82, 0.75), 2.0)

		for blip in scanner.last_blips:
			var np: Vector2 = blip.get("norm_pos", Vector2.ZERO)
			var screen_pos := center + np * radius
			var cat: String = str(blip.get("category", "loot"))
			var col := _color_for_category(cat)
			match cat:
				"boss":
					draw_circle(screen_pos, 6.0, col)
					draw_arc(screen_pos, 9.0, 0.0, TAU, 16, col, 1.5)
				"waypoint":
					var pts := PackedVector2Array([
						screen_pos + Vector2(0, -6),
						screen_pos + Vector2(6, 0),
						screen_pos + Vector2(0, 6),
						screen_pos + Vector2(-6, 0),
					])
					draw_colored_polygon(pts, col)
				"enemy":
					draw_circle(screen_pos, 4.5, col)
				"hazard":
					draw_line(screen_pos + Vector2(-3.5, -3.5), screen_pos + Vector2(3.5, 3.5), col, 2.0)
					draw_line(screen_pos + Vector2(-3.5, 3.5), screen_pos + Vector2(3.5, -3.5), col, 2.0)
				_:
					draw_rect(Rect2(screen_pos - Vector2(3, 3), Vector2(6, 6)), col, true)

		if scanner.biome_interference > 0.05:
			var t_sec: float = float(Time.get_ticks_msec()) * 0.001
			var static_lines: int = int(round(scanner.biome_interference * 8.0))
			for s_idx: int in range(static_lines):
				var ang: float = fmod(t_sec * (2.7 + float(s_idx) * 1.13) + float(s_idx) * 1.7, TAU)
				var r0: float = radius * (0.2 + 0.65 * absf(sin(t_sec * 3.1 + float(s_idx) * 2.1)))
				var r1: float = minf(radius, r0 + 14.0)
				var d := Vector2(cos(ang), sin(ang))
				draw_line(center + d * r0, center + d * r1, Color(0.35, 0.92, 1.0, 0.25 + scanner.biome_interference * 0.35), 1.5)

	# Seta central representando a direção do jogador / submarino
	var arrow := PackedVector2Array([
		center + Vector2(0, -6),
		center + Vector2(4.5, 5),
		center + Vector2(-4.5, 5),
	])
	draw_colored_polygon(arrow, Color(0.85, 0.98, 1.0, 0.95))


func _color_for_category(cat: String) -> Color:
	match cat:
		"boss":
			return Color(1.0, 0.25, 0.75, 1.0)
		"enemy":
			return Color(1.0, 0.32, 0.22, 1.0)
		"hazard":
			return Color(1.0, 0.78, 0.16, 1.0)
		"waypoint":
			return Color(0.28, 1.0, 0.56, 1.0)
		_:
			return Color(0.32, 0.92, 1.0, 1.0)
