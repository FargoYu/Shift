extends RefCounted
## Simultaneous tactics from public equipment, position, and resolved turns.

const Rules = preload("res://scripts/battle_rules.gd")
const Config = preload("res://scripts/battle_config.gd")
const EnemyLoadouts = preload("res://scripts/enemy_loadouts.gd")
const CHOICES := [Rules.Choice.HOLD, Rules.Choice.USE, Rules.Choice.MOVE_LEFT, Rules.Choice.SWITCH, Rules.Choice.MOVE_RIGHT]
const HISTORY_LIMIT := 6
const STATE_HISTORY_LIMIT := 10
const NEXT_ROUND_WEIGHT := 0.75
const NEXT_ROUND_DOWNSIDE := 0.60
const ALL_WEAPONS := [Rules.Weapon.SWORD, Rules.Weapon.SHIELD, Rules.Weapon.GREATSWORD,
	Rules.Weapon.RAPIER, Rules.Weapon.STUN_SHIELD, Rules.Weapon.CROSSBOW, Rules.Weapon.MEDKIT,
	Rules.Weapon.BOW, Rules.Weapon.STAFF, Rules.Weapon.SWAP_STAFF]


static func generate_sequence(config: Dictionary, rng: RandomNumberGenerator) -> Array:
	var supplied: Array = config.get("boss_weapon_pool", ALL_WEAPONS)
	var pool: Array = []
	for weapon in supplied:
		var id := Rules.base_weapon(int(weapon))
		if id in ALL_WEAPONS and id not in pool:
			pool.append(id)
	if pool.is_empty():
		pool.append(Rules.Weapon.SWORD)
	var weights: Dictionary = config.get("boss_weapon_weights", {})
	if pool.size() == ALL_WEAPONS.size() and weights.is_empty():
		return EnemyLoadouts.pick(EnemyLoadouts.MIRROR_STAGE, rng)
	# Custom weapon restrictions and weights retain the legacy generator.
	var weighted_pool: Array = []
	for weapon in pool:
		if _weight(weights, weapon) > 0.0:
			weighted_pool.append(weapon)
	# A zero-only pool is interpreted as uniform rather than an infinite retry.
	var uniform := weighted_pool.is_empty()
	if not uniform:
		pool = weighted_pool
	var attacks: Array = pool.filter(func(weapon): return _is_attack(weapon))
	var no_duplicates := bool(config.get("boss_no_adjacent_duplicates", config.get("boss_no_consecutive_duplicates", true)))
	var require_attack := bool(config.get("boss_require_attack", true)) and not attacks.is_empty()
	var sequence: Array = []
	var has_attack := false
	var remaining := pool.duplicate()
	for slot in range(Rules.SLOT_COUNT):
		if remaining.is_empty():
			remaining = pool.duplicate()
		var candidates := remaining.duplicate()
		if require_attack and not has_attack and slot == Rules.SLOT_COUNT - 1:
			candidates = attacks.duplicate()
		if no_duplicates and sequence.size() > 0 and candidates.size() > 1:
			candidates.erase(Rules.base_weapon(sequence.back()))
		var chosen := _weighted_pick(candidates, weights, rng, uniform)
		sequence.append(EnemyLoadouts.enemy_weapon(chosen))
		remaining.erase(chosen)
		has_attack = has_attack or _is_attack(chosen)
	return sequence


