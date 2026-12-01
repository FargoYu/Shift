extends BaseButton
## Both rows share the menu artist's frames. The locked inventory tile plays
## the supplied seven-frame reveal once before showing the equipped item.
const TILES = preload("res://assets/ui/loadout/tiles.png")
const UNLOCK = preload("res://assets/ui/loadout/unlock.png")
const FRAME_TIME := 0.12
enum Tile { SLOT, INVENTORY, SELECTED, LOCKED, EXPANDED }

var item_texture: Texture2D
var item_name := ""
var slot_number := 0
var locked := false
var selected := false
var unlocking := false
var elapsed := 0.0

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	focus_mode = Control.FOCUS_NONE
	if slot_number == 0:
		action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	set_process(false)

func set_card_state(is_locked: bool, is_selected: bool) -> void:
	locked = is_locked
	selected = is_selected
	queue_redraw()

func play_selection(first_unlock := false) -> void:
	if unlocking:
		return
	unlocking = first_unlock
	elapsed = 0.0
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	elapsed += delta
	var duration := FRAME_TIME * (7 if unlocking else 1)
	if elapsed >= duration:
		set_process(false)
		unlocking = false
	queue_redraw()

func _draw() -> void:
	var inventory := slot_number == 0
	var center := Vector2(roundf(size.x / 2.0), 43 if inventory else 59)
	var font := get_theme_font("font", "Label")
	if inventory:
		draw_string(font, Vector2(-6, 99), item_name, HORIZONTAL_ALIGNMENT_CENTER, size.x + 12, 16, Color("414c45"))
	else:
		draw_string(font, Vector2(center.x - 39, 13), "%02d" % slot_number, HORIZONTAL_ALIGNMENT_LEFT, 52, 16, Color("414c45"))
	if unlocking:
		var frame := mini(6, floori(elapsed / FRAME_TIME))
		# Show the press at full size immediately, then settle into the drawn reveal.
		var zoom := 1.0 + 0.15 * (1.0 - minf(elapsed / FRAME_TIME, 1.0))
		var extent := (Vector2(78, 81) * zoom).round()
		var at := (center - Vector2(extent.x * 0.5, extent.y * 13.0 / 27.0)).round()
		draw_texture_rect_region(UNLOCK, Rect2(at, extent), Rect2(26 * frame, 0, 26, 27))
		if frame == 6:
			draw_texture_rect(item_texture, Rect2(center - Vector2(24, 24), Vector2(48, 48)), false)
		return
	var tile := Tile.INVENTORY if inventory else Tile.SLOT
	if locked:
		tile = Tile.LOCKED
	elif not inventory and get_draw_mode() == BaseButton.DRAW_PRESSED:
		tile = Tile.EXPANDED
	elif selected:
		tile = Tile.EXPANDED if is_processing() else Tile.SELECTED
	draw_texture_rect_region(TILES, Rect2(center - Vector2(45, 45), Vector2(90, 90)), Rect2(tile * 30, 0, 30, 30))
	if not locked:
		draw_texture_rect(item_texture, Rect2(center - Vector2(24, 24), Vector2(48, 48)), false)
