extends Node

const ARROW_FRAMES := [
	preload("res://assets/ui/cursor_normal.png"),
	preload("res://assets/ui/cursor_pressed.png"),
]
const PIXEL_SCALE := 3
# Same six-pixel canvas as the arrow. Outline and slash use its black ink.
const FORBIDDEN := [
	".####.",
	"##ooo#",
	"#o#oo#",
	"#oo#o#",
	"#ooo##",
	".####.",
]
var arrows: Array[Texture2D] = []
var forbidden: Array[Texture2D] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name() == "headless":
		set_process_input(false)
		return
	for frame: Texture2D in ARROW_FRAMES:
		var source := frame.get_image()
		var sign := Image.create_empty(source.get_width(), source.get_height(), false, Image.FORMAT_RGBA8)
		for y in FORBIDDEN.size():
			for x in FORBIDDEN[y].length():
				match FORBIDDEN[y][x]:
					"#": sign.set_pixel(x, y, source.get_pixel(0, 0))
					"o": sign.set_pixel(x, y, source.get_pixel(1, 1))
		arrows.append(_magnify(source))
		forbidden.append(_magnify(sign))
	_sync_pressed()
	get_window().focus_exited.connect(_set_pressed.bind(false))
	get_window().mouse_entered.connect(_sync_pressed)

func _magnify(image: Image) -> Texture2D:
	image.resize(image.get_width() * PIXEL_SCALE, image.get_height() * PIXEL_SCALE, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(image)

func _sync_pressed() -> void:
	_set_pressed(Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_set_pressed(event.pressed)

func _set_pressed(down: bool) -> void:
	var index := int(down)
	Input.set_custom_mouse_cursor(arrows[index], Input.CURSOR_ARROW)
	Input.set_custom_mouse_cursor(arrows[index], Input.CURSOR_POINTING_HAND)
	Input.set_custom_mouse_cursor(forbidden[index], Input.CURSOR_FORBIDDEN, forbidden[index].get_size() * 0.5)

func _exit_tree() -> void:
	if not arrows.is_empty():
		for shape in [Input.CURSOR_ARROW, Input.CURSOR_POINTING_HAND, Input.CURSOR_FORBIDDEN]:
			Input.set_custom_mouse_cursor(null, shape)