static func choose_action(boss: Rules.Fighter, player: Rules.Fighter, config: Dictionary = {},
		player_history: Array[int] = [], recent_states: Array[Array] = []) -> Dictionary:
	var aggression := clampf(float(config.get("aggressiveness", 0.55)), 0.0, 1.0)
	var outcomes := _round_outcomes(boss, player, config)
	var probabilities := _predict_player(player, boss, outcomes, config, player_history)
	var future_scores := {}
	var candidates: Array = []
	var best: Dictionary = {}
	for index in range(CHOICES.size()):
		var next_round := 0.0
		var live_chance := 0.0
		var worst_next_round := INF
		for reply in range(CHOICES.size()):
			var chance: float = probabilities[reply]
			var result: Dictionary = outcomes[index][reply]
			if chance <= 0.0 or result.boss_after.health <= 0 or result.player_after.health <= 0:
				continue
			var key := state_key(result.player_after, result.boss_after)
			if not future_scores.has(key):
				future_scores[key] = _next_round_score(result.boss_after, result.player_after, aggression, config)
			var followup: float = future_scores[key]
			next_round += chance * followup
			live_chance += chance
			worst_next_round = minf(worst_next_round, followup)
		# Do not count on the player's choosing a harmless setup when another
		# input would leave the boss with a losing exchange on the next round.
		if worst_next_round < 0.0:
			next_round = lerpf(next_round, worst_next_round * live_chance, NEXT_ROUND_DOWNSIDE)
		var candidate := _evaluate(CHOICES[index], outcomes[index], probabilities,
			aggression, config, recent_states, next_round * NEXT_ROUND_WEIGHT)
		candidates.append(candidate)
		# Fixed ordering makes exact ties reproducible and prefers holding.
		if best.is_empty() or float(candidate.score) > float(best.score) + 0.00001:
			best = candidate
	return {
		"choice": best.choice,
		"score": best.score,
		"candidates": candidates,
		"player_predictions": probabilities,
		"aggressiveness": aggression,
		"reason": _reason(boss, player, best, candidates[0], outcomes[CHOICES.find(best.choice)][0]),
	}


static func commit_action(decision: Dictionary, rng: RandomNumberGenerator, config: Dictionary = {}) -> Dictionary:
	# Accuracy affects execution, not tactical reasoning. Sample exactly once at
	# round start; a failed input becomes the same inert HOLD as a player Miss.
	var committed := decision.duplicate(true)
	var intended := int(decision.get("choice", Rules.Choice.HOLD))
	var accuracy := clampf(float(config.get("boss_accuracy", Config.DEFAULT_BOSS_ACCURACY)), 0.0, 1.0)
	var missed := intended != Rules.Choice.HOLD and accuracy < 1.0 and rng.randf() >= accuracy
	committed.intended_choice = intended
	committed.accuracy = accuracy
	committed.missed = missed
	committed.choice = Rules.Choice.HOLD if missed else intended
	return committed


static func choice_name(choice: int) -> String:
	match choice:
		Rules.Choice.USE: return "USE"
		Rules.Choice.MOVE_LEFT: return "LEFT"
		Rules.Choice.SWITCH: return "SWITCH"
		Rules.Choice.MOVE_RIGHT: return "RIGHT"
		_: return "WAIT"


static func relative_player_choice(choice: int, player: Rules.Fighter, boss: Rules.Fighter) -> int:
	# Store movement as approach/retreat so habits survive a change of sides.
	if choice in [Rules.Choice.MOVE_LEFT, Rules.Choice.MOVE_RIGHT]:
		var toward := Rules.Choice.MOVE_LEFT if boss.x < player.x else Rules.Choice.MOVE_RIGHT
		return Rules.Choice.MOVE_LEFT if choice == toward else Rules.Choice.MOVE_RIGHT
	return choice



static func state_key(player: Rules.Fighter, boss: Rules.Fighter) -> Array:
	return [player.health, player.x, player.facing, player.weapon, player.sequence_index, player.charged,
		player.crossbow_loaded, player.stunned, player.popup_blocked,
		boss.health, boss.x, boss.facing, boss.weapon, boss.sequence_index, boss.charged,
		boss.crossbow_loaded, boss.stunned, boss.popup_blocked, boss.next_spell]


static func _round_outcomes(boss: Rules.Fighter, player: Rules.Fighter, config: Dictionary) -> Array[Array]:
	var outcomes: Array[Array] = []
	var boss_rows := {}
	var boss_same_gear := boss.sequence.count(boss.weapon) == boss.sequence.size()
	var player_same_gear := player.sequence.count(player.weapon) == player.sequence.size()
	for choice in CHOICES:
		var boss_choice := _preview_choice(boss, choice, boss_same_gear)
		if not boss_rows.has(boss_choice):
			var replies: Array = []
			var previews := {}
			for reply in CHOICES:
				var player_choice := _preview_choice(player, reply, player_same_gear)
				if not previews.has(player_choice):
					previews[player_choice] = Rules.preview_round(player, boss, player_choice, boss_choice, config)
				replies.append(previews[player_choice])
			boss_rows[boss_choice] = replies
		outcomes.append(boss_rows[boss_choice])
	return outcomes


