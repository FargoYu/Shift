extends Node2D
signal contact_sound(stream: AudioStream)

const Rules = preload("res://scripts/battle_rules.gd")
const BattleSfx = preload("res://scripts/battle_sfx.gd")
const AI = preload("res://scripts/boss_ai.gd")
const RhythmTimeline = preload("res://scripts/rhythm_timeline.gd")
const SpellPopup = preload("res://scripts/spell_popup.gd")
const HealthBar = preload("res://scripts/pixel_health_bar.gd")
const CombatBurst = preload("res://scripts/combat_burst.gd")
const BagScreen = preload("res://scripts/bag_screen.gd")
const ButtonMotion = preload("res://scripts/button_motion.gd")
const PixelMenuButton = preload("res://scripts/pixel_menu_button.gd")
const ASSETS := "res://assets/"
const ResultScreen = preload("res://scripts/result_screen.gd")
const SLOT_NORMAL = preload("res://assets/ui/weapon_slots/normal.png")
const SLOT_SELECTED = preload("res://assets/ui/weapon_slots/selected.png")
const ICON_FILES := ["01_sword", "02_shield", "03_greatsword", "04_rapier", "05_stun_shield", "06_crossbow", "07_medkit"]
const ENEMY_ICON_ATLAS = preload(ASSETS + "ui/equipment_slots_atlas.png")
const ENEMY_ICON_REGIONS := {
	Rules.Weapon.RAPIER_DOUBLE: Rect2(118, 39, 16, 16),
	Rules.Weapon.CROSSBOW_DOUBLE: Rect2(96, 39, 16, 16),
	Rules.Weapon.STUN_SHIELD_KNOCKBACK: Rect2(75, 39, 16, 16),
	Rules.Weapon.STAFF_POPUP: Rect2(84, 84, 16, 16),
	Rules.Weapon.STAFF_SWAP: Rect2(125, 86, 16, 16),
}
const SWAP_PROJECTILE_TRAVEL := 0.2
const MELEE_ACTIONS := [Rules.Action.SWORD, Rules.Action.RAPIER, Rules.Action.HEAVY_ATTACK]
const NAMES := ["SWORD", "BUCKLER", "GREATSWORD", "RAPIER", "HEAVY SHIELD", "CROSSBOW", "POTION", "BOW", "STAFF", "SWAP STAFF"]
const DETAILS := [
	"Range 1. Reflects on a guarded shield.",
	"Guard the front. Stops swords and bolts.",
	"Stand still, charge, then strike. Range 2.",
	"Pierces the buckler for 1 at close range.",
	"Guard a heavy strike to take 1 and stun.",
	"Load then fire for 2. Keep the bolt on move.",
	"Use to recover 1 health.",
	"Stand still to draw. Fire for 3, or 1 into a buckler.",
	"Fire for 1 through shields. Sword swings reflect it.",
	"Swap places with your foe. Deals no damage.",
]
const PAPER := Color("e9e9e4")
const INK := Color("292f2d")
const LINE := Color("bdc3bd")
const CYAN := Color("416b5d")
const MUTED := Color("58625b")
var battle
var textures: Dictionary = {}
var enemy_textures: Dictionary[int, Texture2D] = {}
var ui: Control
var bag: BagScreen
var hud: Control
var hud_entrance: Tween
var timeline: RhythmTimeline
var spell_layer := Node2D.new()
var spell_popup: SpellPopup
var spell_popup_close: Button:
	get: return spell_popup.close_button if is_instance_valid(spell_popup) else null
var intent := ""
var feedback := ""
var last_exchange := ""
var arena: Sprite2D
var arena_active := false
var previous_aspect: Window.ContentScaleAspect
const FIELD_SIZE := Vector2(960, 640)
const FIGHTER_SCALE := 6
const FIGHTER_Y := 336
const FLOOR_Y := FIGHTER_Y + 16 * FIGHTER_SCALE
const SLOT_SIZE := 66
const SLOT_GAP := 6
const ROW_WIDTH := SLOT_SIZE * 5 + SLOT_GAP * 4
var debug_label: Label
var debug_panel: Panel
var result_panel: ResultScreen
var player_sequence: HBoxContainer
var boss_sequence: HBoxContainer
var player_bar: HealthBar
var boss_bar: HealthBar
var player_sprite: AnimatedSprite2D
var boss_sprite: AnimatedSprite2D
var pending_hurt: Dictionary[AnimatedSprite2D, float] = {}
var pending_arrows: Dictionary[AnimatedSprite2D, Callable] = {}
var travel_tweens: Dictionary[AnimatedSprite2D, Tween] = {}
var pose_tweens: Dictionary[AnimatedSprite2D, Tween] = {}
var effects: Node2D
var exchange_id := 0
var ground_segments: Array[ColorRect] = []

func label(parent: Node, text: String, rect: Rect2, size_px := 16, color := INK) -> Label:
	var node := Label.new()
	node.text = text
	node.position = rect.position
	node.size = rect.size
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.add_theme_font_size_override("font_size", size_px)
	node.add_theme_color_override("font_color", color)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node

func panel(parent: Node, rect: Rect2, color := PAPER, border := LINE) -> Panel:
	var node := Panel.new()
	node.position = rect.position
	node.size = rect.size
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(1)
	node.add_theme_stylebox_override("panel", style)
	parent.add_child(node)
	return node

