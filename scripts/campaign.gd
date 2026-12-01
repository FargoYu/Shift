extends Node
## Campaign navigation. All art coordinates refer to the artist's 240 x 160 canvas.

const BattleScene = preload("res://scenes/battle.tscn")
const Battle = preload("res://scripts/battle.gd")
const BattleView = preload("res://scripts/battle_view.gd")
const BagScreen = preload("res://scripts/bag_screen.gd")
const CampaignState = preload("res://scripts/campaign_state.gd")
const LoadoutCard = preload("res://scripts/loadout_card.gd")
const MapMarker = preload("res://scripts/map_marker.gd")
const PixelMenuButton = preload("res://scripts/pixel_menu_button.gd")
const ButtonMotion = preload("res://scripts/button_motion.gd")
const PageReveal = preload("res://scripts/page_reveal.gd")
const ART := "res://assets/"
const PIXEL_SCALE := 4
const FULL := Rect2(0, 0, 240, 160)
const MAP_POINTS := [Vector2(40, 104), Vector2(37, 67), Vector2(94, 55), Vector2(181, 67), Vector2(184, 107)]
const MAP_MARKER_SHADER := """
shader_type canvas_item;
uniform vec4 area = vec4(0.0, 0.0, 1.0, 1.0);
uniform float highlight = 0.0;
void fragment() {
	if (all(greaterThanEqual(UV, area.xy)) && all(lessThan(UV, area.zw))) {
		float red_ink = step(0.4, COLOR.r - COLOR.g);
		COLOR.rgb = mix(COLOR.rgb, vec3(1.0, 0.94, 0.76), red_ink * highlight);
	}
}
"""
const LETTERS := ["S", "H", "I", "F", "T"]
const END_BUTTON := Rect2(161, 137, 73, 18)
const ENDING_DISSOLVE := 1.0
const ENDING_HOLD := 2.8
const GOOD_ENDING_STILLS := [
	"endings/good/frame_01.png",
	"endings/good/frame_08.png",
	"endings/good/frame_10.png",
]
const BAD_ENDING_STILLS := [
	"endings/bad/frame_01.png",
	"endings/bad/frame_02.png",
	"endings/bad/title_still.png",
]
enum Screen { TITLE, SETTINGS, MAP, BATTLE, ENDING }

var score := AudioStreamPlayer.new()
const TITLE_THEME = preload("res://assets/audio/music/title.ogg")
var progress := CampaignState.new()
var screen := Screen.TITLE
var page: Control
var battle: Node
var pending_rewards: Dictionary = {}
var _textures: Dictionary = {}
var _quitting := false
var _hint_stage := -1

func _ready() -> void:
	get_tree().auto_accept_quit = false
	get_window().close_requested.connect(_quit_game)
	# Its playback is controlled by the current screen. Resuming a duel must
	# leave the already-paused title theme silent.
	score.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(score)
	score.stream = TITLE_THEME
	score.volume_db = -10
	progress.read()
	_apply_volume()
	score.play()
	if progress.fullscreen and DisplayServer.get_name() != "headless":
		get_window().mode = Window.MODE_FULLSCREEN
	_show_title()

func _exit_tree() -> void:
	score.stop()
	score.stream = null

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_N:
		get_viewport().set_input_as_handled()
		_reset_clears()
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	match screen:
		Screen.SETTINGS:
			_close_settings()
		Screen.MAP:
			var rewards := page.get_node_or_null("Rewards")
			if rewards == null:
				_show_title()
			else:
				rewards.queue_free()
		_:
			return
	get_viewport().set_input_as_handled()

func _reset_clears() -> void:
	if is_instance_valid(battle):
		progress.update_loadout(battle.loadout)
		_remove_battle()
	pending_rewards.clear()
	progress.reset_clears()
	progress.save()
	if screen in [Screen.MAP, Screen.BATTLE, Screen.ENDING]:
		_show_map()

func _page(next_screen: Screen) -> Control:
	var previous := screen
	_clear_page()
	screen = next_screen
	page = Control.new()
	page.name = Screen.keys()[screen].capitalize()
	page.size = FULL.size * PIXEL_SCALE
	page.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(page)
	if previous != next_screen and next_screen in [Screen.TITLE, Screen.MAP]:
		PageReveal.play(page, next_screen == Screen.TITLE or previous in [Screen.BATTLE, Screen.ENDING])
	return page

