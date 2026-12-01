extends RefCounted

const ButtonMotion = preload("res://scripts/button_motion.gd")
const PIXEL_SCALE := 4
const FRAME_MARGIN := 3 * PIXEL_SCALE
const RIM_COLOR := Color("#b5adc2")

static var _styles: Dictionary[StringName, StyleBoxTexture] = {}

static func create(title: String, font_size := 16) -> Button:
	if _styles.is_empty():
		_styles[&"normal"] = _frame(RIM_COLOR, Color.BLACK)
		_styles[&"hover"] = _frame(Color.WHITE, Color.BLACK)
		_styles[&"pressed"] = _frame(Color.WHITE, Color("#292436"))
		_styles[&"disabled"] = _styles[&"normal"]
		_styles[&"focus"] = _styles[&"hover"].duplicate() as StyleBoxTexture
		_styles[&"focus"].draw_center = false
	var button := Button.new()
	button.name = title
	button.text = title
	button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", font_size)
	for state in _styles:
		button.add_theme_stylebox_override(state, _styles[state])
	for color in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		button.add_theme_color_override(color, Color.WHITE)
	button.add_theme_color_override(&"font_disabled_color", RIM_COLOR)
	ButtonMotion.attach(button)
	return button

static func _frame(rim: Color, fill: Color) -> StyleBoxTexture:
	# Match the map's original Bag art with an outer pixel and a two-pixel inset rim.
	var image := Image.create_empty(7, 7, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLACK)
	image.fill_rect(Rect2i(1, 1, 5, 5), rim)
	for corner in [Vector2i(1, 1), Vector2i(4, 1), Vector2i(1, 4), Vector2i(4, 4)]:
		image.fill_rect(Rect2i(corner, Vector2i(2, 2)), Color.WHITE)
	image.set_pixel(3, 3, fill)
	image.resize(7 * PIXEL_SCALE, 7 * PIXEL_SCALE, Image.INTERPOLATE_NEAREST)
	var style := StyleBoxTexture.new()
	style.texture = ImageTexture.create_from_image(image)
	style.set_texture_margin_all(FRAME_MARGIN)
	return style
