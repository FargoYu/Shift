extends RefCounted
## The first slot is the opener, and switching wraps from slot five to slot one.

const W = preload("res://scripts/battle_rules.gd").Weapon
const STAGE_POOLS := [
	# Archer: pair bow pressure against bucklers with double bolts that stay loaded through a switch.
	[
		[W.CROSSBOW_DOUBLE, W.BOW, W.SHIELD, W.CROSSBOW_DOUBLE, W.BOW],
		[W.CROSSBOW_DOUBLE, W.SHIELD, W.BOW, W.CROSSBOW_DOUBLE, W.BOW],
		[W.SHIELD, W.BOW, W.CROSSBOW_DOUBLE, W.SHIELD, W.BOW],
		[W.CROSSBOW_DOUBLE, W.BOW, W.CROSSBOW_DOUBLE, W.SHIELD, W.BOW],
	],
	# Knight: buckler for single strikes, greatsword for reach, double thrusts through bucklers.
	[
		[W.SHIELD, W.RAPIER_DOUBLE, W.GREATSWORD, W.SHIELD, W.RAPIER_DOUBLE],
		[W.GREATSWORD, W.SHIELD, W.RAPIER_DOUBLE, W.GREATSWORD, W.RAPIER_DOUBLE],
		[W.SHIELD, W.GREATSWORD, W.RAPIER_DOUBLE, W.SHIELD, W.RAPIER_DOUBLE],
		[W.GREATSWORD, W.RAPIER_DOUBLE, W.SHIELD, W.GREATSWORD, W.RAPIER_DOUBLE],
	],
	# Warlord: the heavy guard pushes back melee attacks and can stun a heavy swing.
	[
		[W.STUN_SHIELD_KNOCKBACK, W.SWORD, W.GREATSWORD, W.STUN_SHIELD_KNOCKBACK, W.GREATSWORD],
		[W.SWORD, W.STUN_SHIELD_KNOCKBACK, W.GREATSWORD, W.SWORD, W.STUN_SHIELD_KNOCKBACK],
		[W.GREATSWORD, W.SWORD, W.STUN_SHIELD_KNOCKBACK, W.GREATSWORD, W.SWORD],
		[W.STUN_SHIELD_KNOCKBACK, W.GREATSWORD, W.SWORD, W.STUN_SHIELD_KNOCKBACK, W.SWORD],
	],
	# Mage: open with the popup staff and switch to heal or exchange positions.
	[
		[W.STAFF_POPUP, W.MEDKIT, W.STAFF_POPUP, W.STAFF_SWAP, W.STAFF_POPUP],
		[W.STAFF_POPUP, W.STAFF_SWAP, W.STAFF_POPUP, W.MEDKIT, W.STAFF_POPUP],
		[W.STAFF_POPUP, W.STAFF_POPUP, W.MEDKIT, W.STAFF_POPUP, W.STAFF_SWAP],
		[W.STAFF_POPUP, W.MEDKIT, W.STAFF_POPUP, W.STAFF_POPUP, W.STAFF_SWAP],
	],
	# Mirror: give each opener an answer to its common counter within the next
	# two slots, with an attack immediately after each support item.
	[
		[W.BOW, W.STAFF_POPUP, W.GREATSWORD, W.STUN_SHIELD_KNOCKBACK, W.SWORD],
		[W.CROSSBOW_DOUBLE, W.GREATSWORD, W.STUN_SHIELD_KNOCKBACK, W.SWORD, W.STAFF_POPUP],
		[W.GREATSWORD, W.SWORD, W.STUN_SHIELD_KNOCKBACK, W.BOW, W.STAFF_POPUP],
		[W.SWORD, W.STUN_SHIELD_KNOCKBACK, W.GREATSWORD, W.BOW, W.STAFF_POPUP],
		[W.BOW, W.STUN_SHIELD_KNOCKBACK, W.GREATSWORD, W.STAFF_SWAP, W.SWORD],
		[W.BOW, W.STUN_SHIELD_KNOCKBACK, W.SWORD, W.STAFF_POPUP, W.MEDKIT],
		[W.STAFF_POPUP, W.GREATSWORD, W.STUN_SHIELD_KNOCKBACK, W.RAPIER_DOUBLE, W.SHIELD],
		[W.GREATSWORD, W.STUN_SHIELD_KNOCKBACK, W.SWORD, W.BOW, W.STAFF_POPUP],
	],
]
const MIRROR_STAGE := 4


static func pick(stage: int, rng: RandomNumberGenerator) -> Array:
	var pool: Array = STAGE_POOLS[stage]
	var sequence: Array = pool[rng.randi_range(0, pool.size() - 1)]
	return sequence.duplicate()


static func enemy_weapon(weapon: int) -> int:
	match weapon:
		W.RAPIER: return W.RAPIER_DOUBLE
		W.CROSSBOW: return W.CROSSBOW_DOUBLE
		W.STUN_SHIELD: return W.STUN_SHIELD_KNOCKBACK
		W.STAFF: return W.STAFF_POPUP
		W.SWAP_STAFF: return W.STAFF_SWAP
		_: return weapon
