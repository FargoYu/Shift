extends RefCounted
## Runtime tuning is loaded once at the loadout screen; each match uses a snapshot.

const Rules = preload("res://scripts/battle_rules.gd")
const DEFAULT_BOSS_ACCURACY := 0.93

const DEFAULTS := {
	"arena_min": 0.0,
	"arena_max": 6.0,
	"player_start_x": 1.5,
	"boss_start_x": 4.5,
	"move_distance": 1.0,
	"unit_range": 1.0,
	"max_health": 7,
	"heal_amount": 1,
	"crossbow_damage": 2,
	"crossbow_range": 1000.0,
	"sequence_length": 5,
	"player_sequence": [0, 1, 2, 0, 1],
	"boss_sequence_length": 5,
	"boss_weapon_pool": [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
	"boss_weapon_weights": {},
	"boss_no_adjacent_duplicates": true,
	"boss_require_attack": true,
	"boss_seed": -1,
	"boss_accuracy": DEFAULT_BOSS_ACCURACY,
	"aggressiveness": 0.55,
	"beat_offset_seconds": 0.0,
	"input_window_seconds": 0.23,
	"show_ai_debug": false,
}

static func defaults() -> Dictionary:
	return DEFAULTS.duplicate(true)

static func load_config(path: String = "res://config/battle.json") -> Dictionary:
	var config := defaults()
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			config.merge(parsed, true)
		else:
			push_warning("SHIFT: invalid battle config; using defaults: " + path)
	return validate(config)

static func validate(source: Dictionary) -> Dictionary:
	var config := defaults()
	config.merge(source, true)
	# Treat invalid editor input as defaults instead of allowing broken match state.
	for key in DEFAULTS:
		if DEFAULTS[key] is float or DEFAULTS[key] is int:
			if not (config[key] is float or config[key] is int) or not is_finite(float(config[key])):
				config[key] = DEFAULTS[key]
	# These define the six-cell board, not free-form continuous arena tuning.
	for key in ["arena_min", "arena_max", "move_distance", "player_start_x", "boss_start_x"]:
		config[key] = DEFAULTS[key]
	config.unit_range = maxf(0.01, float(config.unit_range))
	config.max_health = clampi(int(config.max_health), 1, 99)
	config.heal_amount = clampi(int(config.heal_amount), 0, 99)
	config.crossbow_damage = clampi(int(config.crossbow_damage), 0, 99)
	config.crossbow_range = maxf(0.01, float(config.crossbow_range))
	config.sequence_length = Rules.SLOT_COUNT
	config.boss_sequence_length = Rules.SLOT_COUNT
	config.aggressiveness = clampf(float(config.aggressiveness), 0.0, 1.0)
	config.boss_accuracy = clampf(float(config.boss_accuracy), 0.0, 1.0)
	config.boss_seed = int(config.boss_seed)
	config.input_window_seconds = clampf(float(config.input_window_seconds), 0.01, 0.23)
	for key in ["player_sequence", "boss_weapon_pool"]:
		if not config[key] is Array:
			config[key] = DEFAULTS[key].duplicate()
		else:
			var valid: Array = []
			for weapon in config[key]:
				if not (weapon is int or weapon is float):
					continue
				var id := int(weapon)
				if id >= 0 and id < Rules.Weapon.size() and (key != "player_sequence" or Rules.base_weapon(id) == id):
					valid.append(id)
			config[key] = valid if not valid.is_empty() else DEFAULTS[key].duplicate()
	var player_items: Array = config.player_sequence.duplicate()
	config.player_sequence = []
	for slot in range(Rules.SLOT_COUNT):
		config.player_sequence.append(player_items[slot % player_items.size()])
	if not config.boss_weapon_weights is Dictionary:
		config.boss_weapon_weights = DEFAULTS.boss_weapon_weights.duplicate()
	for key in ["boss_no_adjacent_duplicates", "boss_require_attack", "show_ai_debug"]:
		if not config[key] is bool:
			config[key] = DEFAULTS[key]
	return config
