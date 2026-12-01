extends ColorRect

signal retry_requested
signal setup_requested
signal resume_requested

const BANNERS = preload("res://assets/ui/results/banners.png")
const BUTTONS = preload("res://assets/ui/results/buttons.png")
const PAUSE_ART = preload("res://assets/ui/results/pause.png")
const ButtonMotion = preload("res://scripts/button_motion.gd")
const PIXEL_SCALE := 4
static var pressed_faces: Dictionary[Rect2i, Texture2D] = {}

var banner := TextureRect.new()
var resume := TextureButton.new()
var retry := TextureButton.new()
var proceed := TextureButton.new()
var pause_menu := false
var confirm_tween: Tween
var entrance_tween: Tween

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	size = Vector2(960, 640)
	color = Color(0.08, 0.09, 0.12, 0.58)
	z_index = 10
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.size = Vector2(82, 32) * PIXEL_SCALE
	add_child(banner)
	for item in [resume, retry, proceed]:
		item.ignore_texture_size = true
		item.stretch_mode = TextureButton.STRETCH_SCALE
		item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		item.focus_mode = Control.FOCUS_ALL
		add_child(item)
		ButtonMotion.attach(item)
		item.pressed.connect(_confirm.bind(item))
	resume.hide()
	visibility_changed.connect(_cancel_on_hide)
	hide()

func _region(sheet: Texture2D, rect: Rect2i) -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = sheet
	texture.region = rect
	return texture

func present(ending: String) -> void:
	pause_menu = false
	resume.hide()
	var win := ending == "VICTORY"
	var title_row := 0 if win else (2 if ending == "DRAW" else 1)
	banner.texture = _region(BANNERS, Rect2i(0, title_row * 32, 82, 32))
	banner.accessibility_name = ending
	banner.size = banner.texture.get_size() * PIXEL_SCALE
	var retry_rect := Rect2i(5, 16, 41, 19) if win else Rect2i(1, 85, 41, 19)
	var proceed_rect := Rect2i(52, 16, 35, 19) if win else Rect2i(44, 85, 47, 19)
	var row_step := 21 if win else 22
	_set_button(retry, retry_rect, row_step, "Retry with current loadout")
	_set_button(proceed, proceed_rect, row_step, "Edit loadout for next duel" if win else "Return to loadout")
	_show_menu(proceed, win)

func present_pause(in_campaign: bool) -> void:
	pause_menu = true
	resume.show()
	banner.texture = _region(PAUSE_ART, Rect2i(0, 0, 100, 32))
	banner.size = banner.texture.get_size() * PIXEL_SCALE
	banner.accessibility_name = "Pause"
	_set_button(resume, Rect2i(0, 33, 47, 19), 20, "Resume duel", PAUSE_ART)
	_set_button(retry, Rect2i(1, 85, 41, 19), 22, "Retry with current loadout")
	var exit_rect := Rect2i(48, 33, 35, 19) if in_campaign else Rect2i(84, 33, 53, 19)
	_set_button(proceed, exit_rect, 20, "Return to map" if in_campaign else "Return to loadout", PAUSE_ART)
	_show_menu(resume, false)

func _show_menu(initial_focus: TextureButton, win: bool) -> void:
	if confirm_tween:
		confirm_tween.kill()
		confirm_tween = null
	if entrance_tween:
		entrance_tween.kill()
	_center_art()
	show()
	initial_focus.grab_focus(true)
	banner.pivot_offset = banner.size * 0.5
	banner.scale = Vector2(0.82, 0.82) if win else Vector2(1.14, 1.14)
	self_modulate.a = 0.25
	entrance_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	entrance_tween.tween_property(self, "self_modulate:a", 1.0, 0.20)
	entrance_tween.parallel().tween_property(banner, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)

func fit_field(field: Vector2, offset: Vector2) -> void:
	position = -offset
	size = field
	_center_art()

func _center_art() -> void:
	banner.position = ((size - banner.size) * 0.5 - Vector2(0, 48)).round()
	var row_width := retry.size.x + proceed.size.x + 12.0
	if pause_menu:
		row_width += resume.size.x + 12.0
	var left := Vector2(roundf((size.x - row_width) * 0.5), roundf(size.y * 0.5 + 28))
	if pause_menu:
		resume.position = left
		left.x += resume.size.x + 12.0
	retry.position = left
	proceed.position = retry.position + Vector2(retry.size.x + 12, 0)

func _set_button(item: TextureButton, rect: Rect2i, step: int, hint: String, sheet := BUTTONS) -> void:
	item.disabled = false
	item.size = Vector2(rect.size * PIXEL_SCALE)
	item.tooltip_text = hint
	item.accessibility_name = hint
	item.texture_normal = _region(sheet, rect)
	rect.position.y += step
	item.texture_hover = _region(sheet, rect)
	if sheet == PAUSE_ART:
		rect.position.y += step
		item.texture_pressed = _region(sheet, rect)
	else:
		item.texture_pressed = _pressed_face(rect, step)

func _pressed_face(hover: Rect2i, step: int) -> Texture2D:
	if not pressed_faces.has(hover):
		# The supplied pressed frame is an empty white plate. Carry over the
		# artist's pixel lettering in dark ink so a held button stays readable.
		var sheet := BUTTONS.get_image()
		var face := sheet.get_region(Rect2i(hover.position + Vector2i(0, step), hover.size))
		for y in range(4, hover.size.y - 4):
			for x in range(4, hover.size.x - 4):
				var glyph := sheet.get_pixelv(hover.position + Vector2i(x, y))
				if minf(glyph.r, minf(glyph.g, glyph.b)) > 0.92:
					face.set_pixel(x, y, Color("#503e4a"))
		pressed_faces[hover] = ImageTexture.create_from_image(face)
	return pressed_faces[hover]

func _confirm(item: TextureButton) -> void:
	if not item.is_visible_in_tree() or item.disabled:
		return
	_lock_buttons(item)
	confirm_tween = create_tween()
	confirm_tween.tween_interval(0.085)
	confirm_tween.tween_callback(item.set_texture_disabled.bind(item.texture_hover))
	confirm_tween.tween_interval(0.065)
	if item == resume:
		confirm_tween.tween_callback(resume_requested.emit)
	elif item == retry:
		confirm_tween.tween_callback(retry_requested.emit)
	else:
		confirm_tween.tween_callback(setup_requested.emit)

func _lock_buttons(item: TextureButton) -> void:
	for choice in [resume, retry, proceed]:
		choice.release_focus()
		choice.texture_disabled = choice.texture_pressed if choice == item else choice.texture_normal
		choice.disabled = true

func _input(event: InputEvent) -> void:
	if not pause_menu or not is_visible_in_tree() or not event.is_action(&"ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if event.is_action_pressed(&"ui_cancel") and not resume.disabled:
		_lock_buttons(resume)
		resume_requested.emit()

func _cancel_on_hide() -> void:
	if is_visible_in_tree():
		return
	pause_menu = false
	if entrance_tween:
		entrance_tween.kill()
		entrance_tween = null
	if confirm_tween:
		confirm_tween.kill()
		confirm_tween = null