func _clear_page() -> void:
	if page != null:
		remove_child(page)
		page.queue_free()
		page = null

func _show_title() -> void:
	var current := _page(Screen.TITLE)
	var frames := _frames("ui/title/frames", 3)
	_loop_pictures(_picture(current, frames[0]), frames, 0.18)
	var lines := ["START", "SETTINGS", "QUIT"]
	var actions := [_show_map, _show_settings, _quit_game]
	for index in range(lines.size()):
		var rect := Rect2(153, 81 + index * 21, 75, 19)
		# Opaque artwork masks the copy of the lettering painted into the background.
		var normal := _crop(_texture("ui/title/buttons/normal.png"), rect)
		var selected := _crop(_texture("ui/title/buttons/selected.png"), rect)
		var down := _crop(_texture("ui/title/buttons/pressed.png"), rect)
		var control := _image_button(current, lines[index], rect, normal, selected, down)
		ButtonMotion.attach(control)
		control.button_down.connect(func() -> void: control.texture_focused = null)
		control.button_up.connect(func() -> void: control.texture_focused = selected)
		control.pressed.connect(actions[index])

func _quit_game() -> void:
	if _quitting:
		return
	_quitting = true
	score.stop()
	if is_instance_valid(battle):
		battle.set_process(false)
		battle.set_process_unhandled_key_input(false)
		battle.music.stop()
		battle.sfx.stop_all()
	await get_tree().create_timer(maxf(0.12, AudioServer.get_output_latency())).timeout
	get_tree().quit()

func _show_settings() -> void:
	var current := _page(Screen.SETTINGS)
	_picture(current, _texture("ui/title/frames/frame_01.png"))
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.016, 0.025, 0.65)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(dim, current, FULL)

	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", _style(Color("#17151e"), Color("#b8b0c8"), 3))
	_place(panel, current, Rect2(51, 42, 138, 76))
	_label(panel, "SETTINGS", Rect2(8, 6, 124, 10), 24)
	_label(panel, "MASTER VOLUME", Rect2(8, 23, 65, 9))
	var level := _label(panel, "%d%%" % roundi(progress.volume * 100.0), Rect2(108, 23, 23, 9))
	level.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var slider := HSlider.new()
	slider.accessibility_name = "Master volume"
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = progress.volume
	_place(slider, panel, Rect2(8, 33, 122, 10))
	slider.value_changed.connect(func(value: float) -> void:
		progress.volume = value
		_apply_volume()
		level.text = "%d%%" % roundi(value * 100.0)
	)
	var fullscreen := CheckButton.new()
	fullscreen.text = "FULLSCREEN"
	fullscreen.button_pressed = progress.fullscreen
	fullscreen.add_theme_font_size_override("font_size", 16)
	_place(fullscreen, panel, Rect2(8, 48, 75, 12))
	ButtonMotion.attach(fullscreen)
	fullscreen.toggled.connect(func(enabled: bool) -> void:
		progress.fullscreen = enabled
		if DisplayServer.get_name() != "headless":
			get_window().mode = Window.MODE_FULLSCREEN if enabled else Window.MODE_WINDOWED
	)
	var done := _text_button(panel, "DONE", Rect2(94, 53, 35, 15))
	done.pressed.connect(_close_settings)
	slider.grab_focus(true)
	_reveal_dialog(dim, panel)

func _close_settings() -> void:
	progress.save()
	_show_title()

func _apply_volume() -> void:
	var master := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_mute(master, progress.volume <= 0.0)
	AudioServer.set_bus_volume_db(master, linear_to_db(maxf(progress.volume, 0.001)))

