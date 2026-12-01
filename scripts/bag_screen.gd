extends Control

const ART := "res://assets/ui/"
const BAG_TILES = preload("res://assets/ui/inventory/bag_slots.png")
const BAG_LAYOUT = preload("res://assets/ui/inventory/layout_base.png")
const PixelMenuButton = preload("res://scripts/pixel_menu_button.gd")
const ButtonMotion = preload("res://scripts/button_motion.gd")
const Progress = preload("res://scripts/campaign_state.gd")
const W = preload("res://scripts/battle_rules.gd").Weapon
const BODY_SIZE := 24
const SLOT_ICON_ORIGIN := Vector2(20, 20)
const INVENTORY_COLUMNS := 5
const INVENTORY_ORDER := [W.SWORD, W.SHIELD, W.GREATSWORD, W.RAPIER, W.BOW,
	W.CROSSBOW, W.STUN_SHIELD, W.STAFF, W.SWAP_STAFF, W.MEDKIT]
const STAGE_HINTS := [
	"Guard the loaded bolt.",
	"Use a heavy hit on the buckler.",
	"Fire while the heavy shield is down.",
	"Swing a sword to reflect a spell.",
	"Watch your mirror's five slots.",
]
var view
var battle
var description: Label
var slots: Array[TextureButton] = []
var items: Array[TextureButton] = []
var portrait: TextureRect
var showing_player := false
var portrait_tw: Tween
var slot_tweens: Array[Tween] = []
var denied_tile: TextureButton
var denied_tween: Tween
var loadout_frame := _region(BAG_TILES, Rect2(7, 10, 26, 26))
var selected_loadout_frame := _region(BAG_TILES, Rect2(7, 45, 26, 26))
var inventory_frame := _region(BAG_TILES, Rect2(7, 108, 26, 26))
var selected_inventory_frame := _region(BAG_TILES, Rect2(7, 73, 26, 26))
var locked_frame := _region(BAG_TILES, Rect2(119, 41, 26, 26))

func _picture(tex: Texture2D, rect: Rect2, parent: Control) -> TextureRect:
	var image := TextureRect.new()
	image.texture = tex
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.position = rect.position
	image.size = rect.size
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(image)
	return image

func _tile(at: Vector2, title: String, callback: Callable, available := true) -> TextureButton:
	var zone := TextureButton.new()
	zone.position = at
	zone.size = Vector2(104, 104)
	zone.accessibility_name = title
	zone.tooltip_text = title
	zone.focus_mode = Control.FOCUS_ALL
	zone.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if available else Control.CURSOR_FORBIDDEN
	zone.ignore_texture_size = true
	zone.stretch_mode = TextureButton.STRETCH_SCALE
	zone.pressed.connect(callback)
	add_child(zone)
	_picture(null, Rect2(SLOT_ICON_ORIGIN, Vector2(64, 64)), zone)
	if available:
		ButtonMotion.attach(zone)
	else:
		# Locked equipment remains inspectable by keyboard.
		zone.draw.connect(func():
			if zone.has_focus(true):
				zone.draw_rect(Rect2(Vector2(4, 4), zone.size - Vector2(8, 8)), Color("#e2d6c2"), false, 3))
	return zone

func _menu_button(rect: Rect2, title: String, hint: String, callback: Callable) -> Button:
	var button := PixelMenuButton.create(title, 32)
	button.position = rect.position
	button.size = rect.size
	button.tooltip_text = hint
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(callback)
	add_child(button)
	return button

func _region(atlas: Texture2D, rect: Rect2) -> AtlasTexture:
	var tex := AtlasTexture.new()
	tex.atlas = atlas
	tex.region = rect
	tex.filter_clip = true
	return tex

