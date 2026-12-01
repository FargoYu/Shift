extends Control
## Draw the artist's horizontal beat cells and three-frame input cursor.
const Rules = preload("res://scripts/battle_rules.gd")
const ATLAS = preload("res://assets/ui/rhythm_atlas.png")
const DIGITS = preload("res://assets/fonts/shift_pixel.tres")
const CELL_Y := [68, 57, 46, 35, 35, 46, 57, 68]
const INK := Color("29232e")
const ACCEPT := Color("ace481")
const REJECT := Color("ffdfd4")
var equipped_icon: Texture2D
const STEP := 110.0
const CELL_WIDTH := 94.0
const FLASH_SECONDS := 0.24
const FRAME_SECONDS := 0.08
const CAPTION_SECONDS := 0.68

var window_slot := -1
var current_slot := -1
var flash_slot := -1
var hit := false
var flash_time := -INF
var clock := 0.0
var phase := 0.0
var accepting_input := false
var committed_slot := -1
var caption := ""
var caption_slot := -1
var caption_accepted := false
var caption_age := 0.0

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)

func clear_cursor(clear_judgment := true) -> void:
	current_slot = -1
	window_slot = -1
	flash_slot = -1
	flash_time = -INF
	committed_slot = -1
	accepting_input = false
	if clear_judgment:
		caption = ""
		set_process(false)
	queue_redraw()

func advance(now: float, round_start: float, available: bool, tolerance: float, beat_seconds: float) -> void:
	clock = now
	current_slot = Rules.timeline_slot(now, round_start, beat_seconds)
	phase = (now - round_start - beat_seconds) / beat_seconds
	accepting_input = available
	window_slot = -1
	if available:
		var choice := Rules.input_choice(now, round_start, tolerance, beat_seconds)
		for slot in Rules.ACTION_SLOTS:
			if choice == Rules.choice_for_slot(slot):
				window_slot = slot
				break
	if now - flash_time >= FLASH_SECONDS:
		flash_slot = -1
	queue_redraw()

func flash(success: bool) -> void:
	if current_slot < 0:
		return
	# Early presses may belong to the next target beat.
	flash_slot = window_slot if window_slot >= 0 else clampi(roundi(phase), 0, Rules.INPUT_BEATS - 1)
	flash_time = clock
	hit = success
	if success:
		window_slot = -1
		accepting_input = false
	queue_redraw()

func show_judgment(text: String, accepted := false) -> void:
	caption = text
	caption_accepted = accepted
	caption_slot = -1
	if current_slot >= 0:
		caption_slot = flash_slot if flash_time == clock and flash_slot >= 0 else clampi(roundi(phase), 0, Rules.INPUT_BEATS - 1)
	if accepted:
		committed_slot = caption_slot
	caption_age = 0.0
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	# The music clock stops updating the strip during resolution.
	caption_age += delta
	if caption_age >= CAPTION_SECONDS:
		caption = ""
		set_process(false)
	queue_redraw()

func _draw() -> void:
	for i in range(Rules.INPUT_BEATS):
		var region := Rect2(3, CELL_Y[i], 30, 9)
		if i == flash_slot:
			region.position = Vector2(37, 46 if hit else 57)
		var cell := Rect2(Vector2(i * STEP, 12) + _cell_offset(i), Vector2(CELL_WIDTH, 32))
		draw_texture_rect_region(ATLAS, cell, region)
		# The five ink rows of each digit share a baseline at 24 px.
		draw_string(DIGITS, cell.position + Vector2(0, 22), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, cell.size.x, 24, INK)
		var cue := cell.position + Vector2(65, 10)
		match Rules.choice_for_slot(i):
			Rules.Choice.MOVE_LEFT: _arrow(cue, true)
			Rules.Choice.MOVE_RIGHT: _arrow(cue, false)
			Rules.Choice.SWITCH:
				_arrow(cue + Vector2(-2, -5), false)
				_arrow(cue + Vector2(2, 5), true)
			Rules.Choice.USE:
				if equipped_icon != null:
					draw_texture_rect(equipped_icon, Rect2(cue - Vector2(3, 3), Vector2(18, 18)), false)
		if i == window_slot:
			var width := roundf(lerpf(32, CELL_WIDTH, 1.0 - minf(absf(phase - i), 1.0)))
			draw_rect(Rect2(cell.get_center().x - roundf(width * 0.5), cell.end.y + 3, width, 3), Color("416b5d"))
		elif i == committed_slot:
			draw_rect(Rect2(cell.get_center().x - 13, cell.end.y + 4, 26, 4), INK)
			draw_rect(Rect2(cell.get_center().x - 11, cell.end.y + 4, 22, 2), ACCEPT)
	if not caption.is_empty():
		_draw_caption()
	if current_slot < 0:
		return

	# The artist's third frame is the steady pair of arrows. Play the
	# three-frame pulse once when an input receives a judgment.
	var source_x := 109
	var frame := 2
	if flash_slot >= 0:
		source_x = 98 if hit else 86
		frame = clampi(floori((clock - flash_time) / FRAME_SECONDS), 0, 2)
	var frame_y: int = [4, 33, 60][frame]
	var frame_h := 22 if frame == 1 else 24
	var x := clampf(phase * STEP + CELL_WIDTH * 0.5, 0, 7 * STEP + CELL_WIDTH)
	var cursor_rect := Rect2(roundf(x) - 8, 28 - frame_h, 16, frame_h * 2)
	draw_texture_rect_region(ATLAS, cursor_rect, Rect2(source_x, frame_y, 8, frame_h))

func _cell_offset(slot: int) -> Vector2:
	if slot == flash_slot:
		var t := clampf((clock - flash_time) / FLASH_SECONDS, 0, 1)
		if hit:
			return Vector2(0, -roundf((4.0 + 13.0 * sin(PI * t)) * (1.0 - t)))
		return Vector2(roundf(6.0 * cos(3.0 * PI * t) * (1.0 - t)), 0)
	if accepting_input and current_slot >= 0 and slot in Rules.ACTION_SLOTS:
		var lift := 1.0 - smoothstep(0.0, 0.65, absf(phase - slot))
		return Vector2(0, -roundf(5.0 * lift))
	return Vector2.ZERO

func _draw_caption() -> void:
	var strip_width := (Rules.INPUT_BEATS - 1) * STEP + CELL_WIDTH
	var width := DIGITS.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 16
	var center := caption_slot * STEP + CELL_WIDTH * 0.5 if caption_slot >= 0 else strip_width * 0.5
	var x := roundf(clampf(center - width * 0.5, 0, strip_width - width))
	var y := -33.0 - roundf(6.0 * smoothstep(0, 0.1, caption_age))
	var alpha := 1.0 - smoothstep(CAPTION_SECONDS - 0.14, CAPTION_SECONDS, caption_age)
	draw_rect(Rect2(x + 2, y + 2, width, 20), Color(INK, alpha))
	draw_rect(Rect2(x, y, width, 20), Color(ACCEPT if caption_accepted else REJECT, alpha))
	draw_string(DIGITS, Vector2(x, y + 15), caption, HORIZONTAL_ALIGNMENT_CENTER, width, 16, Color(INK, alpha))

func _arrow(at: Vector2, left: bool) -> void:
	draw_set_transform(at + Vector2(15 if left else 0, -2), 0, Vector2(-1 if left else 1, 1))
	draw_string(DIGITS, Vector2(0, 18), "→", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, INK)
	draw_set_transform(Vector2.ZERO)