func _show_map() -> void:
	var current := _page(Screen.MAP)
	var map_art := "ui/map/"
	var filename := "stage_00_initial.png" if progress.cleared == 0 else "stage_%02d_cleared.png" % progress.cleared
	var backdrop := _texture(map_art + "background.png")
	_picture(current, backdrop)
	var stage_art := _picture(current, _texture(map_art + "progress/" + filename))
	# Each progress sheet includes the old BAG button. Restore the desk beneath it
	# so it cannot peek out when either new button lifts or compresses.
	var old_button := Rect2(5, 130, 54, 28)
	_picture(current, _crop(backdrop, old_button), old_button)
	var buttons := _texture(map_art + "buttons.png")
	var ink := Color("#302639")
	_label(current, "SELECT A DUEL", Rect2(5, 2, 105, 13), 24, ink)
	var cleared := _label(current, "%d / 5 CLEARED" % progress.cleared, Rect2(165, 2, 70, 13), 24, ink)
	cleared.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var details := _label(current, "", Rect2(127, 129, 63, 7), 16, ink)
	var tip := _label(current, "", Rect2(127, 137, 63, 22), 24, ink)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	tip.add_theme_constant_override("line_spacing", -3)
	var next_stage := progress.next_stage()
	_describe_stage(next_stage, details, tip)
	for index in range(MAP_POINTS.size()):
		_map_hotspot(current, index, buttons, stage_art, details, tip)

	var navigation_size := Vector2(58, 26)
	var main_menu := _text_button(current, "MAIN MENU", Rect2(Vector2(5, 132), navigation_size), 32)
	main_menu.pressed.connect(_show_title)
	var loadout := _text_button(current, "LOADOUT", Rect2(Vector2(65, 132), navigation_size), 32)
	loadout.tooltip_text = "Prepare equipment for the next duel"
	loadout.pressed.connect(_enter_battle.bind(next_stage))
	var mouse := _picture(current, _crop(buttons, Rect2(192, 58, 48, 47)), Rect2(192, 113, 48, 47))
	mouse.hide()
	loadout.button_down.connect(mouse.show)
	loadout.button_up.connect(mouse.hide)

func _map_hotspot(parent: Control, index: int, atlas: Texture2D, stage_art: TextureRect, details: Label, tip: Label) -> void:
	var point: Vector2 = MAP_POINTS[index]
	var flagged := index < progress.cleared
	var rect := Rect2(point - Vector2(14, 20), Vector2(30, 33))
	if flagged:
		rect = Rect2(point - Vector2(6, 15), Vector2(19, 18))
	var control := MapMarker.new()
	control.keep_pressed_outside = true
	control.stage_index = index
	control.accessibility_name = "%s / %s" % [LETTERS[index], Battle.STAGES[index]]
	control.name = control.accessibility_name.validate_node_name()
	control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_place(control, parent, rect)
	control.mouse_entered.connect(_describe_stage.bind(index, details, tip))
	control.focus_entered.connect(_describe_stage.bind(index, details, tip))
	control.mouse_exited.connect(_reset_stage_hint.bind(control, details, tip), CONNECT_DEFERRED)
	control.focus_exited.connect(_reset_stage_hint.bind(control, details, tip), CONNECT_DEFERRED)

	var offset := point - rect.position
	if flagged:
		_draw_map_flag(control, atlas, stage_art.texture, offset, point)
	elif index == progress.next_stage():
		_map_next_marker(control, atlas, stage_art, point, index)

	if index <= progress.next_stage():
		control.pressed.connect(_enter_battle.bind(index))
	else:
		control.accessibility_name += " / Locked"
		control.mouse_default_cursor_shape = Control.CURSOR_FORBIDDEN
		_draw_map_lock(control, offset)

func _draw_map_flag(control: MapMarker, atlas: Texture2D, map: Texture2D, offset: Vector2, point: Vector2) -> void:
	# Recover the small patch of map behind this flag from the preceding stage.
	var previous := "stage_00_initial.png" if control.stage_index == 0 else "stage_%02d_cleared.png" % control.stage_index
	var corner := Vector2(2, -13)
	var extent := Vector2(10, 7)
	var backdrop := _crop(_texture("ui/map/progress/" + previous), Rect2(point + corner, extent))
	var origin := (offset + corner) * PIXEL_SCALE
	var original_color := map.get_image().get_pixelv(Vector2i(point + Vector2(2, -12)))
	control.draw.connect(func() -> void:
		var active := not control.disabled and (control.is_hovered() or control.has_focus(true))
		if not active and is_zero_approx(control.motion):
			return
		var pressed := control.get_draw_mode() == BaseButton.DRAW_PRESSED
		var tint := original_color.lerp(Color.WHITE, 0.95 if pressed else (0.55 if active else 0.0))
		control.draw_texture_rect(backdrop, Rect2(origin, extent * PIXEL_SCALE), false)
		for column in int(extent.x):
			# Keep the hoist fixed and let the free end ripple by up to four art pixels.
			var tip_weight := float(column) / (extent.x - 1.0)
			var dy := roundf(tip_weight * (1.0 if pressed else -4.0 * control.motion))
			var dest := Rect2(origin + Vector2(column, dy) * PIXEL_SCALE, Vector2(1, extent.y) * PIXEL_SCALE)
			control.draw_texture_rect_region(atlas, dest, Rect2(13 + column, 27, 1, extent.y), tint)
	)

