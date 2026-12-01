extends Node

const Rules = preload("res://scripts/battle_rules.gd")
const SWING = preload("res://assets/audio/sfx/sword_swing.ogg")
const LUNGE = preload("res://assets/audio/sfx/rapier_lunge.ogg")
const LOAD_BOLT = preload("res://assets/audio/sfx/crossbow_load.ogg")
const FIRE = preload("res://assets/audio/sfx/crossbow_fire.ogg")
const RAPIER_HIT = preload("res://assets/audio/sfx/rapier_hit.ogg")
const BLOCK = preload("res://assets/audio/sfx/shield_block_sfx.ogg")
const MOVE = preload("res://assets/audio/sfx/move.ogg")
const HEAL = preload("res://assets/audio/sfx/heal.ogg")
const PLAYER_HURT = preload("res://assets/audio/sfx/player_get_hit.ogg")
const BOSS_HURT = preload("res://assets/audio/sfx/enemy_get_hit.ogg")
const POPUP_ALERT = preload("res://assets/audio/sfx/popup_alert.ogg")

const ACTION_SOUNDS := {
	Rules.Action.SWORD: SWING, Rules.Action.HEAVY_ATTACK: SWING,
	Rules.Action.RAPIER: LUNGE, Rules.Action.LOAD: LOAD_BOLT, Rules.Action.SHOOT: FIRE,
	Rules.Action.BOW_DRAW: LOAD_BOLT, Rules.Action.BOW_SHOOT: FIRE,
}
# The supplied heal and reload clips are quieter than the weapon impacts.
const LEVELS_DB := {HEAL: 6.0, LOAD_BOLT: -2.0, PLAYER_HURT: -10.0, MOVE: -8.0}
var pending_contacts: Dictionary = {}
var mix_attenuation := 0.0
var popup_voice := AudioStreamPlayer.new()

var muted := false:
	set(value):
		muted = value
		if muted:
			stop_all()

func _ready() -> void:
	popup_voice.stream = POPUP_ALERT
	popup_voice.volume_db = -10.0
	add_child(popup_voice)

func play_popup_alert() -> void:
	if not muted:
		popup_voice.play()

func play_round(result: Dictionary, moved: bool, audible := true) -> void:
	pending_contacts.clear()
	if muted or not audible:
		return
	# Action cues start on the beat. Reserve impact cues for the contact frames.
	var sounds := {}
	for action in [result.player_action.action, result.boss_action.action]:
		if ACTION_SOUNDS.has(action):
			sounds[ACTION_SOUNDS[action]] = true
	for attack: Dictionary in [result.player_attack, result.boss_attack]:
		if attack.blocked and not attack.reflected:
			pending_contacts[BLOCK] = true
	if (result.player_action.action == Rules.Action.RAPIER and result.player_attack.damage > 0
			or result.boss_action.action == Rules.Action.RAPIER and result.boss_attack.damage > 0):
		pending_contacts[RAPIER_HIT] = true
	if moved:
		sounds[MOVE] = true
	if result.player_heal > 0 or result.boss_heal > 0:
		sounds[HEAL] = true
	if result.player_damage > 0:
		pending_contacts[PLAYER_HURT] = true
	if result.boss_damage > 0:
		pending_contacts[BOSS_HURT] = true
	mix_attenuation = linear_to_db(sqrt(float(maxi(1, sounds.size() + pending_contacts.size()))))
	for stream: AudioStream in sounds:
		_play(stream)

func play_contact(stream: AudioStream) -> void:
	if pending_contacts.erase(stream):
		_play(stream)

func _play(stream: AudioStream) -> void:
	var voice := AudioStreamPlayer.new()
	voice.stream = stream
	voice.volume_db = float(LEVELS_DB.get(stream, -6.0)) - mix_attenuation
	add_child(voice)
	voice.finished.connect(voice.queue_free)
	voice.play()

func stop_all() -> void:
	pending_contacts.clear()
	for voice: AudioStreamPlayer in get_children():
		voice.stop()
		if voice != popup_voice:
			voice.queue_free()
