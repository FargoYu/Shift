extends RefCounted
## Simultaneous combat on six cells. x measures cells, including shared half-cells.

enum Weapon {
	SWORD, SHIELD, GREATSWORD, RAPIER, STUN_SHIELD, CROSSBOW, MEDKIT, BOW, STAFF, SWAP_STAFF,
	RAPIER_DOUBLE, CROSSBOW_DOUBLE, STUN_SHIELD_KNOCKBACK, STAFF_POPUP, STAFF_SWAP,
}
enum Action { SWORD, GUARD, WINDUP, HEAVY_ATTACK, RAPIER, STUN_GUARD, LOAD, SHOOT, PREPARE_HEAL, HEAL, STUNNED, MOVE, IDLE, SWITCH, BOW_DRAW, BOW_SHOOT, STAFF_CAST, SWAP_CAST }
enum Spell { BASIC, POPUP, SWAP }
enum Choice { HOLD, MOVE_LEFT, SWITCH, MOVE_RIGHT, USE }
enum Judgment { NONE, SUCCESS, MISS }

const SLOT_COUNT := 5
const MAX_HEALTH := 7
const ARENA_CELLS := 6
const BPM := 130.0
const BEAT_SECONDS := 60.0 / BPM
const INPUT_BEATS := 8
const LEAD_IN_SECONDS := BEAT_SECONDS
const INPUT_WINDOW_SECONDS := 0.23
const INPUT_SECONDS := (INPUT_BEATS + 1) * BEAT_SECONDS
const PLAYER_SEQUENCE := [Weapon.SWORD, Weapon.SHIELD, Weapon.GREATSWORD, Weapon.CROSSBOW, Weapon.MEDKIT]
const BOSS_SEQUENCE := [Weapon.SHIELD, Weapon.SWORD]
const ACTION_SLOTS := [1, 3, 5, 7]
const WEAPON_NAMES := [
	"Sword", "Buckler", "Greatsword", "Rapier", "Heavy shield", "Crossbow", "Potion", "Bow", "Staff", "Swap staff",
	"Double-thrust rapier", "Double-shot crossbow", "Knockback shield", "Popup staff", "Projectile swap staff",
]
const CHOICE_NAMES := ["Miss / idle", "Move left", "Switch", "Move right", "Use equipment"]
const EPSILON := 0.000001