func rule(parent: Node, rect: Rect2, color := LINE) -> ColorRect:
	var line := ColorRect.new()
	line.position = rect.position
	line.size = rect.size
	line.color = color
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
	return line

func button(parent: Node, text: String, rect: Rect2, callback: Callable) -> Button:
	var node := Button.new()
	node.text = text
	node.position = rect.position
	node.size = rect.size
	for state_name in ["normal", "hover", "pressed", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = PAPER if state_name == "normal" else Color("dce2dc")
		style.border_color = LINE if state_name == "normal" else CYAN
		style.set_border_width_all(1)
		node.add_theme_stylebox_override(state_name, style)
	node.add_theme_color_override("font_color", INK)
	node.add_theme_color_override("font_focus_color", INK)
	node.add_theme_color_override("font_hover_color", CYAN)
	node.add_theme_color_override("font_pressed_color", CYAN)
	node.add_theme_color_override("icon_normal_color", INK)
	node.add_theme_color_override("icon_hover_color", CYAN)
	node.add_theme_color_override("icon_pressed_color", CYAN)
	node.focus_mode = Control.FOCUS_ALL
	node.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	node.pressed.connect(callback)
	parent.add_child(node)
	ButtonMotion.attach(node)
	return node

func build(owner_battle) -> void:
	battle = owner_battle
	for id in ICON_FILES.size():
		textures[id] = load("res://assets/equipment/" + ICON_FILES[id] + ".png")
	textures[Rules.Weapon.BOW] = load(ASSETS + "equipment/08_bow.png")
	textures[Rules.Weapon.STAFF] = load(ASSETS + "equipment/09_staff.png")
	textures[Rules.Weapon.SWAP_STAFF] = load(ASSETS + "equipment/10_swap_staff.png")
	for id in ENEMY_ICON_REGIONS:
		var icon := AtlasTexture.new()
		icon.atlas = ENEMY_ICON_ATLAS
		icon.region = ENEMY_ICON_REGIONS[id]
		enemy_textures[id] = icon
	var stage_files := ["stage_01", "stage_02", "stage_03", "stage_04", "stage_05_boss"]
	if battle.bad_ending_seen:
		stage_files[4] = "stage_05_after_bad_ending"
	var stage: int = battle.stage_index if battle.stage_index >= 0 else 4
	arena = Sprite2D.new()
	arena.texture = load(ASSETS + "backgrounds/" + stage_files[stage] + ".png")
	add_child(arena)
	get_viewport().size_changed.connect(_layout_field)
	_layout_field()
	player_sprite = fighter_sprite("player")
	boss_sprite = fighter_sprite(battle.ROLES[stage])
	player_sprite.position = world_point(1.5)
	boss_sprite.position = world_point(4.5)
	boss_sprite.flip_h = true
	effects = Node2D.new()
	add_child(effects)
	ui = Control.new()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ui)
	hud = Control.new()
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(hud)
	player_bar = health_bar(hud, Vector2(48, 36))
	boss_bar = health_bar(hud, Vector2(912 - ROW_WIDTH, 36))
	boss_bar.mirrored = true
	var pause_button := PixelMenuButton.create("PAUSE", 24)
	for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		var rim := StyleBoxFlat.new()
		rim.anti_aliasing = false
		rim.set_border_width_all(2)
		rim.border_color = PixelMenuButton.RIM_COLOR if state == &"normal" else Color.WHITE
		rim.bg_color = Color("292436") if state == &"hover" else Color.BLACK
		if state == &"pressed":
			rim.bg_color = PixelMenuButton.RIM_COLOR
		rim.draw_center = state != &"focus"
		pause_button.add_theme_stylebox_override(state, rim)
	pause_button.add_theme_color_override(&"font_pressed_color", Color("292436"))
	pause_button.size = Vector2(116, 42)
	pause_button.position = Vector2((FIELD_SIZE.x - pause_button.size.x) * 0.5, 71)
	pause_button.tooltip_text = "Pause duel (Esc)"
	pause_button.accessibility_name = "Pause duel (Escape)"
	pause_button.pressed.connect(battle._pause_battle)
	hud.add_child(pause_button)
	player_sequence = _sequence_row(48)
	boss_sequence = _sequence_row(912 - ROW_WIDTH)
	boss_sequence.alignment = BoxContainer.ALIGNMENT_END
	for cell_index in range(Rules.ARENA_CELLS):
		var center := world_point(cell_index + 0.5)
		ground_segments.append(rule(hud, Rect2(center.x - 47, FLOOR_Y, 94, 3), Color("483f535e")))
	timeline = RhythmTimeline.new()
	timeline.position = Vector2(48, 540)
	hud.add_child(timeline)
	spell_layer.z_index = 1
	hud.add_child(spell_layer)
	hud.hide()
	bag = BagScreen.new()
	ui.add_child(bag)
	bag.build(self)
	result_panel = ResultScreen.new()
	ui.add_child(result_panel)
	result_panel.visibility_changed.connect(func():
		pause_button.visible = not result_panel.visible
		spell_layer.visible = not result_panel.visible)
	result_panel.retry_requested.connect(battle._retry_battle)
	result_panel.setup_requested.connect(battle._proceed)
	debug_panel = panel(ui, Rect2(32, 165, 896, 235), PAPER, LINE)
	debug_label = label(debug_panel, "", Rect2(12, 8, 872, 219), 16, INK)
	debug_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	debug_panel.hide()