static func _preview_choice(fighter: Rules.Fighter, choice: int, same_gear: bool) -> int:
	# Disabled inputs and cycling a sequence of identical gear are equivalent to waiting.
	if fighter.stunned or fighter.popup_blocked or (choice == Rules.Choice.SWITCH and same_gear):
		return Rules.Choice.HOLD
	return choice


static func _next_round_score(boss: Rules.Fighter, player: Rules.Fighter, aggression: float, config: Dictionary) -> float:
	# The next round's state is public, but this round's unknown input stays
	# outside the policy. Every available next action faces the same forecast.
	var outcomes := _round_outcomes(boss, player, config)
	var probabilities := _predict_player(player, boss, outcomes, config, [])
	var best := -INF
	for index in range(CHOICES.size()):
		var choice: int = CHOICES[index]
		if (boss.stunned or boss.popup_blocked) and choice != Rules.Choice.HOLD:
			continue
		var candidate := _evaluate(choice, outcomes[index], probabilities, aggression, config, [])
		best = maxf(best, float(candidate.score))
	return best


static func _evaluate(choice: int, outcomes: Array, probabilities: Array, aggression: float,
		config: Dictionary, recent_states: Array[Array], next_round: float = 0.0) -> Dictionary:
	var damage := 0.0
	var risk := 0.0
	var worst_risk := 0.0
	var death_chance := 0.0
	var win_chance := 0.0
	var draw_chance := 0.0
	var healing := 0.0
	var enemy_healing := 0.0
	var position := 0.0
	var preparation := 0.0
	var sequence := 0.0
	var control := 0.0
	var repetition := 0.0
	for index in range(CHOICES.size()):
		var chance: float = probabilities[index]
		if chance <= 0.0:
			continue
		var result: Dictionary = outcomes[index]
		var after: Rules.Fighter = result.boss_after
		var opponent: Rules.Fighter = result.player_after
		damage += chance * float(result.player_damage)
		risk += chance * float(result.boss_damage)
		worst_risk = maxf(worst_risk, float(result.boss_damage))
		healing += chance * float(result.boss_heal)
		enemy_healing += chance * float(result.player_heal)
		if after.health <= 0 or opponent.health <= 0:
			draw_chance += chance if after.health == opponent.health else 0.0
			death_chance += chance if opponent.health > 0 else 0.0
			win_chance += chance if after.health > 0 else 0.0
			continue
		position += chance * _position_value(after, opponent, config)
		preparation += chance * _preparation_value(after, opponent, config)
		sequence += chance * _sequence_value(after, opponent, config)
		control += chance * (-2.0 * float(after.stunned) + 2.5 * float(opponent.stunned) + 0.3 * float(opponent.popup_blocked))
		if not recent_states.is_empty():
			# A repeat has made no lasting progress in health, position or setup.
			var visits := recent_states.count(state_key(opponent, after))
			repetition += chance * minf(visits * 3.8, 18.0)
	# Risk aversion changes continuously, not by adding random mistakes.
	var attack_weight := lerpf(1.0, 3.1, aggression)
	var risk_weight := lerpf(3.2, 0.85, aggression)
	var components := {
		"attack": damage * attack_weight,
		"defense": -risk * risk_weight,
		"worst_case": -maxf(0.0, worst_risk - risk) * lerpf(1.75, 0.75, aggression),
		"survival": -death_chance * lerpf(16.0, 10.0, aggression),
		"finish": win_chance * lerpf(10.0, 16.0, aggression),
		"draw": -draw_chance,
		"healing": healing * lerpf(2.3, 1.1, aggression),
		"enemy_healing": -enemy_healing * attack_weight,
		"position": position * lerpf(0.60, 0.95, aggression),
		"preparation": preparation * 0.75,
		"sequence": sequence * 0.75,
		"next_round": next_round,
		"control": control,
		"repetition": -repetition,
		"commitment": -0.04 if choice != Rules.Choice.HOLD else 0.0,
	}
	var score := 0.0
	for component in components.values():
		score += float(component)
	return {"choice": choice, "name": choice_name(choice), "score": score,
		"components": components, "expected_damage": damage, "expected_risk": risk,
		"worst_risk": worst_risk, "death_chance": death_chance, "win_chance": win_chance}