class Fighter:
	var max_health := MAX_HEALTH
	var health := MAX_HEALTH
	var weapon: Weapon
	var sequence: Array = []
	var sequence_index := 0
	var x := 0.5
	# Cell ownership is derived from x, avoiding a second position that can drift.
	var cell: int:
		get: return clampi(floori(x), 0, ARENA_CELLS - 1)
		set(value): x = float(clampi(value, 0, ARENA_CELLS - 1)) + 0.5
	var facing := 1
	var move_distance := 1.0
	var charged := false
	var crossbow_loaded := false
	var medkit_ready := false
	var stunned := false
	var mage_spells := false
	var next_spell := Spell.BASIC
	var popup_blocked := false

	func _init(initial_weapon: Weapon = Weapon.SWORD) -> void:
		weapon = initial_weapon
		sequence = [initial_weapon]

	func configure_sequence(weapons: Array) -> void:
		sequence = []
		for entry in weapons:
			if int(entry) >= Weapon.SWORD and int(entry) < Weapon.size():
				sequence.append(int(entry))
		if sequence.is_empty():
			sequence = [Weapon.SWORD]
		sequence_index = 0
		weapon = sequence[0]
		charged = false
		crossbow_loaded = false
		medkit_ready = false
		popup_blocked = false
		next_spell = Spell.BASIC

	func duplicate_state() -> Fighter:
		var copy := Fighter.new(weapon)
		copy.sequence = sequence.duplicate()
		copy.sequence_index = sequence_index
		copy.health = health
		copy.max_health = max_health
		copy.x = x
		copy.facing = facing
		copy.move_distance = move_distance
		copy.charged = charged
		copy.crossbow_loaded = crossbow_loaded
		copy.medkit_ready = medkit_ready
		copy.stunned = stunned
		copy.mage_spells = mage_spells
		copy.next_spell = next_spell
		copy.popup_blocked = popup_blocked
		return copy

	func switch_weapon(weapons: Array = []) -> void:
		# Track the index, not find(weapon): repeated entries are legal loadouts.
		if not weapons.is_empty() and sequence != weapons:
			sequence = weapons.duplicate()
			sequence_index = maxi(0, sequence.find(weapon))
		if sequence.is_empty():
			return
		sequence_index = (sequence_index + 1) % sequence.size()
		var previous := weapon
		weapon = sequence[sequence_index]
		if previous != weapon:
			charged = false
			medkit_ready = false
		# Bolts belong to the fighter and remain loaded while unequipped.

	func resolve_action(choice: int = Choice.HOLD) -> Dictionary:
		# medkit_ready is retained for old saved state, but healing is now immediate.
		medkit_ready = false
		if health <= 0:
			return {"action": Action.IDLE}
		if stunned:
			stunned = false
			charged = false
			return {"action": Action.STUNNED}
		if choice in [Choice.MOVE_LEFT, Choice.MOVE_RIGHT]:
			charged = false
			return {"action": Action.MOVE}
		if choice == Choice.SWITCH:
			return {"action": Action.SWITCH}
		if choice != Choice.USE:
			return {"action": Action.IDLE}
		match weapon:
			Weapon.SHIELD:
				return {"action": Action.GUARD}
			Weapon.STUN_SHIELD:
				return {"action": Action.STUN_GUARD}
			Weapon.STUN_SHIELD_KNOCKBACK:
				return {"action": Action.STUN_GUARD, "knockback": true}
			Weapon.GREATSWORD:
				if not charged:
					charged = true
					return {"action": Action.WINDUP}
				charged = false
				return {"action": Action.HEAVY_ATTACK}
			Weapon.RAPIER:
				return {"action": Action.RAPIER}
			Weapon.RAPIER_DOUBLE:
				return {"action": Action.RAPIER, "strike_count": 2}
			Weapon.CROSSBOW, Weapon.CROSSBOW_DOUBLE:
				if crossbow_loaded:
					crossbow_loaded = false
					if weapon == Weapon.CROSSBOW_DOUBLE:
						return {"action": Action.SHOOT, "strike_count": 2}
					return {"action": Action.SHOOT}
				crossbow_loaded = true
				return {"action": Action.LOAD}
			Weapon.BOW:
				charged = not charged
				return {"action": Action.BOW_DRAW if charged else Action.BOW_SHOOT}
			Weapon.STAFF:
				var spell := next_spell if mage_spells else Spell.BASIC
				if mage_spells:
					next_spell = (next_spell + 1) % Spell.size() as Spell
				return {"action": Action.STAFF_CAST, "spell": spell}
			Weapon.STAFF_POPUP:
				return {"action": Action.STAFF_CAST, "spell": Spell.POPUP}
			Weapon.SWAP_STAFF:
				return {"action": Action.SWAP_CAST}
			Weapon.STAFF_SWAP:
				return {"action": Action.SWAP_CAST, "projectile": true}
			Weapon.MEDKIT:
				return {"action": Action.HEAL}
			_:
				return {"action": Action.SWORD}

	func face_opponent(opponent_x: float) -> void:
		if health > 0:
			facing = 1 if x < opponent_x else -1

static func timeline_slot(now: float, round_start: float = 0.0, beat_seconds := BEAT_SECONDS) -> int:
	if now < round_start + beat_seconds or now >= round_start + (INPUT_BEATS + 1) * beat_seconds:
		return -1
	for beat in range(INPUT_BEATS, 0, -1):
		if now >= round_start + beat * beat_seconds:
			return beat - 1
	return -1

static func choice_for_slot(slot: int) -> Choice:
	match slot:
		1: return Choice.MOVE_LEFT
		3: return Choice.MOVE_RIGHT
		5: return Choice.SWITCH
		7: return Choice.USE
	return Choice.HOLD

static func input_choice(now: float, round_start: float = 0.0,
		window_seconds: float = INPUT_WINDOW_SECONDS, beat_seconds := BEAT_SECONDS) -> Choice:
	# Judge distance to downbeats, not which full visual cell contains the input.
	# Early inputs inside tolerance are valid even while the preceding cell shows.
	var tolerance := clampf(window_seconds, 0.0, INPUT_WINDOW_SECONDS)
	for slot in ACTION_SLOTS:
		var center: float = round_start + (slot + 1) * beat_seconds
		if now >= center - tolerance - 0.000000001 and now <= center + tolerance + 0.000000001:
			return choice_for_slot(slot)
	return Choice.HOLD

static func judge_input(now: float, round_start: float = 0.0,
		window_seconds: float = INPUT_WINDOW_SECONDS, beat_seconds := BEAT_SECONDS) -> Judgment:
	return Judgment.SUCCESS if input_choice(now, round_start, window_seconds, beat_seconds) != Choice.HOLD else Judgment.MISS

static func weapon_name(value: int) -> String:
	return WEAPON_NAMES[value] if value >= 0 and value < WEAPON_NAMES.size() else "Unknown"

static func choice_name(value: int) -> String:
	return CHOICE_NAMES[value] if value >= 0 and value < CHOICE_NAMES.size() else "Hold"

