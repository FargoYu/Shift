extends Node2D
## Choices commit during input; movement and combat resolve simultaneously.
const Rules = preload("res://scripts/battle_rules.gd")
const AI = preload("res://scripts/boss_ai.gd")
const Config = preload("res://scripts/battle_config.gd")
const EnemyLoadouts = preload("res://scripts/enemy_loadouts.gd")
const View = preload("res://scripts/battle_view.gd")
const BattleSfx = preload("res://scripts/battle_sfx.gd")
const PageReveal = preload("res://scripts/page_reveal.gd")
const TRACK_FILES := ["archer", "knight", "warlord", "mage", "mirror"]
var beat_seconds: float
var round_seconds: float:
	get: return (Rules.INPUT_BEATS + 3) * beat_seconds
var input_seconds: float:
	get: return (Rules.INPUT_BEATS + 1) * beat_seconds
signal battle_started
signal battle_finished(outcome: String, muted: bool)
signal mute_changed(muted: bool)
signal campaign_won(saved_loadout: Array)
signal campaign_exit(outcome: String, saved_loadout: Array)
const STAGES := ["ARCHER", "KNIGHT", "WARLORD", "MAGE", "MIRROR"]
const ROLES := ["archer", "knight", "warlord", "mage", "boss_blackhair"]
var stage_index := -1
var bad_ending_seen := false
var leaving := false
var duel_paused := false
var menu_shift_origin := -1
var player_history: Array[int] = []
var recent_states: Array[Array] = []

func configure_campaign(stage: int, equipment: Array, saved_loadout: Array) -> void:
	stage_index = clampi(stage, 0, 4)
	unlocked_weapons = equipment.filter(func(id): return Rules.base_weapon(id) == id)
	loadout = saved_loadout.duplicate()

func exit_to_campaign(outcome: String) -> void:
	if leaving or stage_index < 0:
		return
	leaving = true
	_clear_spell_popup()
	set_process(false)
	set_process_unhandled_key_input(false)
	music.stop()
	sfx.stop_all()
	_release_pause()
	campaign_exit.emit(outcome, loadout.duplicate())

enum State { WAITING, INPUT, RESOLVING, FINISHED }
@export var beat_offset_seconds := 0.0
var state := State.WAITING
var config: Dictionary = {}
var player = Rules.Fighter.new()
var boss = Rules.Fighter.new()
const STARTER_WEAPONS := [Rules.Weapon.SWORD, Rules.Weapon.SHIELD, Rules.Weapon.GREATSWORD]
var unlocked_weapons := STARTER_WEAPONS.duplicate()
var loadout: Array = []
var selected_slot := 0
var player_choice := Rules.Choice.HOLD
var boss_choice := Rules.Choice.HOLD
var ai_decision: Dictionary = {}
var turns_completed := 0
var round_start := 0.0
var input_consumed := false
var judgment := Rules.Judgment.NONE
var battle_result := ""
var pending_result := ""
var clear_player_hp_on_resolution := false
var clear_boss_hp_on_resolution := false
var result_time := 0.0
var _audio_latency := 0.0
var _audio_length := 0.0
var _audio_loop_offset := 0.0
var _last_playback := 0.0
var _last_music_time := 0.0
var debug_visible := false
var rng := RandomNumberGenerator.new()
var view
var player_sprite: AnimatedSprite2D
var boss_sprite: AnimatedSprite2D
var music: AudioStreamPlayer
var sfx: BattleSfx

func _ready() -> void:
	config = Config.load_config()
	if loadout.is_empty():
		loadout = config.player_sequence.duplicate()
	loadout.resize(5)
	# Older or custom sequences may include items the player has yet to unlock.
	for index in range(loadout.size()):
		if loadout[index] == null or loadout[index] not in unlocked_weapons:
			loadout[index] = STARTER_WEAPONS[index % STARTER_WEAPONS.size()]
	beat_offset_seconds = float(config.beat_offset_seconds)
	debug_visible = bool(config.show_ai_debug)
	rng.randomize()
	view = View.new()
	add_child(view)
	view.build(self)
	view.result_panel.resume_requested.connect(_resume_battle)
	player_sprite = view.player_sprite
	boss_sprite = view.boss_sprite
	music = AudioStreamPlayer.new()
	var track := load("res://assets/audio/music/%s.ogg" % TRACK_FILES[stage_index if stage_index >= 0 else 4]) as AudioStreamOggVorbis
	music.stream = track
	beat_seconds = 60.0 / track.bpm
	music.volume_db = -10
	add_child(music)
	sfx = BattleSfx.new()
	add_child(sfx)
	view.contact_sound.connect(sfx.play_contact)
	_audio_latency = AudioServer.get_output_latency()
	_audio_length = track.beat_count * beat_seconds
	view.refresh_slots()
	PageReveal.play(self)