func build(battle_view) -> void:
	view = battle_view
	battle = view.battle
	size = Vector2(960, 640)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_picture(load(ART + "map/background.png"), Rect2(0, 0, 960, 640), self)
	_picture(_region(BAG_LAYOUT, Rect2(8, 37, 138, 18)), Rect2(32, 148, 552, 72), self)
	portrait = _picture(load(ART + "inventory/player_portrait.png"), Rect2(8, 0, 960, 640), self)
	for i in 5:
		slots.append(_tile(Vector2(32 + i * 112, 32), "Slot %d" % (i + 1), _select.bind(i)))
		slot_tweens.append(null)
	items.resize(view.NAMES.size())
	for index in INVENTORY_ORDER.size():
		var id: int = INVENTORY_ORDER[index]
		var x := 340 + (index % INVENTORY_COLUMNS) * 112
		var y := 242 if index < INVENTORY_COLUMNS else 360
		var item := _tile(Vector2(x, y), view.NAMES[id], _equip.bind(id), id in battle.unlocked_weapons)
		item.mouse_entered.connect(describe.bind(id))
		item.mouse_exited.connect(_show_focused_item)
		item.focus_entered.connect(describe.bind(id))
		item.focus_exited.connect(_selection_description)
		items[id] = item
	description = view.label(self, "", Rect2(46, 154, 524, 64), BODY_SIZE)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# The card's white inset has room for two tightly spaced bitmap lines.
	description.add_theme_constant_override("line_spacing", -7)
	var stage_text := "FREE DUEL"
	var hint := "Read your opponent."
	if battle.stage_index >= 0:
		stage_text = "%s / %s" % ["SHIFT"[battle.stage_index], battle.STAGES[battle.stage_index]]
		hint = STAGE_HINTS[battle.stage_index]
	var stage_panel: Panel = view.panel(self, Rect2(32, 242, 280, 104), Color("242135"), Color("b6aec0"))
	view.label(stage_panel, stage_text, Rect2(12, 6, 256, 36), 32, Color.WHITE)
	var tip: Label = view.label(stage_panel, hint, Rect2(12, 46, 256, 54), BODY_SIZE, Color("e4ddea"))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	tip.add_theme_constant_override("line_spacing", -3)
	var shortcuts: Label = view.label(self, "SHIFT: FIGHT\nARROWS: REORDER", Rect2(688, 154, 272, 64), BODY_SIZE)
	shortcuts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu_button(Rect2(716, 28, 216, 104), "FIGHT", "Start duel", battle._start_battle)
	_menu_button(Rect2(340, 488, 328, 104), "PLAYER INFO", "Show player and equipment summary", _show_player)
	var map := _menu_button(Rect2(676, 488, 216, 104), "MAP", "Return to map", func(): battle.exit_to_campaign("MAP"))
	if battle.stage_index < 0:
		map.disabled = true
		map.tooltip_text = "Map available in campaign"
		map.focus_mode = Control.FOCUS_NONE
		map.mouse_default_cursor_shape = Control.CURSOR_ARROW
	visibility_changed.connect(_settle_hidden_slots)

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var key := event as InputEventKey
	if key == null or key.keycode not in [KEY_LEFT, KEY_RIGHT]:
		return
	# Consume the original reorder shortcuts before GUI directional navigation.
	get_viewport().set_input_as_handled()
	if key.pressed and not key.echo:
		var follow_slot := get_viewport().gui_get_focus_owner() in slots
		battle._reorder(-1 if key.keycode == KEY_LEFT else 1)
		if follow_slot:
			slots[battle.selected_slot].grab_focus()

func _select(index: int) -> void:
	battle.selected_slot = index
	showing_player = false
	refresh()
	_slide_slot(index, Vector2(0, -12))