static func base_weapon(value: int) -> int:
	match value:
		Weapon.RAPIER_DOUBLE: return Weapon.RAPIER
		Weapon.CROSSBOW_DOUBLE: return Weapon.CROSSBOW
		Weapon.STUN_SHIELD_KNOCKBACK: return Weapon.STUN_SHIELD
		Weapon.STAFF_POPUP: return Weapon.STAFF
		Weapon.STAFF_SWAP: return Weapon.SWAP_STAFF
	return value

static func weapon_range(value: int, config: Dictionary = {}) -> float:
	var unit := maxf(EPSILON, float(config.get("unit_range", 1.0)))
	match base_weapon(value):
		Weapon.SWORD, Weapon.RAPIER:
			return unit
		Weapon.GREATSWORD:
			return 2.0 * unit
		Weapon.BOW, Weapon.STAFF, Weapon.SWAP_STAFF:
			return float(ARENA_CELLS)
		Weapon.CROSSBOW:
			return float(config.get("crossbow_range", 1000.0))
	return 0.0

static func can_hit(attacker: Fighter, defender: Fighter, attack_range: float) -> bool:
	var difference := defender.x - attacker.x
	# At exact overlap neither fighter is behind the other.
	return attack_range > 0.0 and absf(difference) <= attack_range + EPSILON and difference * attacker.facing >= -EPSILON

static func apply_choice(fighter: Fighter, choice: int, _config: Dictionary = {}) -> void:
	if fighter.stunned or fighter.health <= 0:
		return
	match choice:
		Choice.MOVE_LEFT, Choice.MOVE_RIGHT:
			fighter.facing = -1 if choice == Choice.MOVE_LEFT else 1
			fighter.cell += fighter.facing
			fighter.charged = false
		Choice.SWITCH:
			fighter.switch_weapon()

static func _resolve_occupancy(player: Fighter, boss: Fighter, player_was_left: bool) -> void:
	if player.cell == boss.cell:
		var shared := float(player.cell)
		player.x = shared + (0.25 if player_was_left else 0.75)
		boss.x = shared + (0.75 if player_was_left else 0.25)
	else:
		player.cell = player.cell
		boss.cell = boss.cell

static func preview_round(player: Fighter, boss: Fighter, player_choice: int = Choice.HOLD,
		boss_choice: int = Choice.HOLD, config: Dictionary = {}) -> Dictionary:
	return resolve_round(player.duplicate_state(), boss.duplicate_state(), player_choice, boss_choice, config)

static func _apply_knockback(attacker: Fighter, defender: Fighter, attack: Dictionary,
		defense: Dictionary, outcome: Dictionary) -> bool:
	if not defense.get("knockback", false) or not outcome.blocked:
		return false
	if attack.action not in [Action.SWORD, Action.HEAVY_ATTACK, Action.RAPIER]:
		return false
	defense["knockback_triggered"] = true
	var previous_cell := attacker.cell
	var direction := -1 if attacker.x < defender.x else 1
	var next_cell := clampi(previous_cell + direction, 0, ARENA_CELLS - 1)
	if next_cell == previous_cell:
		return false
	attacker.cell = next_cell
	return true