func _assign_weapon(id: int) -> void:
	if state != State.WAITING or id < 0 or id >= Rules.Weapon.size() or Rules.base_weapon(id) != id:
		return
	if id not in unlocked_weapons:
		view.bag.describe(id)
		return
	loadout[selected_slot] = id
	view.refresh_slots()

func _reorder(direction: int) -> void:
	if state != State.WAITING:
		return
	menu_shift_origin = -1
	var previous_slot := selected_slot
	var other := posmod(selected_slot + direction, loadout.size())
	var weapon: int = loadout[selected_slot]
	loadout[selected_slot] = loadout[other]
	loadout[other] = weapon
	selected_slot = other
	view.refresh_slots()
	view.bag.play_reorder(previous_slot, other)

func _input(event: InputEvent) -> void:
	if leaving:
		return
	if state in [State.INPUT, State.RESOLVING]:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_pause_battle()
		elif event is InputEventKey and event.keycode == KEY_SHIFT:
			get_viewport().set_input_as_handled()
			if event.pressed and not event.echo:
				_handle_shift(_music_time())
		return
	if event is InputEventMouseButton and event.pressed:
		menu_shift_origin = -1
	var key := event as InputEventKey
	if key == null or key.echo:
		return
	if key.keycode != KEY_SHIFT:
		if key.pressed:
			menu_shift_origin = -1
		return
	# In a menu, Shift can be the first half of Shift+Tab. Commit a solo tap
	# on release. Battle judgments sample the downstroke.
	get_viewport().set_input_as_handled()
	if key.pressed:
		menu_shift_origin = state
	elif menu_shift_origin == state:
		menu_shift_origin = -1
		if state == State.WAITING:
			_start_battle()
		else:
			_proceed()

func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_F3:
		debug_visible = not debug_visible
		view.update_debug()
	elif key.keycode == KEY_M and key.ctrl_pressed:
		sfx.muted = not sfx.muted
		music.volume_db = -80 if sfx.muted else -10
		mute_changed.emit(sfx.muted)
	elif key.keycode in [KEY_COMMA, KEY_M] and not key.is_command_or_control_pressed() and not key.alt_pressed:
		if not leaving and not duel_paused and state in [State.INPUT, State.RESOLVING] and pending_result.is_empty():
			get_viewport().set_input_as_handled()
			if key.keycode == KEY_COMMA:
				clear_player_hp_on_resolution = true
			else:
				clear_boss_hp_on_resolution = true
	elif key.keycode == KEY_ESCAPE and stage_index >= 0 and state == State.WAITING:
		exit_to_campaign("MAP")
	elif state == State.WAITING and key.keycode in [KEY_LEFT, KEY_RIGHT]:
		_reorder(-1 if key.keycode == KEY_LEFT else 1)

func _start_battle() -> void:
	if state != State.WAITING:
		return
	menu_shift_origin = -1
	player = Rules.Fighter.new()
	boss = Rules.Fighter.new()
	if int(config.boss_seed) >= 0:
		rng.seed = int(config.boss_seed)
	player.configure_sequence(loadout.duplicate())
	if stage_index >= 0:
		boss.configure_sequence(EnemyLoadouts.pick(stage_index, rng))
	else:
		boss.configure_sequence(AI.generate_sequence(config, rng))
	player_history.clear()
	recent_states.clear()
	for fighter in [player, boss]:
		fighter.max_health = int(config.get("max_health", 7))
		fighter.health = fighter.max_health
		fighter.move_distance = float(config.get("move_distance", 1.0))
	player.x = float(config.get("player_start_x", 1.5))
	boss.x = float(config.get("boss_start_x", 4.5))
	player.facing = 1
	boss.facing = -1
	turns_completed = 0
	input_consumed = false
	battle_result = ""
	pending_result = ""
	clear_player_hp_on_resolution = false
	clear_boss_hp_on_resolution = false
	_audio_loop_offset = 0
	_last_playback = 0
	_last_music_time = 0
	round_start = beat_offset_seconds
	view.set_arena_active(true)
	view.bag.hide()
	view.result_panel.hide()
	view.hud.show()
	view.last_exchange = ""
	battle_started.emit()
	music.play()
	_begin_round()
	view.refresh_combat(false)
	PageReveal.play(self)

