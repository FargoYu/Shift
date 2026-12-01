extends AnimatedSprite2D

const FRAMES := preload("res://assets/characters/mage/popup.tres")
const MAGNIFICATION := 10.0
# The painted window occupies (4, 2) to (39, 23) in each 45 x 30 frame.
const WINDOW_CENTER := Vector2(21.5, 12.5)
const GLITCH_X := [0, 3, -2, 0, 1]
const IDLE_Y := [0, 1, 6, 0, -1]

var close_button := Button.new()
var hint := Label.new()

func _ready() -> void:
	centered = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite_frames = FRAMES
	scale = Vector2.ONE * MAGNIFICATION
	offset = -WINDOW_CENTER
	# Control snaps its local position to pixels before inheriting the 10x scale.
	# Put the half-pixel origin on a Node2D so the controls stay on the art grid.
	var controls := Node2D.new()
	controls.position = -WINDOW_CENTER
	add_child(controls)

	close_button.name = "CloseSpellPopup"
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_button.accessibility_name = "Close spell popup and unlock Shift"
	close_button.position = Vector2(32, 2)
	close_button.scale = Vector2.ONE / MAGNIFICATION
	close_button.size = Vector2(7, 6) * MAGNIFICATION
	close_button.add_theme_stylebox_override(&"normal", StyleBoxEmpty.new())
	var outline := StyleBoxFlat.new()
	outline.draw_center = false
	# The X is 5 x 4 source pixels inside the padded 7 x 6 hit target.
	# Keep one extra screen-space unit inside its edge for fractional scaling.
	outline.set_expand_margin_all(-MAGNIFICATION - 1.0)
	outline.anti_aliasing = false
	outline.set_border_width_all(3)
	outline.border_color = Color.WHITE
	close_button.add_theme_stylebox_override(&"hover", outline)
	var pressed := outline.duplicate() as StyleBoxFlat
	pressed.draw_center = true
	pressed.bg_color = Color(0, 0, 0, 0.24)
	close_button.add_theme_stylebox_override(&"pressed", pressed)
	controls.add_child(close_button)

	hint.text = "CLICK X TO UNLOCK"
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.position = Vector2(5, 16)
	hint.size = Vector2(33, 5) * MAGNIFICATION
	hint.scale = Vector2.ONE / MAGNIFICATION
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override(&"font_size", 22)
	hint.add_theme_color_override(&"font_color", Color("29232e"))
	controls.add_child(hint)

	frame_changed.connect(_align_art)
	animation_finished.connect(_advance_animation)
	play(&"spawn", 2.0)
	_align_art()

func _align_art() -> void:
	# Keep the drawn X under the pointer while the window glitches around it.
	offset = -WINDOW_CENTER
	if animation == &"occupy_button":
		offset.x -= GLITCH_X[frame]
	elif animation == &"idle":
		offset.y -= IDLE_Y[frame]
	var has_close_box := animation in [&"occupy_button", &"idle"] or (animation == &"spawn" and frame == 4)
	close_button.visible = has_close_box
	hint.visible = has_close_box

func _advance_animation() -> void:
	match animation:
		&"spawn": play(&"occupy_button")
		&"occupy_button": play(&"idle")
		&"despawn": queue_free()

func dismiss() -> void:
	play(&"despawn", 3.0)
	_align_art()
