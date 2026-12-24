# Turn order, statuses and enemy plans (src/engine/state.ts).
extends RefCounted

const Data := preload("res://rules/data.gd")
const Rng := preload("res://rules/rng.gd")


static func units(run: Dictionary) -> Array:
	return run.party + run.enemies


static func find(group: Array, id: String) -> Dictionary:
	for u in group:
		if u.id == id:
			return u
	return {}


static func living(group: Array) -> Array:
	return group.filter(func(u): return u.hp > 0)


static func current_unit(run: Dictionary) -> Dictionary:
	if run.turn >= run.order.size():
		return {}
	return find(units(run), run.order[run.turn])


static func is_cat(run: Dictionary, unit: Dictionary) -> bool:
	return not find(run.party, unit.id).is_empty()


static func roll_crit(run: Dictionary, actor: Dictionary) -> bool:
	var chance: int = run.crit_chance
	return chance > 0 and Rng.next(run, "crit_rng") * 100 < chance


# "miss", "evade" or "" when the hit lands.
static func roll_avoid(run: Dictionary, target: Dictionary) -> String:
	if not run.luck:
		return ""
	if Rng.next(run, "crit_rng") * 100 < Data.MISS_CHANCE:
		return "miss"
	if Rng.next(run, "crit_rng") * 100 < clampi(target.initiative - 12, 0, 12):
		return "evade"
	return ""


# Id of a random living unit, or "".
static func pick_living(run: Dictionary, group: Array) -> String:
	var alive := living(group)
	var roll := Rng.next(run, "rng")
	return "" if alive.is_empty() else alive[int(roll * alive.size())].id


# The first unit with the highest score. sort_custom is not stable, the original sort is.
static func _first_max(group: Array, score: Callable) -> Dictionary:
	var best := {}
	for u in group:
		if best.is_empty() or score.call(u) > score.call(best):
			best = u
	return best


static func most_wounded(group: Array) -> Dictionary:
	return _first_max(
		group.filter(func(u): return u.hp > 0 and u.hp < u.max_hp),
		func(u): return u.max_hp - u.hp)


# Single source of truth for what an enemy will do this round.
static func plan_enemy_action(run: Dictionary, actor: Dictionary) -> Dictionary:
	var allies := living(run.enemies)
	var ally := _first_max(
		allies.filter(func(u): return u.id != actor.id), func(u): return u.max_hp)
	var wounded := most_wounded(allies)
	# A warned blow always lands next round, before anything else.
	if actor.get("phase2", false) and actor.get("blow_due", false):
		return {"kind": "blow", "wide": true}
	if actor.get("phase2", false):
		return {"kind": "curse", "warns": true, "target_id": pick_living(run, run.party)}
	var kind: String = Data.ENEMY_TRAITS.get(actor.name, {}).get("cycle", {}).get(run.round % 3, "")
	if kind == "heal" and not wounded.is_empty() and run.room_uses.get(actor.id + ":heal", 0) < 2:
		return {"kind": kind, "ally_id": wounded.id}
	if (kind == "inspire" or kind == "ward") and not ally.is_empty():
		return {"kind": kind, "ally_id": ally.id}
	if kind == "raise" and run.room_uses.get(actor.id + ":raise", 0) < Data.RAISE_LIMIT:
		# A boss never rises again.
		for u in run.enemies:
			if u.hp <= 0 and u.id != actor.id and not Data.ENEMY_TRAITS.get(u.name, {}).get("boss", false):
				return {"kind": kind, "ally_id": u.id}
	if kind == "mirror":
		return {"kind": kind}
	# Taunt draws attacks, never curses or a wound-up blow.
	if kind == "curse" or kind == "charge":
		return {"kind": kind, "target_id": pick_living(run, run.party)}
	if kind == "slam" and actor.has("mark"):
		var marked := find(living(run.party), actor.mark)
		return {"kind": kind, "target_id": pick_living(run, run.party) if marked.is_empty() else marked.id}
	var taunter := find(living(run.party), run.get("taunt_id", ""))
	if not taunter.is_empty():
		return {"kind": "attack", "target_id": taunter.id, "redirected": true}
	return {"kind": "attack", "target_id": pick_living(run, run.party)}


# As a round starts, every enemy declares what it will do and to whom.
static func plan_round(run: Dictionary) -> void:
	for e in living(run.enemies):
		var phase_at: float = Data.ENEMY_TRAITS.get(e.name, {}).get("phase_at", 0.0)
		if phase_at > 0 and not e.get("phase2", false) and e.hp <= e.max_hp * phase_at:
			e.phase2 = true
			run.log.append("%s begins its second phase!" % e.name)
		e.plan = plan_enemy_action(run, e)


static func set_order(run: Dictionary) -> void:
	var alive := living(units(run))
	alive.sort_custom(func(a, b):
		return a.id < b.id if a.initiative == b.initiative else a.initiative > b.initiative)
	run.order = alive.map(func(u): return u.id)
	run.turn = 0


# Fallen enemies leave the initiative queue at once; cats stay so they can be revived.
static func drop_fallen_enemies(run: Dictionary) -> void:
	var fallen: Array = run.enemies.filter(func(u): return u.hp <= 0).map(func(u): return u.id)
	var before: int = run.turn
	for i in mini(before, run.order.size()):
		if run.order[i] in fallen:
			run.turn -= 1
	run.order = run.order.filter(func(id): return id not in fallen)


