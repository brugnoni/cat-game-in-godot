# What a skill can do right now (src/engine/abilities.ts).
extends RefCounted

const Data := preload("res://rules/data.gd")
const State := preload("res://rules/state.gd")

const DAMAGING := ["", "pierce", "cleave", "line", "finish", "bash", "bloom"]
const FIXED_POWER := ["counter", "ap", "revive", "roar", "mirage", "mark", "smoke", "ward"]


static func is_damaging(ability: Dictionary) -> bool:
	return ability.get("effect", "") in DAMAGING


static func limit(ability: Dictionary) -> int:
	if ability.has("turn_limit"):
		return ability.turn_limit
	return 3 if ability.cost == 1 else 2 if ability.cost == 2 else 1000000


static func uses(run: Dictionary, ability_id: String) -> int:
	return run.uses.get(ability_id, 0)


# Why the current cat cannot use the skill, or "".
static func unavailable_reason(run: Dictionary, ability: Dictionary) -> String:
	var actor := State.current_unit(run)
	if run.status != "combat" or actor.is_empty() or actor.hp <= 0 or not State.is_cat(run, actor):
		return "Not your turn"
	var remaining: int = actor.cooldowns.get(ability.id, 0)
	if remaining > 0:
		return "Cooldown: ready in %d turn%s" % [remaining, "" if remaining == 1 else "s"]
	if ability.cost > actor.energy:
		return "Not enough energy"
	if uses(run, ability.id) >= limit(ability):
		return "Turn limit reached"
	if ability.has("room_limit") and run.room_uses.get("%s:%s" % [actor.id, ability.id], 0) >= ability.room_limit:
		return "Already used this room"
	return ""


static func power(run: Dictionary, actor: Dictionary, ability: Dictionary) -> int:
	var effect: String = ability.get("effect", "")
	if effect == "taunt" or effect in FIXED_POWER:
		return ability.power
	# Inspiration does not amplify other blessings.
	var inspired: int = 0 if effect == "fury" or effect == "rally" else actor.fury
	var roared: int = 0 if State.is_cat(run, actor) else run.get("roar", 0)
	return maxi(0, ability.power + inspired - actor.curse - roared)


# Why the skill cannot be used on that target, or "".
static func target_unavailable_reason(run: Dictionary, ability: Dictionary, target_id: String) -> String:
	var actor := State.current_unit(run)
	if actor.is_empty() or actor.hp <= 0:
		return "No living caster"
	var effect: String = ability.get("effect", "")
	if ability.target in ["self", "all-allies", "all-enemies"]:
		if actor.id != target_id:
			return "This skill targets the caster or whole group"
		if effect == "heal-all" and not run.party.any(func(u): return u.hp > 0 and (u.hp < u.max_hp or u.curse > 0)):
			return "All living allies are already at full HP"
		return ""
	if ability.target == "fallen-ally":
		var fallen := State.find(run.party, target_id)
		return "" if not fallen.is_empty() and fallen.hp <= 0 else "Choose a fallen ally to revive"
	var group: Array = run.enemies if ability.target == "enemy" else run.party
	var target := State.find(State.living(group), target_id)
	if target.is_empty():
		return "Choose a living " + ability.target
	# A cursed ally can still be targeted: healing also lifts the curse.
	if effect == "heal" and target.hp >= target.max_hp and target.curse == 0:
		return "Already at full HP"
	if (effect == "guard" and target.guard > 0
			and target.guard_turns >= ability.get("duration", Data.GUARD_TURNS)
			# A stronger shield can still replace a weaker one at full duration.
			and maxi(0, power(run, actor, ability) - target.curse) <= target.guard):
		return "Guard is already at full duration"
	if effect == "mirage":
		if State.living(run.enemies).size() < 2:
			return "Mirage needs a second living enemy"
		var plan: Dictionary = target.get("plan", {})
		if plan.get("kind", "") != "attack" or plan.get("wide", false) or plan.has("mirage_id"):
			return "Mirage needs a single announced attack"
	if effect == "mark" and target.get("marked", false):
		return "Already marked this round"
	if effect == "finish" and target.hp * 100 >= target.max_hp * 40:
		return "Only an enemy below 40% HP"
	if effect == "smoke" and target.get("smoke", false):
		return "Already hidden in smoke"
	if effect == "fury" and target.fury_turns >= 3:
		return "Inspired is already at full duration"
	return ""


# The units a skill reaches if `chosen_id` is picked; also what the aim outline shows.
static func reach(run: Dictionary, ability: Dictionary, chosen_id: String) -> Array:
	var actor := State.current_unit(run)
	var foes := State.living(run.enemies)
	var cats := State.living(run.party)
	var pick := func(group: Array) -> Array:
		var chosen := State.find(group, chosen_id)
		return group.slice(0, 1) if chosen.is_empty() else [chosen]
	var caster: Array = [] if actor.is_empty() else [actor]
	if ability.get("effect", "") == "line":
		for i in foes.size():
			if foes[i].id == chosen_id:
				return foes.slice(i, i + ability.get("falloff", Data.LINE_FALLOFF).size())
		return foes
	match ability.target:
		"enemy":
			return pick.call(foes)
		"all-enemies":
			return foes
		"all-allies":
			return cats
		"ally":
			return pick.call(cats) if not State.find(cats, chosen_id).is_empty() else caster
		"fallen-ally":
			return run.party.filter(func(u): return u.hp <= 0)
		_:
			return caster