func _sequence_row(x: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.position = Vector2(x, 82)
	row.size = Vector2(ROW_WIDTH, SLOT_SIZE)
	row.add_theme_constant_override("separation", SLOT_GAP)
	hud.add_child(row)
	return row

func set_arena_active(active: bool) -> void:
	if active == arena_active:
		return
	arena_active = active
	if active:
		previous_aspect = get_window().content_scale_aspect
		get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		_set_hud_entrance(0.0)
		hud_entrance = hud.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		hud_entrance.tween_method(_set_hud_entrance, 0.0, 1.0, minf(0.24, battle.beat_seconds * 0.65))
	else:
		get_window().content_scale_aspect = previous_aspect
		clear_children(spell_layer)
		spell_popup = null
		if hud_entrance:
			hud_entrance.kill()
		_clear_exchange()
	_layout_field()

func _set_hud_entrance(progress: float) -> void:
	var inset := roundf(28.0 * (1.0 - progress))
	player_bar.position.x = 48.0 - inset
	player_sequence.position.x = player_bar.position.x
	boss_bar.position.x = 912.0 - ROW_WIDTH + inset
	boss_sequence.position.x = boss_bar.position.x

func _layout_field() -> void:
	var field := get_viewport_rect().size if arena_active else FIELD_SIZE
	position = ((field - FIELD_SIZE) * 0.5).round()
	arena.position = field * 0.5 - position
	# Expanded windows can end between virtual pixels after Godot rounds the viewport.
	var cover := field + Vector2(2, 2) if arena_active and field != FIELD_SIZE else field
	var ratio := cover / arena.texture.get_size()
	arena.scale = Vector2.ONE * maxf(ratio.x, ratio.y)
	if is_instance_valid(result_panel):
		result_panel.fit_field(field, position)

func _exit_tree() -> void:
	if arena_active:
		get_window().content_scale_aspect = previous_aspect

func fighter_sprite(role: String) -> AnimatedSprite2D:
	var sprite := AnimatedSprite2D.new()
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var path := ASSETS + "characters/" + role + "/sprite_frames.tres"
	sprite.sprite_frames = load(path)
	var frames := sprite.sprite_frames
	var combo := &"rapier_double_attack"
	if role == "boss_blackhair" and not frames.has_animation(combo):
		var attack := &"rapier_attack"
		var frame_count := frames.get_frame_count(attack)
		frames.add_animation(combo)
		frames.set_animation_loop(combo, false)
		frames.set_animation_speed(combo, frames.get_animation_speed(attack))
		for index in range(frame_count * 2):
			var frame := index % frame_count
			frames.add_frame(combo, frames.get_frame_texture(attack, frame), frames.get_frame_duration(attack, frame))
	sprite.scale = Vector2.ONE * FIGHTER_SCALE
	add_child(sprite)
	sprite.play("unarmed_idle")
	sprite.frame_changed.connect(func():
		if sprite.animation == &"bow_shoot" and sprite.frame == 1:
			_release_arrow(sprite))
	sprite.animation_finished.connect(func():
		var fighter = battle.player if sprite == player_sprite else battle.boss
		if pending_hurt.has(sprite):
			var speed := pending_hurt[sprite]
			pending_hurt.erase(sprite)
			sprite.flip_h = fighter.facing < 0
			sprite.play("hurt", speed)
		elif sprite.animation not in [&"death", &"ending_death"]:
			play_idle(sprite, fighter))
	return sprite

func health_bar(parent: Node, at: Vector2) -> HealthBar:
	var bar := HealthBar.new()
	bar.position = at
	bar.size = Vector2(ROW_WIDTH, 32)
	parent.add_child(bar)
	return bar

func clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()

func refresh_slots() -> void:
	bag.refresh()

func equipment_action_name(fighter) -> String:
	match fighter.weapon:
		Rules.Weapon.CROSSBOW: return "FIRE BOLT" if fighter.crossbow_loaded else "LOAD BOLT"
		Rules.Weapon.CROSSBOW_DOUBLE: return "FIRE TWO BOLTS" if fighter.crossbow_loaded else "LOAD BOLTS"
		Rules.Weapon.BOW: return "RELEASE ARROW" if fighter.charged else "DRAW BOW"
		Rules.Weapon.GREATSWORD: return "HEAVY STRIKE" if fighter.charged else "WIND UP"
		Rules.Weapon.STAFF: return "CAST"
		Rules.Weapon.STAFF_POPUP: return "SUMMON POPUP"
		Rules.Weapon.SWAP_STAFF, Rules.Weapon.STAFF_SWAP: return "SWAP PLACES"
		Rules.Weapon.SHIELD, Rules.Weapon.STUN_SHIELD: return "GUARD"
		Rules.Weapon.STUN_SHIELD_KNOCKBACK: return "GUARD AND REPEL"
		Rules.Weapon.RAPIER: return "THRUST"
		Rules.Weapon.RAPIER_DOUBLE: return "DOUBLE THRUST"
		Rules.Weapon.MEDKIT: return "HEAL"
		_: return "STRIKE"

func refresh_intent() -> void:
	var foe = battle.boss
	var telegraph := AI.choice_name(battle.boss_choice)
	if battle.ai_decision.get("missed", false):
		telegraph = "MISS"
	elif foe.stunned:
		telegraph = "STUNNED"
	elif battle.boss_choice == Rules.Choice.USE:
		telegraph = equipment_action_name(foe)
	intent = "FOE   /   " + telegraph
	if battle.player.popup_blocked:
		feedback = "SPELL   /   CLICK X TO UNLOCK SHIFT"
	_update_spell_popup(battle.player.popup_blocked)

func _update_spell_popup(blocked: bool) -> void:
	if blocked and not is_instance_valid(spell_popup):
		clear_children(spell_layer)
		spell_popup = SpellPopup.new()
		spell_popup.position = FIELD_SIZE * 0.5
		spell_popup_close.pressed.connect(battle.dismiss_spell_popup)
		spell_layer.add_child(spell_popup)
	elif not blocked and is_instance_valid(spell_popup):
		spell_popup.dismiss()
		spell_popup = null

func refresh_sequences(animate_switch := false) -> void:
	timeline.equipped_icon = textures[battle.player.weapon]
	for entry in [[battle.player, player_sequence], [battle.boss, boss_sequence]]:
		var fighter = entry[0]
		var box: HBoxContainer = entry[1]
		if box.get_child_count() != fighter.sequence.size():
			_build_sequence_slots(box, fighter.sequence.size())
		for i in range(fighter.sequence.size()):
			var id: int = fighter.sequence[i]
			var slot := box.get_child(i) as TextureRect
			var item := slot.get_child(0) as TextureRect
			var selected: bool = i == fighter.sequence_index
			if animate_switch and selected and slot.texture == SLOT_NORMAL:
				item.scale = Vector2(0.78, 0.78)
				var tween := item.create_tween()
				tween.tween_property(item, "scale", Vector2.ONE * 1.16, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				tween.tween_property(item, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_SINE)
			slot.texture = SLOT_SELECTED if selected else SLOT_NORMAL
			item.texture = enemy_textures[id] if fighter == battle.boss and enemy_textures.has(id) else textures[id]

func _build_sequence_slots(box: HBoxContainer, count: int) -> void:
	clear_children(box)
	var width := minf(SLOT_SIZE, floorf((ROW_WIDTH - (count - 1) * SLOT_GAP) / float(count)))
	for i in count:
		var slot := TextureRect.new()
		slot.custom_minimum_size = Vector2(width, width)
		slot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		slot.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(slot)
		var item := TextureRect.new()
		# Keep the icon inside the supplied frame's three-pixel border.
		var inset := Vector2.ONE * ceilf(width * 3.0 / 22.0)
		item.position = inset
		item.size = slot.custom_minimum_size - inset * 2
		item.pivot_offset = item.size * 0.5
		item.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		item.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(item)

func world_point(x: float, y: float = FIGHTER_Y) -> Vector2:
	# Six 140 px cells. Shared-cell quarters remain exactly half a cell apart.
	return Vector2(60.0 + x * 140.0, y)

func _clear_exchange() -> void:
	exchange_id += 1
	pending_arrows.clear()
	pending_hurt.clear()
	clear_children(effects)
	for child in get_children():
		if child.is_in_group(&"battle_projectiles"):
			child.queue_free()
	for sprite: AnimatedSprite2D in [player_sprite, boss_sprite]:
		if travel_tweens.has(sprite):
			travel_tweens[sprite].kill()
		if pose_tweens.has(sprite):
			pose_tweens[sprite].kill()
		sprite.offset = Vector2.ZERO
		sprite.self_modulate = Color.WHITE

func _burst(kind: CombatBurst.Kind, point: Vector2, facing: int, heavy := false) -> void:
	var burst := CombatBurst.new(kind, facing, heavy)
	effects.add_child(burst)
	burst.position = point.round()

func _travel(sprite: AnimatedSprite2D, target: Vector2, first_stop: Vector2, delayed_swap: bool, stepping: bool) -> void:
	if travel_tweens.has(sprite):
		travel_tweens[sprite].kill()
	var start := sprite.position
	if start.is_equal_approx(target) and not delayed_swap:
		return
	var travel := sprite.create_tween()
	travel_tweens[sprite] = travel
	if delayed_swap:
		travel.tween_property(sprite, "position", first_stop, SWAP_PROJECTILE_TRAVEL)
	if stepping and not delayed_swap:
		var facing := int(signf(target.x - start.x))
		_burst(CombatBurst.Kind.STEP, Vector2(start.x, FLOOR_Y - 3), facing)
		travel.tween_method(func(t: float):
			sprite.position = (start.lerp(target, t) + Vector2.UP * 11.0 * sin(PI * t)).round()
		, 0.0, 1.0, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		travel.tween_callback(_burst.bind(CombatBurst.Kind.STEP, Vector2(target.x, FLOOR_Y - 3), facing))
	else:
		travel.tween_property(sprite, "position", target, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func refresh_combat(animate: bool, result: Dictionary = {}) -> void:
	if animate:
		exchange_id += 1
	else:
		_clear_exchange()
	var delayed_swap: bool = result.get("positions_swapped", false) and (
		(result.player_hit and (result.player_action.get("projectile", false) or result.player_action.get("spell") == Rules.Spell.SWAP))
		or (result.boss_hit and (result.boss_action.get("projectile", false) or result.boss_action.get("spell") == Rules.Spell.SWAP))
	)
	for entry in [[battle.player, player_sprite, battle.boss.x, "player_action", "player_knocked_back"],
			[battle.boss, boss_sprite, battle.player.x, "boss_action", "boss_knocked_back"]]:
		var fighter = entry[0]
		var sprite: AnimatedSprite2D = entry[1]
		var target := world_point(fighter.x)
		sprite.flip_h = fighter.facing < 0
		if animate:
			var step: bool = result.get(entry[3], {}).get("action") == Rules.Action.MOVE and not result.get("positions_swapped", false)
			if not result.get(entry[4], false):
				_travel(sprite, target, world_point(entry[2]), delayed_swap, step)
		else:
			sprite.position = target
	player_bar.set_health(battle.player.health, battle.player.max_health, animate)
	boss_bar.set_health(battle.boss.health, battle.boss.max_health, animate)
	for index in range(ground_segments.size()):
		var occupied: bool = index in [battle.player.cell, battle.boss.cell]
		var ink := Color("e2d7eb") if battle.stage_index in [-1, 4] else Color("332b39")
		ground_segments[index].color = Color(ink, 0.70 if occupied else 0.31)
	refresh_sequences(animate)

func update_timeline(now: float) -> void:
	var available: bool = not battle.input_consumed and not battle.player.stunned and not battle.player.popup_blocked and battle.state == battle.State.INPUT
	timeline.advance(now, battle.round_start, available, float(battle.config.input_window_seconds), battle.beat_seconds)

func update_debug() -> void:
	debug_panel.visible = battle.debug_visible and battle.state != battle.State.WAITING
	if not debug_panel.visible:
		return
	var decision: Dictionary = battle.ai_decision
	var round_number: int = battle.turns_completed + (1 if battle.state == battle.State.INPUT else 0)
	var lines: Array[String] = ["ROUND %02d    %s    %s" % [round_number, intent, feedback]]
	lines.append("Purpose   %s" % decision.get("reason", ""))
	var execution := "Accuracy %.0f%% / aggression %.2f" % [
		float(decision.get("accuracy", battle.config.boss_accuracy)) * 100,
		float(decision.get("aggressiveness", battle.config.aggressiveness)),
	]
	if decision.get("missed", false):
		execution += " / intended %s" % AI.choice_name(decision.get("intended_choice", Rules.Choice.HOLD))
	lines.append(execution)
	var probabilities: Array = decision.get("player_predictions", [])
	var forecast := PackedStringArray()
	for index in range(mini(probabilities.size(), AI.CHOICES.size())):
		forecast.append("%s %.0f%%" % [AI.choice_name(AI.CHOICES[index]), float(probabilities[index]) * 100])
	if not forecast.is_empty():
		lines.append("Player forecast   " + " / ".join(forecast))
	for candidate in decision.get("candidates", []):
		lines.append("%s   score %.2f / damage %.2f / risk %.2f / worst %.2f" % [
			candidate.get("name", "?"), candidate.get("score", 0), candidate.get("expected_damage", 0),
			candidate.get("expected_risk", 0), candidate.get("worst_risk", 0),
		])
	if not last_exchange.is_empty():
		lines.append(last_exchange)
	debug_label.text = "\n".join(lines)

func play_idle(sprite: AnimatedSprite2D, fighter) -> void:
	if battle.state == battle.State.INPUT:
		pending_arrows.erase(sprite)
	else:
		_release_arrow(sprite)
	pending_hurt.erase(sprite)
	if battle.state == battle.State.INPUT:
		# A seek or a long frame can advance past the entire exchange.
		if travel_tweens.has(sprite):
			travel_tweens[sprite].kill()
		if pose_tweens.has(sprite):
			pose_tweens[sprite].kill()
		sprite.position = world_point(fighter.x)
		sprite.offset = Vector2.ZERO
		sprite.self_modulate = Color.WHITE
	sprite.flip_h = fighter.facing < 0
	var anim := &"unarmed_idle"
	match Rules.base_weapon(fighter.weapon):
		Rules.Weapon.SWORD: anim = &"sword_idle"
		Rules.Weapon.SHIELD: anim = &"shield_idle"
		Rules.Weapon.GREATSWORD: anim = &"greatsword_charged_idle" if fighter.charged else &"greatsword_idle"
		Rules.Weapon.RAPIER: anim = &"rapier_idle"
		Rules.Weapon.STUN_SHIELD: anim = &"stun_shield_idle"
		Rules.Weapon.CROSSBOW: anim = &"crossbow_loaded_idle" if fighter.crossbow_loaded else &"crossbow_idle"
		Rules.Weapon.MEDKIT: anim = &"medkit_idle"
		Rules.Weapon.BOW: anim = &"bow_charged_idle" if fighter.charged else &"bow_idle"
		Rules.Weapon.STAFF, Rules.Weapon.SWAP_STAFF: anim = &"staff_idle"
	sprite.play(anim if sprite.sprite_frames.has_animation(anim) else &"unarmed_idle")

func play_projectiles(result: Dictionary, player_origin: Vector2, boss_origin: Vector2, player_facing: int, boss_facing: int) -> void:
	var swapped: bool = result.get("positions_swapped", false)
	var player_target := world_point(battle.player.x if swapped else battle.boss.x)
	var boss_target := world_point(battle.boss.x if swapped else battle.player.x)
	_play_projectile(player_sprite, boss_sprite, result.player_action, result.player_attack, player_origin, player_target, player_facing)
	_play_projectile(boss_sprite, player_sprite, result.boss_action, result.boss_attack, boss_origin, boss_target, boss_facing)

func _play_projectile(sprite: AnimatedSprite2D, defender: AnimatedSprite2D, action: Dictionary, attack: Dictionary, origin: Vector2, target: Vector2, facing: int) -> void:
	var impact_x := target.x - facing * _contact_offset(attack) if attack.hit or attack.reflected else INF
	var contact := _contact.bind(defender, attack, facing, exchange_id)
	if action.action == Rules.Action.SHOOT:
		var image := preload("res://assets/effects/arrow.png")
		var count := int(action.get("strike_count", 1))
		for index in range(count):
			var offset := (index - (count - 1) * 0.5) * FIGHTER_SCALE * 3.0
			projectile(origin + Vector2(0, offset), facing, image, impact_x, false, contact if index == 0 else Callable())
	elif action.action == Rules.Action.BOW_SHOOT:
		var image := preload(ASSETS + "effects/arrow.png")
		var uses_release_frame: bool = sprite == player_sprite or battle.stage_index in [-1, 4]
		if uses_release_frame and sprite.animation == &"bow_shoot" and sprite.frame == 0 and sprite.is_playing():
			pending_arrows[sprite] = func(): projectile(origin, facing, image, impact_x, false, contact)
		else:
			projectile(origin, facing, image, impact_x, false, contact)
	elif action.action == Rules.Action.STAFF_CAST or action.get("projectile", false):
		var rebound := _hurt.bind(sprite, attack.recoil, -facing, exchange_id)
		projectile(origin, facing, preload(ASSETS + "effects/magic_projectile.png"), impact_x, attack.reflected, contact, rebound)

func _release_arrow(sprite: AnimatedSprite2D) -> void:
	if pending_arrows.has(sprite):
		var launch := pending_arrows[sprite]
		pending_arrows.erase(sprite)
		launch.call()

func play_action(sprite: AnimatedSprite2D, action: Dictionary, fighter, damage: int, facing: int) -> void:
	_release_arrow(sprite)
	pending_hurt.erase(sprite)
	if fighter.health <= 0:
		sprite.flip_h = fighter.facing < 0
		sprite.stop()
		var final_ko: bool = battle.stage_index == 4 and (battle.player.health > 0 or battle.boss.health > 0)
		sprite.play(&"ending_death" if final_ko else &"death")
		return

	var anim := &""
	match int(action.action):
		Rules.Action.SWORD: anim = &"sword_attack"
		Rules.Action.RAPIER:
			anim = &"rapier_attack"
			if action.get("strike_count", 1) > 1:
				anim = &"knight_skill" if sprite.sprite_frames.has_animation(&"knight_skill") else &"rapier_double_attack"
		Rules.Action.GUARD: anim = &"shield_guard"
		Rules.Action.STUN_GUARD:
			anim = &"stun_shield_guard"
			if action.get("knockback_triggered", false) and sprite.sprite_frames.has_animation(&"stun_shield_skill"):
				anim = &"stun_shield_skill"
		Rules.Action.WINDUP: anim = &"greatsword_windup"
		Rules.Action.HEAVY_ATTACK: anim = &"greatsword_attack"
		Rules.Action.LOAD: anim = &"crossbow_load"
		Rules.Action.SHOOT: anim = &"crossbow_shoot"
		Rules.Action.HEAL: anim = &"medkit_heal"
		Rules.Action.BOW_DRAW: anim = &"bow_windup"
		Rules.Action.BOW_SHOOT: anim = &"bow_shoot"
		Rules.Action.STAFF_CAST:
			anim = &"staff_cast"
			if action.get("spell") == Rules.Spell.POPUP and sprite.sprite_frames.has_animation(&"mage_summon"):
				anim = &"mage_summon"
		Rules.Action.SWAP_CAST: anim = &"swap_cast" if sprite.sprite_frames.has_animation(&"swap_cast") else &"mage_move"
	if anim != &"" and not sprite.sprite_frames.has_animation(anim):
		anim = &""
	if anim == &"":
		play_idle(sprite, fighter)
		return
	sprite.flip_h = facing < 0
	sprite.stop()
	var duration := animation_seconds(sprite.sprite_frames, anim)
	if damage > 0:
		duration += animation_seconds(sprite.sprite_frames, &"hurt")
	# Leave two render frames for the changeover before the next input round.
	var speed := maxf(1.0, duration / (2.0 * battle.beat_seconds - 0.04))
	sprite.play(anim, speed)

func _melee_contact_time(sprite: AnimatedSprite2D) -> float:
	# The supplied sword, rapier and greatsword clips reach full extension on drawing four.
	if sprite.animation in [&"death", &"ending_death"]:
		return 0.06
	var frames := sprite.sprite_frames
	var length := 0.0
	for frame in mini(3, frames.get_frame_count(sprite.animation) - 1):
		length += frames.get_frame_duration(sprite.animation, frame)
	return maxf(0.04, length / (frames.get_animation_speed(sprite.animation) * maxf(0.01, absf(sprite.get_playing_speed()))))

func _fit_trade_to_contact(attacker: AnimatedSprite2D, defender: AnimatedSprite2D, action: int, damage: int) -> void:
	if damage <= 0 or action not in MELEE_ACTIONS or defender.get_playing_speed() <= 1.0:
		return
	if defender.sprite_frames.get_animation_loop(defender.animation) or defender.animation in [&"death", &"ending_death"]:
		return
	# Accelerating an action to make room for hurt can otherwise finish it before
	# the incoming sword lands. Keep the action visible through the contact frame.
	var clip := animation_seconds(defender.sprite_frames, defender.animation)
	var speed := maxf(1.0, clip / (_melee_contact_time(attacker) + 0.04))
	if speed < defender.get_playing_speed():
		defender.play(defender.animation, speed)

func _lunge(sprite: AnimatedSprite2D, facing: int, reach: float, contact_at: float) -> void:
	var pose := _new_pose(sprite)
	pose.tween_property(sprite, "offset:x", -1.5 * facing, contact_at * 0.55).set_trans(Tween.TRANS_SINE)
	pose.tween_property(sprite, "offset:x", reach * facing, contact_at * 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	pose.tween_property(sprite, "offset:x", 0.0, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func _new_pose(sprite: AnimatedSprite2D) -> Tween:
	if pose_tweens.has(sprite):
		pose_tweens[sprite].kill()
	sprite.self_modulate = Color.WHITE
	var tween := sprite.create_tween()
	pose_tweens[sprite] = tween
	return tween

func animation_seconds(frames: SpriteFrames, animation: StringName) -> float:
	var duration := 0.0
	for index in frames.get_frame_count(animation):
		duration += frames.get_frame_duration(animation, index)
	return duration / frames.get_animation_speed(animation)

func projectile(origin: Vector2, facing: int, image: Texture2D, impact_x: float, reflected: bool, contact: Callable, rebound := Callable()) -> void:
	var bolt := Sprite2D.new()
	bolt.texture = image
	bolt.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var launch_offset := 11.0 * FIGHTER_SCALE
	if is_finite(impact_x):
		launch_offset = minf(launch_offset, absf(impact_x - origin.x) * 0.4)
	bolt.position = origin + Vector2(launch_offset * facing, 2 * FIGHTER_SCALE)
	bolt.flip_h = facing < 0
	bolt.scale = Vector2.ONE * FIGHTER_SCALE
	# A one-pixel shadow keeps the artist's white bolt visible on the pale arena.
	var shadow := Sprite2D.new()
	shadow.texture = bolt.texture
	shadow.flip_h = bolt.flip_h
	shadow.position.y = 1
	shadow.self_modulate = INK
	shadow.show_behind_parent = true
	bolt.add_child(shadow)
	add_child(bolt)
	bolt.add_to_group(&"battle_projectiles")
	var tween := bolt.create_tween()
	if is_finite(impact_x):
		# The tip, rather than the center of the projectile, touches the target.
		var half_width := minf(image.get_width() * FIGHTER_SCALE * 0.5, absf(impact_x - bolt.position.x) * 0.5)
		tween.tween_property(bolt, "position:x", impact_x - half_width * facing, SWAP_PROJECTILE_TRAVEL)
		if contact.is_valid():
			tween.tween_callback(contact)
		if reflected:
			tween.tween_callback(func():
				bolt.flip_h = not bolt.flip_h
				shadow.flip_h = bolt.flip_h
			)
			tween.tween_property(bolt, "position:x", origin.x + half_width * facing, 0.25)
			tween.tween_callback(rebound)
	else:
		tween.tween_property(bolt, "position:x", 940.0 if facing > 0 else 20.0, 0.45)
	tween.tween_callback(bolt.queue_free)

func _contact_offset(attack: Dictionary) -> float:
	return 46.0 if attack.blocked else 18.0

func _contact(defender: AnimatedSprite2D, attack: Dictionary, facing: int, turn: int) -> void:
	if turn != exchange_id or battle.state != battle.State.RESOLVING:
		return
	var point := defender.position + Vector2(-_contact_offset(attack) * facing, 12)
	if attack.blocked:
		_burst(CombatBurst.Kind.GUARD, point, facing)
		if not attack.reflected:
			contact_sound.emit(BattleSfx.BLOCK)
		if attack.damage == 0 and not attack.reflected:
			var brace := _new_pose(defender)
			brace.tween_property(defender, "offset:x", facing * 1.6, 0.04)
			brace.tween_property(defender, "offset:x", 0.0, 0.12).set_trans(Tween.TRANS_SINE)
	if attack.damage > 0:
		_hurt(defender, attack.damage, facing, turn)

func _hurt(sprite: AnimatedSprite2D, damage: int, facing: int, turn: int) -> void:
	if turn != exchange_id or battle.state != battle.State.RESOLVING or damage <= 0:
		return
	contact_sound.emit(BattleSfx.PLAYER_HURT if sprite == player_sprite else BattleSfx.BOSS_HURT)
	if sprite.animation not in [&"death", &"ending_death", &"hurt"]:
		if sprite.sprite_frames.get_animation_loop(sprite.animation) or not sprite.is_playing():
			var fighter = battle.player if sprite == player_sprite else battle.boss
			sprite.flip_h = fighter.facing < 0
			var speed := maxf(1.0, animation_seconds(sprite.sprite_frames, &"hurt") / (0.7 * battle.beat_seconds))
			sprite.play(&"hurt", speed)
		else:
			# A committed swing or cast gets to finish before the hurt drawing takes over.
			var action_length := animation_seconds(sprite.sprite_frames, sprite.animation) / absf(sprite.get_playing_speed())
			var remaining := maxf(0.10, 2.0 * battle.beat_seconds - 0.04 - action_length)
			pending_hurt[sprite] = maxf(1.0, animation_seconds(sprite.sprite_frames, &"hurt") / remaining)
	var point := sprite.position + Vector2(-18 * facing, 12)
	_burst(CombatBurst.Kind.STRIKE, point, facing, damage >= 3)
	var pose := _new_pose(sprite)
	sprite.self_modulate = Color(1.6, 1.05, 0.86)
	pose.tween_property(sprite, "offset:x", facing * minf(6.0, 2.0 + damage), 0.045)
	pose.tween_property(sprite, "offset", Vector2.ZERO, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	pose.parallel().tween_property(sprite, "self_modulate", Color.WHITE, 0.11)
	_float_amount(sprite.position, "-%d" % damage, Color("#ffe7d5"), -facing)

func _melee_contact(attacker: AnimatedSprite2D, defender: AnimatedSprite2D, attack: Dictionary, facing: int, turn: int, knocked_back: bool, action: int) -> void:
	if turn != exchange_id or battle.state != battle.State.RESOLVING:
		return
	_contact(defender, attack, facing, turn)
	if action == Rules.Action.RAPIER and attack.damage > 0:
		contact_sound.emit(BattleSfx.RAPIER_HIT)
	if attack.recoil > 0:
		_hurt(attacker, attack.recoil, -facing, turn)
	if knocked_back:
		var fighter = battle.player if attacker == player_sprite else battle.boss
		_travel(attacker, world_point(fighter.x), Vector2.ZERO, false, false)

func _float_amount(point: Vector2, text: String, color: Color, side: int) -> void:
	var at := point + Vector2(side * 12 - 42, -101)
	var popup := label(effects, text, Rect2(at, Vector2(84, 38)), 24, color)
	popup.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	popup.add_theme_color_override("font_shadow_color", Color("28232c"))
	popup.add_theme_constant_override("shadow_offset_x", 2)
	popup.add_theme_constant_override("shadow_offset_y", 2)
	popup.pivot_offset = popup.size * 0.5
	popup.scale = Vector2.ONE * 1.28
	var tween := popup.create_tween()
	tween.tween_property(popup, "scale", Vector2.ONE, 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(popup, "position", at + Vector2(side * 10, -28), 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(popup, "modulate:a", 0.0, 0.16)
	tween.tween_callback(popup.queue_free)

func show_outcome(result: Dictionary) -> void:
	_update_spell_popup(battle.player.popup_blocked)
	player_bar.play_outcome(int(result.player_damage), int(result.player_heal))
	boss_bar.play_outcome(int(result.boss_damage), int(result.boss_heal))
	_fit_trade_to_contact(player_sprite, boss_sprite, result.player_action.action, result.player_attack.damage)
	_fit_trade_to_contact(boss_sprite, player_sprite, result.boss_action.action, result.boss_attack.damage)
	for pair in [[player_sprite, boss_sprite, result.player_action, result.player_attack, result.player_heal, result.player_knocked_back],
			[boss_sprite, player_sprite, result.boss_action, result.boss_attack, result.boss_heal, result.boss_knocked_back]]:
		var actor: AnimatedSprite2D = pair[0]
		var target: AnimatedSprite2D = pair[1]
		var action: Dictionary = pair[2]
		var attack: Dictionary = pair[3]
		var heal: int = pair[4]
		if heal > 0:
			_burst(CombatBurst.Kind.HEAL, actor.position + Vector2(0, -20), 1)
			_float_amount(actor.position, "+%d" % heal, CombatBurst.MINT, 1)
		if action.action in MELEE_ACTIONS:
			var facing := -1 if actor.flip_h else 1
			var contact_at := _melee_contact_time(actor)
			if actor.animation not in [&"death", &"ending_death"]:
				var reach := 3.0
				if attack.hit:
					var foe = battle.boss if actor == player_sprite else battle.player
					var gap := absf(world_point(foe.x).x - actor.position.x) - _contact_offset(attack)
					reach = clampf(gap / FIGHTER_SCALE - 20.0, 1.0, 25.0)
				_lunge(actor, facing, reach, contact_at)
			if attack.hit:
				var contact := create_tween()
				contact.tween_interval(contact_at)
				contact.tween_callback(_melee_contact.bind(actor, target, attack, facing, exchange_id, pair[5], action.action))
