extends RefCounted
## Player progress and options shared by the title, map, and reusable duel.

const SAVE_PATH := "user://campaign.cfg"
const W = preload("res://scripts/battle_rules.gd").Weapon
const STARTERS := [W.SWORD, W.SHIELD, W.GREATSWORD]
const REWARDS := [[W.BOW, W.CROSSBOW], [W.RAPIER], [W.STUN_SHIELD], [W.STAFF, W.SWAP_STAFF, W.MEDKIT], []]
const DEFAULT_LOADOUT := [W.SWORD, W.SHIELD, W.GREATSWORD, W.SWORD, W.SHIELD]

var cleared := 0
var bad_ending_seen := false
var loadout: Array = DEFAULT_LOADOUT.duplicate()
var volume := 0.85
var fullscreen := false

func read() -> void:
	var settings := ConfigFile.new()
	if settings.load(SAVE_PATH) != OK:
		return
	var count: Variant = settings.get_value("campaign", "cleared", 0)
	cleared = clampi(count, 0, REWARDS.size()) if count is int else 0
	var seen: Variant = settings.get_value("campaign", "bad_ending_seen", false)
	bad_ending_seen = seen is bool and seen
	update_loadout(settings.get_value("campaign", "loadout", DEFAULT_LOADOUT))
	var saved_volume: Variant = settings.get_value("settings", "volume", volume)
	if (saved_volume is int or saved_volume is float) and is_finite(float(saved_volume)):
		volume = clampf(float(saved_volume), 0.0, 1.0)
	var saved_fullscreen: Variant = settings.get_value("settings", "fullscreen", false)
	fullscreen = saved_fullscreen is bool and saved_fullscreen

func save() -> void:
	var settings := ConfigFile.new()
	settings.set_value("campaign", "cleared", cleared)
	settings.set_value("campaign", "bad_ending_seen", bad_ending_seen)
	settings.set_value("campaign", "loadout", loadout)
	settings.set_value("settings", "volume", volume)
	settings.set_value("settings", "fullscreen", fullscreen)
	var temporary_path := "%s.%d.tmp" % [SAVE_PATH, OS.get_process_id()]
	var result := settings.save(temporary_path)
	if result == OK:
		result = DirAccess.rename_absolute(temporary_path, SAVE_PATH)
	if result != OK:
		push_warning("Could not save SHIFT campaign progress (%s)." % error_string(result))

func weapons() -> Array:
	var available := STARTERS.duplicate()
	for index in range(cleared):
		available.append_array(REWARDS[index])
	return available

static func reward_stage(weapon: int) -> int:
	for stage in REWARDS.size():
		if weapon in REWARDS[stage]:
			return stage
	return -1

func next_stage() -> int:
	return mini(cleared, REWARDS.size() - 1)

func update_loadout(value: Variant) -> void:
	var allowed := weapons()
	var sequence := DEFAULT_LOADOUT.duplicate()
	if value is Array:
		for index in range(mini(value.size(), sequence.size())):
			var weapon: Variant = value[index]
			if weapon is int and weapon in allowed:
				sequence[index] = weapon
	loadout = sequence

func clear_stage(index: int) -> void:
	if index == cleared and cleared < REWARDS.size():
		cleared += 1

func reset_clears() -> void:
	cleared = 0
	update_loadout(loadout)
