@tool
class_name FPIKTimelineWidget
extends Control
## Dope Sheet customizada para o FP IK Animator Studio.
## Suporta scrubbing de playhead, selecao/arrasto de keyframes com snap por FPS e marcadores de eventos.

signal time_scrubbed(new_time: float)
signal keyframe_selected(idx: int)
signal keyframe_moved(idx: int, new_time: float)
signal keyframe_delete_requested(idx: int)
signal event_selected(idx: int)

const HEADER_W: float = 128.0
const RULER_H: float = 24.0
const ROW_H: float = 28.0

var clip: FPIKAnimationClip = null:
	set(v):
		clip = v
		selected_key_idx = -1
		selected_event_idx = -1
		queue_redraw()

var playhead_time: float = 0.0:
	set(v):
		playhead_time = maxf(0.0, v)
		queue_redraw()

var selected_key_idx: int = -1
var selected_event_idx: int = -1
var snap_to_fps: bool = true

var _dragging_playhead: bool = false
var _dragging_key_idx: int = -1


func _init() -> void:
	custom_minimum_size = Vector2(420.0, RULER_H + ROW_H * 3.0 + 10.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func _get_duration() -> float:
	if clip == null:
		return 1.0
	return maxf(clip.duration_sec, 0.1)


func _time_to_x(t: float) -> float:
	var track_w: float = maxf(size.x - HEADER_W - 18.0, 60.0)
	return HEADER_W + (clampf(t, 0.0, _get_duration()) / _get_duration()) * track_w


func _x_to_time(x: float) -> float:
	var track_w: float = maxf(size.x - HEADER_W - 18.0, 60.0)
	var raw_t: float = clampf((x - HEADER_W) / track_w, 0.0, 1.0) * _get_duration()
	if snap_to_fps and clip != null and clip.fps > 0:
		var step: float = 1.0 / float(clip.fps)
		raw_t = roundf(raw_t / step) * step
	return clampf(raw_t, 0.0, _get_duration())


func _gui_input(event: InputEvent) -> void:
	if clip == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var p: Vector2 = mb.position
				if p.x < HEADER_W:
					return
				# Checa clique em keyframe (linha 0: Pose IK)
				var pose_row_y: float = RULER_H + ROW_H * 0.5
				if absf(p.y - pose_row_y) <= 13.0:
					for i: int in range(clip.keyframes.size()):
						var kx: float = _time_to_x(float(clip.keyframes[i].get("time", 0.0)))
						if absf(p.x - kx) <= 9.0:
							selected_key_idx = i
							selected_event_idx = -1
							_dragging_key_idx = i
							keyframe_selected.emit(i)
							playhead_time = float(clip.keyframes[i].get("time", 0.0))
							time_scrubbed.emit(playhead_time)
							queue_redraw()
							return
				# Checa clique em evento (linha 1: Eventos)
				var ev_row_y: float = RULER_H + ROW_H * 1.5
				if absf(p.y - ev_row_y) <= 13.0:
					for j: int in range(clip.events.size()):
						var ex: float = _time_to_x(float(clip.events[j].get("time", 0.0)))
						if absf(p.x - ex) <= 9.0:
							selected_event_idx = j
							selected_key_idx = -1
							event_selected.emit(j)
							playhead_time = float(clip.events[j].get("time", 0.0))
							time_scrubbed.emit(playhead_time)
							queue_redraw()
							return
				# Caso contrario faz scrub da agulha
				_dragging_playhead = true
				playhead_time = _x_to_time(p.x)
				time_scrubbed.emit(playhead_time)
			else:
				_dragging_playhead = false
				if _dragging_key_idx >= 0:
					_dragging_key_idx = -1
					clip.sort_tracks()
					queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var p2: Vector2 = mb.position
			var pose_row_y2: float = RULER_H + ROW_H * 0.5
			if absf(p2.y - pose_row_y2) <= 13.0:
				for i: int in range(clip.keyframes.size()):
					var kx2: float = _time_to_x(float(clip.keyframes[i].get("time", 0.0)))
					if absf(p2.x - kx2) <= 9.0:
						keyframe_delete_requested.emit(i)
						return

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_key_idx >= 0 and _dragging_key_idx < clip.keyframes.size():
			var nt: float = _x_to_time(mm.position.x)
			clip.keyframes[_dragging_key_idx]["time"] = nt
			playhead_time = nt
			keyframe_moved.emit(_dragging_key_idx, nt)
			time_scrubbed.emit(nt)
			queue_redraw()
		elif _dragging_playhead:
			playhead_time = _x_to_time(mm.position.x)
			time_scrubbed.emit(playhead_time)


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var dur: float = _get_duration()
	var w: float = size.x
	var h: float = size.y

	# Fundo
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.08, 0.095, 0.115, 1.0))
	draw_rect(Rect2(0.0, 0.0, HEADER_W, h), Color(0.11, 0.13, 0.16, 1.0))
	draw_rect(Rect2(HEADER_W, 0.0, w - HEADER_W, RULER_H), Color(0.10, 0.12, 0.15, 1.0))

	# Linhas de faixas
	var row_labels: PackedStringArray = ["Pose IK (L/R)", "Eventos", "Blend / Mask"]
	for r: int in range(row_labels.size()):
		var ry: float = RULER_H + float(r) * ROW_H
		var row_col: Color = Color(0.09, 0.11, 0.135, 1.0) if r % 2 == 0 else Color(0.075, 0.09, 0.11, 1.0)
		draw_rect(Rect2(HEADER_W, ry, w - HEADER_W, ROW_H), row_col)
		draw_line(Vector2(0.0, ry), Vector2(w, ry), Color(0.18, 0.22, 0.27, 1.0), 1.0)
		draw_string(font, Vector2(10.0, ry + 18.0), row_labels[r], HORIZONTAL_ALIGNMENT_LEFT, HEADER_W - 14.0, 12, Color(0.82, 0.88, 0.94, 1.0))

	# Regua de tempo e grid
	var steps: int = 10
	for s: int in range(steps + 1):
		var t_mark: float = (float(s) / float(steps)) * dur
		var tx: float = _time_to_x(t_mark)
		draw_line(Vector2(tx, RULER_H - 7.0), Vector2(tx, h), Color(0.16, 0.20, 0.25, 0.8), 1.0)
		draw_string(font, Vector2(tx + 3.0, 16.0), "%.2fs" % t_mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.65, 0.72, 0.80, 1.0))

	# Keyframes da Pose IK
	if clip != null:
		var ky: float = RULER_H + ROW_H * 0.5
		for i: int in range(clip.keyframes.size()):
			var kt: float = float(clip.keyframes[i].get("time", 0.0))
			var kx: float = _time_to_x(kt)
			var is_sel: bool = (i == selected_key_idx)
			var col: Color = Color(1.0, 0.82, 0.22, 1.0) if is_sel else Color(0.18, 0.88, 1.0, 1.0)
			_draw_diamond(Vector2(kx, ky), 7.0 if is_sel else 5.5, col)

		# Eventos
		var ey: float = RULER_H + ROW_H * 1.5
		for j: int in range(clip.events.size()):
			var et: float = float(clip.events[j].get("time", 0.0))
			var ex: float = _time_to_x(et)
			var is_esel: bool = (j == selected_event_idx)
			var ecol: Color = Color(1.0, 0.42, 0.22, 1.0) if is_esel else Color(1.0, 0.72, 0.24, 1.0)
			_draw_diamond(Vector2(ex, ey), 6.5 if is_esel else 5.0, ecol)
			var ename: String = String(clip.events[j].get("event_name", &"ev"))
			draw_string(font, Vector2(ex + 8.0, ey + 4.0), ename, HORIZONTAL_ALIGNMENT_LEFT, 90.0, 11, ecol)

		# Barra de resumo de Blend In/Out na linha 2
		var by: float = RULER_H + ROW_H * 2.0 + 6.0
		var bh: float = ROW_H - 12.0
		var x0: float = _time_to_x(0.0)
		var xin: float = _time_to_x(minf(clip.default_blend_in, dur))
		var xout: float = _time_to_x(maxf(0.0, dur - clip.default_blend_out))
		var x1: float = _time_to_x(dur)
		draw_rect(Rect2(x0, by, maxf(1.0, xin - x0), bh), Color(0.22, 0.78, 0.42, 0.55))
		draw_rect(Rect2(xout, by, maxf(1.0, x1 - xout), bh), Color(0.92, 0.42, 0.26, 0.55))

	# Agulha (Playhead)
	var px: float = _time_to_x(playhead_time)
	draw_line(Vector2(px, 0.0), Vector2(px, h), Color(1.0, 0.26, 0.26, 0.95), 2.0)
	_draw_diamond(Vector2(px, 8.0), 5.0, Color(1.0, 0.26, 0.26, 1.0))


func _draw_diamond(center: Vector2, r: float, col: Color) -> void:
	var pts: PackedVector2Array = PackedVector2Array([
		center + Vector2(0.0, -r),
		center + Vector2(r, 0.0),
		center + Vector2(0.0, r),
		center + Vector2(-r, 0.0),
	])
	draw_colored_polygon(pts, col)