static func _predict_player(player: Rules.Fighter, boss: Rules.Fighter, outcomes: Array[Array],
		config: Dictionary, history: Array[int]) -> Array:
	# Estimate what the player might expect the foe to do from visible gear.
	# All actual candidates use the same forecast of simultaneous player actions.
	var foe_values: Array = []
	for replies in outcomes:
		foe_values.append(_forecast_value(replies[0], false, config))
	var foe_weights := _action_weights(boss, foe_values)
	var values: Array = []
	for index in range(CHOICES.size()):
		var value := 0.0
		for reply in range(CHOICES.size()):
			value += float(foe_weights[reply]) * _forecast_value(outcomes[reply][index], true, config)
		values.append(value)
	var weights := _action_weights(player, values)
	var out_of_melee_reach := Rules.base_weapon(player.weapon) in [Rules.Weapon.SWORD, Rules.Weapon.RAPIER, Rules.Weapon.GREATSWORD] \
		and absf(player.x - boss.x) > Rules.weapon_range(player.weapon, config) + Rules.EPSILON
	for index in range(CHOICES.size()):
		if weights[index] == 0.0:
			continue
		var observed := relative_player_choice(CHOICES[index], player, boss)
		var observed_count := float(history.count(observed))
		if out_of_melee_reach:
			# Close-range attack habits are weaker evidence after the fighters separate.
			if observed == Rules.Choice.USE:
				observed_count *= 0.25
			elif observed == Rules.Choice.MOVE_LEFT:
				observed_count += 0.75
		weights[index] = 4.0 * float(weights[index]) + observed_count
	return _normalize(weights)


static func _forecast_value(result: Dictionary, player_side: bool, config: Dictionary) -> float:
	var fighter: Rules.Fighter = result.player_after if player_side else result.boss_after
	var opponent: Rules.Fighter = result.boss_after if player_side else result.player_after
	if fighter.health <= 0 or opponent.health <= 0:
		return 0.0 if fighter.health == opponent.health else (12.0 if fighter.health > 0 else -12.0)
	var dealt: int = result.boss_damage if player_side else result.player_damage
	var taken: int = result.player_damage if player_side else result.boss_damage
	var heal: int = result.player_heal if player_side else result.boss_heal
	return dealt * 1.7 - taken * 1.8 + heal * 1.7 + _position_value(fighter, opponent, config) * 0.9 \
		+ _preparation_value(fighter, opponent, config) + _sequence_value(fighter, opponent, config) \
		+ float(opponent.stunned) * 1.8 - float(fighter.stunned) * 1.8


static func _action_weights(fighter: Rules.Fighter, values: Array) -> Array:
	if fighter.stunned or fighter.popup_blocked or fighter.health <= 0:
		return [1.0, 0.0, 0.0, 0.0, 0.0]
	var highest: float = values.max()
	for index in range(values.size()):
		# Keep legal surprises possible, including a missed input (HOLD).
		values[index] = exp((float(values[index]) - highest) / 2.0) + 0.12
	return _normalize(values)


static func _normalize(values: Array) -> Array:
	var total := 0.0
	for value in values:
		total += float(value)
	for index in range(values.size()):
		values[index] = float(values[index]) / total
	return values