func _process(_delta: float) -> void:
	if state == State.INPUT or state == State.RESOLVING:
		_advance_to_time(_music_time())

func _music_time() -> float:
	if duel_paused:
		return _last_music_time
	var playback := music.get_playback_position()
	if _audio_length > 0 and playback < _last_playback - _audio_length * 0.5:
		_audio_loop_offset += _audio_length
	_last_playback = playback
	_last_music_time = maxf(_last_music_time, _audio_loop_offset + playback + AudioServer.get_time_since_last_mix() - _audio_latency)
	return _last_music_time

func _advance_to_time(now: float) -> void:
	if duel_paused:
		return
	while state == State.INPUT or state == State.RESOLVING:
		if state == State.INPUT:
			view.update_timeline(now)
			if now < round_start + input_seconds:
				return
			_resolve_round(now)
		else:
			if not pending_result.is_empty():
				if now >= result_time:
					_end_battle(pending_result)
				return
			if now < round_start + round_seconds:
				return
			round_start += round_seconds
			_begin_round()

func _handle_shift(now: float) -> void:
	if leaving or duel_paused:
		return
	_advance_to_time(now)
	if state not in [State.INPUT, State.RESOLVING] or not pending_result.is_empty():
		return
	if player.popup_blocked:
		view.feedback = "CLICK X TO UNLOCK SHIFT"
		view.timeline.flash(false)
		view.timeline.show_judgment("CLOSE THE POPUP")
		sfx.play_popup_alert()
		return
	if input_consumed:
		return
	if state == State.RESOLVING:
		judgment = Rules.Judgment.MISS
		view.feedback = "MISS"
		view.timeline.show_judgment("MISS")
		return
	# Judge the timestamp against beat centers, not the full visible beat cell.
	# A miss changes no intention and does not spend the one valid action.
	var window: float = config.get("input_window_seconds", Rules.INPUT_WINDOW_SECONDS)
	judgment = Rules.judge_input(now, round_start, window, beat_seconds)
	if judgment == Rules.Judgment.MISS:
		view.timeline.flash(false)
		view.feedback = "MISS"
		view.timeline.show_judgment("MISS")
		return
	player_choice = Rules.input_choice(now, round_start, window, beat_seconds)
	input_consumed = true
	if player.stunned:
		view.feedback = "STUNNED"
		view.timeline.show_judgment("STUNNED")
	else:
		var action := choice_name(player_choice)
		view.feedback = "SUCCESS / %s" % action
		view.timeline.flash(true)
		view.timeline.show_judgment(view.equipment_action_name(player) if player_choice == Rules.Choice.USE else action, true)

func dismiss_spell_popup() -> void:
	if leaving or duel_paused or not pending_result.is_empty() or state not in [State.INPUT, State.RESOLVING] or not player.popup_blocked:
		return
	_clear_spell_popup()
	view.feedback = "SHIFT UNLOCKED"
	view.timeline.show_judgment("SHIFT UNLOCKED")

func _clear_spell_popup() -> void:
	if player.popup_blocked:
		player.popup_blocked = false
		view._update_spell_popup(false)

func choice_name(choice: int) -> String:
	return Rules.choice_name(choice).to_upper()

func _begin_round() -> void:
	state = State.INPUT
	input_consumed = false
	judgment = Rules.Judgment.NONE
	player_choice = Rules.Choice.HOLD
	# Commit before the player enters this round's input.
	ai_decision = AI.commit_action(AI.choose_action(boss, player, config, player_history, recent_states), rng, config)
	boss_choice = ai_decision.get("choice", Rules.Choice.HOLD)
	view.feedback = "READY"
	if player.stunned:
		view.feedback = "STUNNED"
	view.timeline.clear_cursor()
	view.play_idle(player_sprite, player)
	view.play_idle(boss_sprite, boss)
	view.refresh_sequences()
	view.refresh_intent()
	view.update_debug()