func _draw_map_lock(control: MapMarker, offset: Vector2) -> void:
	control.draw.connect(func() -> void:
		var active := not control.disabled and (control.is_hovered() or control.has_focus(true))
		var down := control.get_draw_mode() == BaseButton.DRAW_PRESSED
		var nudge := roundf(2.5 * control.motion)
		var at := (offset + Vector2(-3 + nudge, -9 if down else -10)) * PIXEL_SCALE
		var ink := Color("493747") if active else Color("93785e")
		# A six-pixel padlock leaves the original map landmark visible.
		for part: Rect2 in [Rect2(1, 1, 1, 3), Rect2(2, 0, 2, 1), Rect2(4, 1, 1, 3), Rect2(0, 3, 6, 4)]:
			control.draw_rect(Rect2(at + part.position * PIXEL_SCALE, part.size * PIXEL_SCALE), ink)
		control.draw_rect(Rect2(at + Vector2(2, 4) * PIXEL_SCALE, Vector2(2, 1) * PIXEL_SCALE), Color("f2dab1"))
	)

func _map_next_marker(control: MapMarker, atlas: Texture2D, stage_art: TextureRect, point: Vector2, index: int) -> void:
	var offset := point - control.position / PIXEL_SCALE
	var arrow_art := _crop(atlas, Rect2(8, 6, 7, 5))
	# The first base is 10 art pixels wide, and its center is half a pixel to the right.
	var center_adjustment := 0.5 if index == 0 else 0.0
	var arrow := _picture(control, arrow_art, Rect2(offset + Vector2(center_adjustment - 3, -9), arrow_art.get_size()))
	var shader := Shader.new()
	shader.code = MAP_MARKER_SHADER
	var arrow_material := ShaderMaterial.new()
	arrow_material.shader = shader
	arrow.material = arrow_material

	# Tint the base in the existing map layer so the outlines stay pixel-aligned.
	var base_start := (point - Vector2(5, 1)) / FULL.size
	var base_end := (point + Vector2(6, 2)) / FULL.size
	var base_material := ShaderMaterial.new()
	base_material.shader = shader
	base_material.set_shader_parameter("area", Vector4(base_start.x, base_start.y, base_end.x, base_end.y))
	stage_art.material = base_material

	var rest_y := arrow.position.y
	var move_arrow := func(height: float) -> void:
		var down := control.get_draw_mode() == BaseButton.DRAW_PRESSED
		arrow.position.y = rest_y + (2.0 if down else -roundf(height + 4.0 * control.motion)) * PIXEL_SCALE
	var bob := arrow.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	bob.tween_method(move_arrow, 0.0, 2.0, 0.30)
	bob.tween_method(move_arrow, 2.0, 0.0, 0.30)
	bob.tween_method(move_arrow, 0.0, 0.0, 0.18)

	control.draw.connect(func() -> void:
		var active := not control.disabled and (control.is_hovered() or control.has_focus(true))
		var down := control.get_draw_mode() == BaseButton.DRAW_PRESSED
		arrow_material.set_shader_parameter("highlight", 0.80 if down else (0.45 if active else 0.0))
		base_material.set_shader_parameter("highlight", 0.6 if down else (0.25 if active else 0.0))
	)

func _describe_stage(index: int, details: Label, tip: Label) -> void:
	_hint_stage = index
	var status := " / CLEARED" if index < progress.cleared else ""
	if index > progress.next_stage():
		status = " / LOCKED"
	details.text = "%s / %s%s" % [LETTERS[index], Battle.STAGES[index], status]
	tip.text = BagScreen.STAGE_HINTS[index].to_upper() if index <= progress.next_stage() else "CLEAR PREVIOUS DUEL TO UNLOCK."