static func _position_value(fighter: Rules.Fighter, other: Rules.Fighter, config: Dictionary) -> float:
	var distance := absf(fighter.x - other.x)
	var span := maxf(1.0, float(config.get("arena_max", 6.0)) - float(config.get("arena_min", 0.0)))
	var unit := maxf(0.01, float(config.get("unit_range", 1.0)))
	var facing := (other.x - fighter.x) * fighter.facing >= -Rules.EPSILON
	var facing_value := 0.7 if facing else -0.8
	var reach := Rules.weapon_range(fighter.weapon, config)
	var weapon := Rules.base_weapon(fighter.weapon)
	var other_weapon := Rules.base_weapon(other.weapon)
	if weapon == Rules.Weapon.SWAP_STAFF:
		# Relocating can open room to retreat, but its cast range offers no attack.
		var retreat_edge := float(config.get("arena_min", 0.0)) if fighter.x < other.x else float(config.get("arena_max", 6.0))
		facing_value += 2.0 * clampf((absf(fighter.x - retreat_edge) - 0.5) / span, 0.0, 1.0)
		reach = 0.0
	if weapon in [Rules.Weapon.CROSSBOW, Rules.Weapon.BOW, Rules.Weapon.STAFF, Rules.Weapon.MEDKIT]:
		var enemy_reach := Rules.weapon_range(other_weapon, config) if other_weapon in [Rules.Weapon.SWORD, Rules.Weapon.RAPIER, Rules.Weapon.GREATSWORD] else 0.0
		var space := clampf((distance - enemy_reach) / unit, 0.0, 1.0) * 0.45 if enemy_reach > 0.0 else 0.0
		if weapon != Rules.Weapon.MEDKIT:
			return space + facing_value - maxf(0.0, distance - reach) / unit
		if fighter.health < fighter.max_health:
			return space
	if reach <= 0.0:
		# Defensive equipment still needs a route back into combat.
		for sequence_weapon: int in fighter.sequence:
			if _is_attack(sequence_weapon):
				reach = maxf(reach, Rules.weapon_range(sequence_weapon, config))
		if reach <= 0.0:
			return facing_value * 0.25
	var gap := maxf(0.0, distance - reach)
	var value := 1.0 - gap / maxf(unit, span * 0.2) + facing_value
	if not _is_attack(fighter.weapon):
		value *= 0.65
	if _is_attack(fighter.weapon) and (fighter.x - other.x) * other.facing < -0.0001:
		value += 0.35
	return value


static func _preparation_value(fighter: Rules.Fighter, other: Rules.Fighter, config: Dictionary) -> float:
	var value := 0.0
	if fighter.charged:
		var reach := Rules.weapon_range(fighter.weapon, config)
		if Rules.can_hit(fighter, other, reach):
			value += 0.45
	if fighter.crossbow_loaded:
		value += 0.35
	return value


static func _sequence_value(fighter: Rules.Fighter, other: Rules.Fighter, config: Dictionary) -> float:
	# Small lookahead through the fixed sequence prevents sitting on a safe
	# shield forever when an attack is several switches away.
	if fighter.sequence.is_empty():
		return 0.0
	var distance := absf(fighter.x - other.x)
	var other_weapon := Rules.base_weapon(other.weapon)
	var covered := other_weapon in [Rules.Weapon.SHIELD, Rules.Weapon.STUN_SHIELD] \
		and (fighter.x - other.x) * other.facing >= -Rules.EPSILON
	var best := -INF
	for offset in range(fighter.sequence.size()):
		var index := (fighter.sequence_index + offset) % fighter.sequence.size()
		var weapon := Rules.base_weapon(fighter.sequence[index])
		if not _is_attack(weapon):
			continue
		var gap := maxf(0.0, distance - Rules.weapon_range(weapon, config))
		var can_damage_guard := weapon in [Rules.Weapon.STAFF, Rules.Weapon.GREATSWORD] \
			or (weapon in [Rules.Weapon.BOW, Rules.Weapon.RAPIER] and other_weapon == Rules.Weapon.SHIELD)
		var matchup_cost := 0.65 if covered and not can_damage_guard else 0.0
		var value := 0.9 - gap * 0.3 - float(offset) * 0.24 - matchup_cost
		best = maxf(best, value)
	return best if is_finite(best) else 0.0