func _equip(id: int) -> void:
	if battle.state != battle.State.WAITING:
		return
	battle._assign_weapon(id)
	if id not in battle.unlocked_weapons:
		if denied_tween:
			denied_tween.kill()
			denied_tile.self_modulate = Color.WHITE
		denied_tile = items[id]
		denied_tile.self_modulate = Color("efa198")
		denied_tween = denied_tile.create_tween()
		denied_tween.tween_property(denied_tile, "self_modulate", Color.WHITE, 0.20)
		return
	var target: int = battle.selected_slot
	var icon: TextureRect = slots[target].get_child(0)
	var start := items[id].position - slots[target].position + SLOT_ICON_ORIGIN
	var tween := _slot_motion(target, icon, start)
	tween.tween_method(func(t: float) -> void:
		var arc := Vector2.UP * (4.0 * t * (1.0 - t) * 44.0)
		icon.position = (start.lerp(SLOT_ICON_ORIGIN + Vector2(0, 6), t) + arc).round()
	, 0.0, 1.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(icon, "position", SLOT_ICON_ORIGIN, 0.08)
	tween.tween_callback(func() -> void: icon.z_index = 0)

func _settle_hidden_slots() -> void:
	if is_visible_in_tree():
		return
	for index in slot_tweens.size():
		if slot_tweens[index]:
			slot_tweens[index].kill()
			var icon: TextureRect = slots[index].get_child(0)
			icon.position = SLOT_ICON_ORIGIN
			icon.z_index = 0

func play_reorder(from_slot: int, to_slot: int) -> void:
	var distance := slots[from_slot].position - slots[to_slot].position
	if absi(from_slot - to_slot) > 1:
		# Wrapped items enter from their nearest edge.
		distance.x = -signf(distance.x) * 40.0
	_slide_slot(to_slot, distance + Vector2(0, -8))
	_slide_slot(from_slot, -distance + Vector2(0, 8))

func _slide_slot(index: int, offset: Vector2) -> void:
	var icon: TextureRect = slots[index].get_child(0)
	var tween := _slot_motion(index, icon, SLOT_ICON_ORIGIN + offset)
	tween.tween_property(icon, "position", SLOT_ICON_ORIGIN, 0.19)
	tween.tween_callback(func() -> void: icon.z_index = 0)

func _slot_motion(index: int, icon: TextureRect, start: Vector2) -> Tween:
	if slot_tweens[index]:
		slot_tweens[index].kill()
	icon.position = start
	icon.z_index = 1
	var tween := icon.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	slot_tweens[index] = tween
	return tween

func _selection_description() -> void:
	describe(battle.loadout[battle.selected_slot])

func _show_focused_item() -> void:
	var index := items.find(get_viewport().gui_get_focus_owner())
	if index >= 0:
		describe(index)
	else:
		_selection_description()

func describe(id: int) -> void:
	var item_name: String = view.NAMES[id]
	if id not in battle.unlocked_weapons:
		var stage := Progress.reward_stage(id)
		var hint := "CLEAR %s TO UNLOCK" % "SHIFT"[stage] if stage >= 0 else "LOCKED"
		description.text = "%s / %s" % [item_name, hint]
		return
	var detail: String = view.DETAILS[id]
	var summary := "%s / %s" % [item_name, detail]
	var font := description.get_theme_font("font")
	if font.get_string_size(summary, HORIZONTAL_ALIGNMENT_LEFT, -1, BODY_SIZE).x > description.size.x:
		var sentences := detail.split(". ", true, 1)
		var first_line := "%s / %s." % [item_name, sentences[0]]
		if sentences.size() == 2 and font.get_string_size(first_line, HORIZONTAL_ALIGNMENT_LEFT, -1, BODY_SIZE).x <= description.size.x:
			summary = "%s\n%s" % [first_line, sentences[1]]
		else:
			summary = "%s\n%s" % [item_name, detail]
	description.text = summary

func _show_player() -> void:
	showing_player = not showing_player
	if portrait_tw:
		portrait_tw.kill()
	portrait.texture = load(ART + "inventory/player_portrait_pressed.png")
	portrait_tw = create_tween()
	portrait_tw.tween_interval(0.22)
	portrait_tw.tween_callback(func(): portrait.texture = load(ART + "inventory/player_portrait.png"))
	if showing_player:
		description.text = "PLAYER / %d OF %d ITEMS\n5 LOADOUT SLOTS" % [battle.unlocked_weapons.size(), items.size()]
	else:
		_selection_description()

func refresh() -> void:
	var equipped: int = battle.loadout[battle.selected_slot]
	for i in slots.size():
		var slot := slots[i]
		var icon: TextureRect = slot.get_child(0)
		var weapon: int = battle.loadout[i]
		icon.texture = view.textures[weapon]
		slot.texture_normal = selected_loadout_frame if i == battle.selected_slot else loadout_frame
		slot.accessibility_name = "Slot %d, %s" % [i + 1, view.NAMES[weapon]]
	for id in items.size():
		var item := items[id]
		var icon: TextureRect = item.get_child(0)
		var unlocked: bool = id in battle.unlocked_weapons
		item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if unlocked else Control.CURSOR_FORBIDDEN
		icon.texture = view.textures[id]
		icon.visible = unlocked
		if unlocked:
			item.texture_normal = selected_inventory_frame if id == equipped else inventory_frame
		else:
			item.texture_normal = locked_frame
	_selection_description()