static func resolve_round(player: Fighter, boss: Fighter, player_choice: int = Choice.HOLD,
		boss_choice: int = Choice.HOLD, config: Dictionary = {}) -> Dictionary:
	# Both intentions are committed before either attack is inspected.
	var player_was_left := player.x < boss.x or (is_equal_approx(player.x, boss.x) and player.facing > boss.facing)
	if player.popup_blocked:
		player_choice = Choice.HOLD
	if boss.popup_blocked:
		# An NPC spends one turn dismissing its popup. Players close theirs in the HUD.
		boss_choice = Choice.HOLD
		boss.popup_blocked = false
	apply_choice(player, player_choice, config)
	apply_choice(boss, boss_choice, config)
	_resolve_occupancy(player, boss, player_was_left)
	var player_action := player.resolve_action(player_choice)
	var boss_action := boss.resolve_action(boss_choice)
	var outgoing_player := _attack(player, boss, player_action, boss_action, config)
	var outgoing_boss := _attack(boss, player, boss_action, player_action, config)
	var player_damage: int = outgoing_boss.damage + outgoing_player.recoil
	var boss_damage: int = outgoing_player.damage + outgoing_boss.recoil
	var healing := maxi(0, int(config.get("heal_amount", 1)))
	# Cap healing before simultaneous damage: it cannot erase damage to a full HP fighter.
	var player_heal := mini(healing, player.max_health - player.health) if player_action.action == Action.HEAL else 0
	var boss_heal := mini(healing, boss.max_health - boss.health) if boss_action.action == Action.HEAL else 0
	player.health = clampi(player.health + player_heal - player_damage, 0, player.max_health)
	boss.health = clampi(boss.health + boss_heal - boss_damage, 0, boss.max_health)
	player.stunned = outgoing_player.stun_attacker
	boss.stunned = outgoing_boss.stun_attacker
	var player_knocked_back := _apply_knockback(player, boss, player_action, boss_action, outgoing_player)
	var boss_knocked_back := _apply_knockback(boss, player, boss_action, player_action, outgoing_boss)
	var spell_effect := Spell.BASIC
	var positions_swapped := false
	if player_action.action == Action.STAFF_CAST and player_action.spell == Spell.POPUP and outgoing_player.hit and boss.health > 0:
		boss.popup_blocked = true
		spell_effect = Spell.POPUP
	if boss_action.action == Action.STAFF_CAST and boss_action.spell == Spell.POPUP and outgoing_boss.hit and player.health > 0:
		player.popup_blocked = true
		spell_effect = Spell.POPUP
	if player.health > 0 and boss.health > 0:
		if boss_action.action == Action.STAFF_CAST and boss_action.spell == Spell.SWAP and outgoing_boss.hit:
			spell_effect = Spell.SWAP
		# Both casts request the same position change for this round.
		positions_swapped = (
			spell_effect == Spell.SWAP
			or (player_action.action == Action.SWAP_CAST and outgoing_player.hit)
			or (boss_action.action == Action.SWAP_CAST and outgoing_boss.hit)
		)
		if positions_swapped:
			var previous_x := player.x
			player.x = boss.x
			boss.x = previous_x
			for fighter: Fighter in [player, boss]:
				fighter.charged = false
	# Finish the turn facing the opponent after damage and position effects.
	player.face_opponent(boss.x)
	boss.face_opponent(player.x)
	return {
		"spell_effect": spell_effect, "positions_swapped": positions_swapped,
		"player_knocked_back": player_knocked_back, "boss_knocked_back": boss_knocked_back,
		"player_action": player_action, "boss_action": boss_action,
		"player_damage": player_damage, "boss_damage": boss_damage,
		"player_heal": player_heal, "boss_heal": boss_heal,
		"player_hit": outgoing_player.hit, "boss_hit": outgoing_boss.hit,
		"player_stunned": player.stunned, "boss_stunned": boss.stunned,
		"player": player, "boss": boss, "player_after": player, "boss_after": boss,
		"player_attack": outgoing_player, "boss_attack": outgoing_boss,
	}

static func _attack(attacker: Fighter, defender: Fighter, attack: Dictionary,
		defense: Dictionary, config: Dictionary) -> Dictionary:
	var result := {"damage": 0, "recoil": 0, "hit": false, "blocked": false, "reflected": false, "stun_attacker": false}
	if attack.action not in [Action.SWORD, Action.HEAVY_ATTACK, Action.RAPIER, Action.SHOOT, Action.BOW_SHOOT, Action.STAFF_CAST, Action.SWAP_CAST]:
		return result
	if not can_hit(attacker, defender, weapon_range(attacker.weapon, config)):
		return result
	var faces_attacker := (attacker.x - defender.x) * defender.facing >= -EPSILON
	# A swing can intercept the spell even when the caster is beyond melee reach.
	if attack.action == Action.STAFF_CAST and defense.action in [Action.SWORD, Action.HEAVY_ATTACK] and faces_attacker:
		result.blocked = true
		result.reflected = true
		result.recoil = 1
		return result
	result.hit = true
	var guarded: bool = defense.action in [Action.GUARD, Action.STUN_GUARD] and faces_attacker
	result.blocked = guarded
	match attack.action:
		Action.SWORD:
			if guarded:
				result.recoil = 1
			else:
				result.damage = 2
		Action.HEAVY_ATTACK:
			result.damage = 1 if guarded and defense.action == Action.STUN_GUARD else (3 if guarded else 4)
			result.stun_attacker = guarded and defense.action == Action.STUN_GUARD
		Action.RAPIER:
			result.blocked = guarded and defense.action == Action.STUN_GUARD
			result.damage = 0 if result.blocked else int(attack.get("strike_count", 1))
		Action.STAFF_CAST:
			result.damage = 1
			result.blocked = false
		Action.SWAP_CAST:
			result.blocked = false
		Action.BOW_SHOOT:
			result.damage = 3
			if guarded:
				result.damage = 1 if defense.action == Action.GUARD else 0
		Action.SHOOT:
			result.damage = 0 if guarded else maxi(0, int(config.get("crossbow_damage", 2))) * int(attack.get("strike_count", 1))
	return result