static func _reason(boss: Rules.Fighter, player: Rules.Fighter, best: Dictionary,
		waiting: Dictionary, outcome: Dictionary) -> String:
	var action: Dictionary = outcome.boss_action
	var weapon := Rules.weapon_name(boss.weapon).to_lower()
	var threat := Rules.weapon_name(player.weapon).to_lower()
	match int(action.action):
		Rules.Action.STUNNED: return "Recover from stun"
		Rules.Action.MOVE:
			if float(waiting.expected_risk) - float(best.expected_risk) >= 0.25:
				return "Evade the player's %s" % threat
			var toward := Rules.Choice.MOVE_LEFT if player.x < boss.x else Rules.Choice.MOVE_RIGHT
			if best.choice != toward:
				return "Make room to use the %s" % weapon
			if (player.x - boss.x) * boss.facing < 0.0:
				return "Turn to face the player"
			return "Close the gap for the next attack"
		Rules.Action.SWITCH:
			var after: Rules.Fighter = outcome.boss_after
			if after.weapon == boss.weapon:
				return "Advance through the equipment sequence"
			return "Switch from %s to %s" % [weapon, Rules.weapon_name(after.weapon).to_lower()]
		Rules.Action.GUARD, Rules.Action.STUN_GUARD: return "Guard against the player's %s" % threat
		Rules.Action.WINDUP: return "Wind up the greatsword for a heavy strike"
		Rules.Action.LOAD: return "Load a bolt for a ranged shot"
		Rules.Action.BOW_DRAW: return "Draw the bow for a ranged shot"
		Rules.Action.HEAL: return "Recover health while there is an opening"
		Rules.Action.SHOOT:
			return "Fire both crossbow bolts" if boss.weapon == Rules.Weapon.CROSSBOW_DOUBLE else "Fire the loaded crossbow"
		Rules.Action.BOW_SHOOT: return "Release the charged bow"
		Rules.Action.SWAP_CAST: return "Cast a spell to swap positions"
		Rules.Action.STAFF_CAST:
			match int(action.spell):
				Rules.Spell.POPUP: return "Block the player's Shift input with a popup"
				Rules.Spell.SWAP: return "Cast a spell to swap positions"
				_: return "Cast through the player's guard" if player.weapon in [Rules.Weapon.SHIELD, Rules.Weapon.STUN_SHIELD] else "Pressure the player from range"
		Rules.Action.HEAVY_ATTACK: return "Release the heavy strike in reach"
		Rules.Action.RAPIER:
			if boss.weapon == Rules.Weapon.RAPIER_DOUBLE:
				return "Thrust twice with the rapier"
			return "Thrust through the player's buckler" if player.weapon == Rules.Weapon.SHIELD else "Thrust at close range"
		Rules.Action.SWORD: return "Strike the player in reach"
	if boss.charged or boss.crossbow_loaded:
		return "Hold the prepared attack for an opening"
	return "Wait for an opening"


static func _is_attack(weapon: int) -> bool:
	return Rules.base_weapon(weapon) in [Rules.Weapon.SWORD, Rules.Weapon.GREATSWORD, Rules.Weapon.RAPIER, Rules.Weapon.CROSSBOW, Rules.Weapon.BOW, Rules.Weapon.STAFF]


static func _weight(weights: Dictionary, weapon: int) -> float:
	var enemy_weapon := EnemyLoadouts.enemy_weapon(weapon)
	var base_weight: Variant = weights.get(weapon, weights.get(str(weapon), 1.0))
	return maxf(0.0, float(weights.get(enemy_weapon, weights.get(str(enemy_weapon), base_weight))))


static func _weighted_pick(candidates: Array, weights: Dictionary, rng: RandomNumberGenerator, uniform: bool) -> int:
	if uniform:
		return int(candidates[rng.randi_range(0, candidates.size() - 1)])
	var total := 0.0
	for weapon in candidates:
		total += _weight(weights, weapon)
	var draw := rng.randf() * total
	for weapon in candidates:
		draw -= _weight(weights, weapon)
		if draw < 0.0:
			return int(weapon)
	return int(candidates.back())