func _reset_stage_hint(control: MapMarker, details: Label, tip: Label) -> void:
	if not is_instance_valid(control) or not control.is_inside_tree() or _hint_stage != control.stage_index:
		return
	for candidate in [get_viewport().gui_get_hovered_control(), get_viewport().gui_get_focus_owner()]:
		if candidate is MapMarker and not candidate.disabled:
			_describe_stage(candidate.stage_index, details, tip)
			return
	_describe_stage(progress.next_stage(), details, tip)

func _enter_battle(stage: int) -> void:
	if screen != Screen.MAP or stage < 0 or stage > progress.next_stage():
		return
	_clear_page()
	screen = Screen.BATTLE
	battle = BattleScene.instantiate()
	battle.call("configure_campaign", stage, progress.weapons(), progress.loadout.duplicate())
	battle.set("bad_ending_seen", progress.bad_ending_seen)
	battle.connect("campaign_won", _record_victory.bind(stage))
	battle.connect("campaign_exit", _campaign_exit.bind(stage, battle))
	battle.connect("battle_started", score.set_stream_paused.bind(true))
	battle.connect("battle_finished", _resume_title_music)
	battle.connect("mute_changed", func(muted: bool): score.volume_db = -80 if muted else -10)
	add_child(battle)

func _resume_title_music(_outcome: String, _muted: bool) -> void:
	score.stream_paused = false

func _record_victory(loadout: Array, stage: int) -> void:
	if stage != progress.cleared:
		return
	progress.update_loadout(loadout)
	for id: int in CampaignState.REWARDS[stage]:
		pending_rewards[id] = battle.get("view").textures[id]
	progress.clear_stage(stage)
	progress.save()

func _campaign_exit(outcome: String, loadout: Array, stage: int, sender: Node) -> void:
	_close_battle.call_deferred(outcome, loadout.duplicate(), stage, sender.get_instance_id())

func _close_battle(outcome: String, loadout: Array, stage: int, sender_id: int) -> void:
	if screen != Screen.BATTLE or not is_instance_valid(battle) or battle.get_instance_id() != sender_id:
		return
	if outcome == "VICTORY":
		_record_victory(loadout, stage)
	var rewards := pending_rewards.duplicate()
	pending_rewards.clear()
	if stage == MAP_POINTS.size() - 1 and outcome == "DEFEAT":
		progress.bad_ending_seen = true
		progress.save()
		var blackout := ColorRect.new()
		blackout.color = Color.BLACK
		blackout.modulate.a = 0.0
		var veil := CanvasLayer.new()
		battle.add_child(veil)
		veil.add_child(blackout)
		blackout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await blackout.create_tween().tween_property(blackout, "modulate:a", 1.0, 0.45).finished
		if not is_instance_valid(battle) or battle.get_instance_id() != sender_id:
			return
	_remove_battle()
	progress.update_loadout(loadout)
	var final_duel := stage == MAP_POINTS.size() - 1
	progress.save()
	if final_duel and outcome in ["VICTORY", "DEFEAT"]:
		_show_ending(outcome == "VICTORY")
	else:
		_show_map()
		if not rewards.is_empty():
			_show_rewards(rewards)

func _remove_battle() -> void:
	battle.music.stop()
	battle.sfx.stop_all()
	remove_child(battle)
	battle.queue_free()
	battle = null
	score.stream_paused = false
	score.volume_db = -10