static func clear_effects(unit: Dictionary) -> void:
	for key in ["guard", "guard_turns", "fury", "fury_turns", "curse", "curse_turns",
			"reflect", "reflect_turns", "ward_turns", "burn", "burn_turns"]:
		unit[key] = 0
	for key in ["smoke", "marked", "mark"]:
		unit.erase(key)


static func begin_turn(run: Dictionary) -> void:
	var actor := current_unit(run)
	if actor.is_empty() or actor.hp <= 0:
		return
	if is_cat(run, actor):
		actor.energy = Data.ENERGY_PER_TURN + actor.bonus_energy
		actor.bonus_energy = 0
	for key in actor.cooldowns.keys():
		actor.cooldowns[key] = maxi(0, actor.cooldowns[key] - 1)
		if actor.cooldowns[key] == 0:
			actor.cooldowns.erase(key)
			for a in actor.abilities:
				if a.id == key:
					run.events.append({"type": "ready", "target_id": actor.id, "name": a.name})
					break
	# Protection matters between turns, so it advances as its unit begins one.
	if actor.guard_turns > 0:
		actor.guard_turns -= 1
		if actor.guard_turns == 0:
			actor.guard = 0
			run.log.append("%s's Guard fades." % actor.name)
	if actor.reflect_turns > 0:
		actor.reflect_turns -= 1
		if actor.reflect_turns == 0:
			actor.reflect = 0
	if actor.ward_turns > 0:
		_ward_recovery(run, actor)
	if run.get("taunt_id", "") == actor.id:
		run.erase("taunt_id")
		run.log.append("%s's taunt ends at the start of their turn." % actor.name)


# Bramble ward: its recovery, lowered by a curse; healing lifts the curse.
static func _ward_recovery(run: Dictionary, actor: Dictionary) -> void:
	actor.ward_turns -= 1
	var healed := mini(actor.max_hp - actor.hp, maxi(0, Data.WARD_HEAL - actor.curse))
	actor.hp += healed
	run.events.append({"type": "heal", "target_id": actor.id, "amount": healed})
	run.log.append("%s recovers %d HP from the Bramble ward (%d/%d HP)." % [actor.name, healed, actor.hp, actor.max_hp])
	if actor.curse > 0:
		actor.curse = 0
		actor.curse_turns = 0
		run.log.append("The Bramble ward lifts the curse on %s." % actor.name)


# Recovery on each of the next turns plus returned damage. Recasting renews, never stacks.
static func ward(run: Dictionary, target: Dictionary) -> void:
	target.ward_turns = Data.WARD_TURNS
	run.log.append("%s is warded: recovers %d HP and returns %d damage for %d turns." % [target.name, Data.WARD_HEAL, Data.WARD_REFLECT, Data.WARD_TURNS])


# Inspired and curse change what a unit does, so they last through its turn.
static func _finish_turn(run: Dictionary) -> void:
	var actor := current_unit(run)
	if actor.is_empty() or actor.hp <= 0:
		return
	actor.energy = 0
	if actor.fury_turns > 0:
		actor.fury_turns -= 1
		if actor.fury_turns == 0:
			actor.fury = 0
	if actor.curse_turns > 0:
		actor.curse_turns -= 1
		if actor.curse_turns == 0:
			actor.curse = 0
			run.log.append("%s is no longer cursed." % actor.name)


static func advance(run: Dictionary) -> void:
	_finish_turn(run)
	run.uses = {}
	run.turn += 1
	if run.turn >= run.order.size():
		run.round += 1
		for e in run.enemies:
			e.erase("marked")
		run.erase("roar")
		set_order(run)
		plan_round(run)
	begin_turn(run)


# Shields never add. A shield skill sets its amount; a side shield keeps the stronger one.
static func guard(run: Dictionary, target: Dictionary, power: int, turns := Data.GUARD_TURNS, replaces := false) -> void:
	var active: bool = target.guard > 0 and target.guard_turns > 0
	var kept: int = target.guard if active and not replaces else 0
	target.guard = maxi(maxi(kept, power - target.curse), 0)
	target.guard_turns = turns
	run.log.append("%s %s a %d shield for %d turns." % [target.name, "restores" if active else "gains", target.guard, turns])


static func fury(run: Dictionary, target: Dictionary, power: int, turns := 3) -> void:
	var active: bool = target.fury_turns > 0
	target.fury = maxi(0, power - target.curse)
	target.fury_turns = turns
	run.log.append("%s %s Inspired +%d for %d turns." % [target.name, "renews" if active else "gains", target.fury, turns])


# Returns [HP restored, healing power after crit and curse].
static func heal_unit(run: Dictionary, actor: Dictionary, target: Dictionary, power: int) -> Array:
	var crit := roll_crit(run, actor)
	var amount := maxi(0, (ceili(power * Data.CRIT_MULTIPLIER) if crit else power) - target.curse)
	var healed := mini(target.max_hp - target.hp, amount)
	target.hp += healed
	var event := {"type": "heal", "target_id": target.id, "amount": healed}
	if crit:
		event.crit = true
		run.log.append("%s lands a critical heal on %s!" % [actor.name, target.name])
	run.events.append(event)
	return [healed, amount]