func _resolve_round(now: float) -> void:
	state = State.RESOLVING
	view.timeline.clear_cursor(false)
	if not input_consumed:
		judgment = Rules.Judgment.MISS
	var player_cell: int = player.cell
	var boss_cell: int = boss.cell
	var player_origin: Vector2 = view.world_point(player.x)
	var boss_origin: Vector2 = view.world_point(boss.x)
	var player_facing: int = player.facing
	var boss_facing: int = boss.facing
	recent_states.append(AI.state_key(player, boss))
	if recent_states.size() > AI.STATE_HISTORY_LIMIT:
		recent_states.pop_front()
	var popup_was_open: bool = player.popup_blocked
	if not player.stunned and not popup_was_open:
		player_history.append(AI.relative_player_choice(player_choice, player, boss))
		if player_history.size() > AI.HISTORY_LIMIT:
			player_history.pop_front()
	var result: Dictionary = Rules.resolve_round(player, boss, player_choice, boss_choice, config)
	if clear_player_hp_on_resolution:
		result.player_damage += player.health
		player.health = 0
		clear_player_hp_on_resolution = false
	if clear_boss_hp_on_resolution:
		result.boss_damage += boss.health
		boss.health = 0
		clear_boss_hp_on_resolution = false
	var on_time := now < round_start + round_seconds
	var show_exchange: bool = on_time or player.health == 0 or boss.health == 0
	sfx.play_round(result, player.cell != player_cell or boss.cell != boss_cell, on_time)
	if not popup_was_open and player.popup_blocked and player.health > 0 and boss.health > 0:
		sfx.play_popup_alert()
	view.refresh_combat(show_exchange, result)
	if show_exchange:
		view.play_action(player_sprite, result.player_action, player, result.player_damage, player_facing)
		view.play_action(boss_sprite, result.boss_action, boss, result.boss_damage, boss_facing)
		view.play_projectiles(result, player_origin, boss_origin, player_facing, boss_facing)
		view.show_outcome(result)
	turns_completed += 1
	var player_feedback := "MISS" if judgment == Rules.Judgment.MISS else choice_name(player_choice)
	var boss_feedback := "MISS" if ai_decision.get("missed", false) else choice_name(boss_choice)
	view.feedback = "%s   /   BOSS: %s" % [player_feedback, boss_feedback]
	view.last_exchange = "You: -%d +%d HP   /   Boss: -%d +%d HP   /   Gap %.2f" % [result.player_damage, result.player_heal, result.boss_damage, result.boss_heal, absf(player.x - boss.x)]
	view.update_debug()
	if player.health == 0 and boss.health == 0:
		pending_result = "DRAW"
	elif boss.health == 0:
		pending_result = "VICTORY"
	elif player.health == 0:
		pending_result = "DEFEAT"
	if not pending_result.is_empty():
		result_time = now
		for sprite: AnimatedSprite2D in [player_sprite, boss_sprite]:
			if sprite.animation not in [&"death", &"ending_death"]:
				continue
			result_time = maxf(result_time, now + view.animation_seconds(sprite.sprite_frames, sprite.animation))

func _end_battle(result: String) -> void:
	state = State.FINISHED
	_clear_spell_popup()
	battle_result = result
	music.stop()
	battle_finished.emit(result, sfx.muted)
	if stage_index >= 0 and result == "VICTORY":
		campaign_won.emit(loadout.duplicate())
	if stage_index == 4 and result != "DRAW":
		exit_to_campaign(result)
		return
	view.result_panel.present(result)
	view.debug_panel.hide()

func _pause_battle() -> void:
	if leaving or get_tree().paused or state not in [State.INPUT, State.RESOLVING]:
		return
	# Settle any beat already heard before freezing the soundtrack and actors.
	_advance_to_time(_music_time())
	if leaving or state == State.FINISHED:
		return
	PageReveal.cancel(self)
	duel_paused = true
	get_tree().paused = true
	view.result_panel.present_pause(stage_index >= 0)

func _release_pause() -> void:
	if duel_paused:
		duel_paused = false
		get_tree().paused = false

func _resume_battle() -> void:
	if duel_paused:
		view.result_panel.hide()
		_release_pause()

func _exit_tree() -> void:
	_release_pause()

func _proceed() -> void:
	if stage_index >= 0:
		exit_to_campaign("MAP" if duel_paused else battle_result)
	else:
		_return_to_setup()

func _retry_battle() -> void:
	if duel_paused or state == State.FINISHED:
		_return_to_setup(false)
		_start_battle()

func _return_to_setup(reveal := true) -> void:
	_clear_spell_popup()
	view.set_arena_active(false)
	state = State.WAITING
	music.stop()
	sfx.stop_all()
	view.result_panel.hide()
	_release_pause()
	view.hud.hide()
	view.debug_panel.hide()
	view.bag.show()
	player_sprite.play("unarmed_idle")
	boss_sprite.play("unarmed_idle")
	if reveal:
		PageReveal.play(self, true)