func _show_rewards(rewards: Dictionary) -> void:
	var map_buttons: Array[BaseButton] = []
	for child in page.get_children():
		if child is BaseButton:
			child.disabled = true
			map_buttons.append(child)
	var shade := ColorRect.new()
	shade.name = "Rewards"
	shade.z_index = 3
	shade.color = Color(0.05, 0.04, 0.08, 0.68)
	_place(shade, page, FULL)
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", _style(Color("#e9e3ee"), Color("#393145"), 3))
	_place(panel, shade, Rect2(61, 41, 118, 78))
	var title := _label(panel, "EQUIPMENT UNLOCKED", Rect2(7, 6, 104, 10), 24, Color("#302639"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var offset := (118.0 - rewards.size() * 30.0) * 0.5
	for id: int in rewards:
		var card := LoadoutCard.new()
		card.item_name = BattleView.NAMES[id]
		card.item_texture = rewards[id]
		_place(card, panel, Rect2(offset, 20, 29, 26))
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.play_selection(true)
		offset += 30.0
	var close := _text_button(panel, "CONTINUE", Rect2(36, 58, 46, 12))
	close.pressed.connect(shade.queue_free)
	shade.tree_exited.connect(func() -> void:
		for map_button in map_buttons:
			if is_instance_valid(map_button):
				map_button.disabled = false
	)
	close.grab_focus(true)
	_reveal_dialog(shade, panel)

func _reveal_dialog(shade: ColorRect, panel: Panel) -> void:
	var reveal := shade.create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	reveal.tween_property(shade, "self_modulate:a", 1.0, 0.16).from(0.25)
	reveal.tween_property(panel, "modulate:a", 1.0, 0.12).from(0.62)

func _show_ending(good: bool) -> void:
	var current := _page(Screen.ENDING)
	var matte := ColorRect.new()
	matte.color = Color.BLACK
	matte.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(matte, current, FULL)

	var previous: TextureRect
	var sequence := current.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	for path: String in (GOOD_ENDING_STILLS if good else BAD_ENDING_STILLS):
		var still := _picture(current, _texture(path))
		if path == BAD_ENDING_STILLS.back():
			var subtitle := Rect2(86, 107, 150, 5)
			var corrected := _texture("endings/bad/overlays/subtitle_correction.png")
			_picture(still, _crop(corrected, subtitle), subtitle)
		still.modulate.a = 0.0
		sequence.tween_property(still, "modulate:a", 1.0, ENDING_DISSOLVE)
		if previous:
			sequence.tween_callback(previous.queue_free)
		sequence.tween_interval(ENDING_HOLD)
		previous = still
	sequence.tween_callback(_show_ending_return.bind(current))

func _show_ending_return(current: Control) -> void:
	var back_to_map := _text_button(current, "BACK TO MAP", END_BUTTON, 32)
	back_to_map.pressed.connect(_show_map)
	back_to_map.grab_focus(true)

func _frames(folder: String, count: int) -> Array[Texture2D]:
	var textures: Array[Texture2D] = []
	for index in range(1, count + 1):
		textures.append(_texture("%s/frame_%02d.png" % [folder, index]))
	return textures

func _loop_pictures(image: TextureRect, frames: Array[Texture2D], seconds: float) -> void:
	var timer := Timer.new()
	timer.wait_time = seconds
	image.add_child(timer)
	var index := [0]
	image.texture = frames[0]
	timer.timeout.connect(func() -> void:
		index[0] = (index[0] + 1) % frames.size()
		image.texture = frames[index[0]]
	)
	timer.start()

func _texture(relative_path: String) -> Texture2D:
	if not _textures.has(relative_path):
		_textures[relative_path] = load(ART + relative_path) as Texture2D
	return _textures[relative_path]

func _crop(texture: Texture2D, rect: Rect2) -> AtlasTexture:
	var region := AtlasTexture.new()
	region.atlas = texture
	region.region = rect
	region.filter_clip = true
	return region

func _place(control: Control, parent: Control, rect: Rect2) -> void:
	control.position = rect.position * PIXEL_SCALE
	control.size = rect.size * PIXEL_SCALE
	parent.add_child(control)

func _picture(parent: Control, texture: Texture2D, rect := FULL) -> TextureRect:
	var view := TextureRect.new()
	view.texture = texture
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_SCALE
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(view, parent, rect)
	return view

func _image_button(parent: Control, title: String, rect: Rect2, normal: Texture2D = null, hover: Texture2D = null, down: Texture2D = null) -> TextureButton:
	var button := TextureButton.new()
	button.name = title.validate_node_name()
	button.accessibility_name = title
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_SCALE
	button.texture_normal = normal
	button.texture_hover = hover
	button.texture_pressed = down
	button.texture_focused = hover
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_place(button, parent, rect)
	return button

func _text_button(parent: Control, title: String, rect: Rect2, font_size := 16) -> Button:
	var button := PixelMenuButton.create(title, font_size)
	_place(button, parent, rect)
	return button

func _label(parent: Control, value: String, rect: Rect2, font_size := 16, color := Color("#eeeaf4")) -> Label:
	var label := Label.new()
	label.text = value
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	_place(label, parent, rect)
	return label

func _style(fill: Color, border: Color, width := 2) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.anti_aliasing = false
	return style
