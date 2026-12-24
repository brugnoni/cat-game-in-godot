# Public rules API (src/engine/actions.ts). Actions return a new run; an invalid
# action returns the very same one.
extends RefCounted

const Data := preload("res://rules/data.gd")
const Units := preload("res://rules/units.gd")
const State := preload("res://rules/state.gd")
const Abilities := preload("res://rules/abilities.gd")
const Damage := preload("res://rules/damage.gd")
const EnemyAI := preload("res://rules/enemy_ai.gd")
const Room := preload("res://rules/room.gd")
const Rng := preload("res://rules/rng.gd")


# options: "crit" turns on critical hits, misses and evasion;
# "skills" maps a cat id to its two equipped skills (the free pair by default).
static func create_run(party: Array, run_seed := 1, options := {}) -> Dictionary:
	assert(party.size() == 3 and party.all(func(id): return Data.CATS.has(id) and party.count(id) == 1),
		"Choose three different cats.")
	var crit: bool = options.get("crit", false)
	var chance := Data.BASE_CRIT_CHANCE if crit else 0
	var run := {
		"rng": run_seed & Rng.MASK,
		"crit_rng": (run_seed ^ 0x9e3779b9) & Rng.MASK,
		"luck": crit, "crit_chance": chance,
		"events": [], "event_id": 0,
		"party": party.map(func(id): return Units.cat(id, options.get("skills", {}).get(id, []))),
		"enemies": Units.room_enemies(0),
		"order": [], "turn": 0, "round": 1, "room": 0,
		"status": "combat", "log": ["The descent begins."], "fishbones": 0,
		"uses": {}, "room_uses": {},
	}
	_enter_room(run)
	return run


static func _enter_room(run: Dictionary) -> void:
	for cat in run.party:
		State.clear_effects(cat)
		cat.cooldowns = {}
	State.set_order(run)
	State.plan_round(run)
	State.begin_turn(run)
	EnemyAI.resolve_enemies(run)
	State.drop_fallen_enemies(run)


static func _copy(state: Dictionary) -> Dictionary:
	var run := state.duplicate(true)
	run.events = []
	run.event_id += 1
	return run


static func _finish(run: Dictionary) -> Dictionary:
	State.drop_fallen_enemies(run)
	run.log = run.log.slice(-60)
	return run


static func act(state: Dictionary, ability_id: String, target_id: String) -> Dictionary:
	var actor := State.current_unit(state)
	var ability := State.find(actor.get("abilities", []), ability_id)
	if (ability.is_empty()
			or Abilities.unavailable_reason(state, ability) != ""
			or Abilities.target_unavailable_reason(state, ability, target_id) != ""):
		return state
	var run := _copy(state)
	var a := State.current_unit(run)
	var target := State.find(State.units(run), target_id)
	a.energy -= ability.cost
	run.uses[ability.id] = Abilities.uses(run, ability.id) + 1
	var key := "%s:%s" % [a.id, ability.id]
	run.room_uses[key] = run.room_uses.get(key, 0) + 1
	var wait: int = ability.get("cooldown_turns", 0)
	if wait > 0:
		a.cooldowns[ability.id] = wait + 1
	_apply_ability(run, a, ability, target)
	# The turn ends by itself when nothing usable is left.
	if not Room.settle(run) and not EnemyAI.can_act(run, State.current_unit(run)):
		if a.energy > 0:
			run.log.append("%s has no usable skills left and passes." % a.name)
		State.advance(run)
		EnemyAI.resolve_enemies(run)
	return _finish(run)


static func end_turn(state: Dictionary) -> Dictionary:
	if state.status != "combat":
		return state
	var run := _copy(state)
	State.advance(run)
	EnemyAI.resolve_enemies(run)
	return _finish(run)


static func next_room(state: Dictionary) -> Dictionary:
	if state.status != "reward":
		return state
	var run := _copy(state)
	run.room += 1
	run.enemies = Units.room_enemies(run.room)
	run.round = 1
	run.status = "combat"
	run.uses = {}
	run.room_uses = {}
	run.erase("taunt_id")
	run.erase("roar")
	run.log.append("Entering room %d." % (run.room + 1))
	_enter_room(run)
	return _finish(run)


static func _heal_line(run: Dictionary, actor: Dictionary, target: Dictionary, power: int) -> int:
	var result := State.heal_unit(run, actor, target, power)
	run.log.append("%s heals %s: +%d HP (%d healing power; %d/%d HP)." % [actor.name, target.name, result[0], result[1], target.hp, target.max_hp])
	return result[1] - result[0]


static func _apply_ability(run: Dictionary, actor: Dictionary, ability: Dictionary, target: Dictionary) -> void:
	var power := Abilities.power(run, actor, ability)
	run.log.append("%s uses %s." % [actor.name, ability.name])
	match ability.get("effect", ""):
		"revive":
			target.hp = maxi(1, ceili(target.max_hp * power / 100.0))
			State.clear_effects(target)
			if run.get("taunt_id", "") == target.id:
				run.erase("taunt_id")
			# A revived ally joins the initiative queue at the next round only.
			var order: Array = []
			for i in run.order.size():
				if run.order[i] != target.id or i <= run.turn:
					order.append(run.order[i])
			run.order = order
			run.events.append({"type": "heal", "target_id": target.id, "amount": target.hp})
			run.log.append("%s revives %s at %d%% HP (%d/%d). They act next round." % [actor.name, target.name, power, target.hp, target.max_hp])
		"heal", "heal-all":
			for t in Abilities.reach(run, ability, target.id):
				_heal_line(run, actor, t, power)
				if t.curse > 0:
					t.curse = 0
					t.curse_turns = 0
					run.log.append("%s lifts the curse on %s." % [actor.name, t.name])
		"guard":
			# A group shield is a side shield: it keeps a stronger one.
			for t in Abilities.reach(run, ability, target.id):
				State.guard(run, t, power, Data.GUARD_TURNS, ability.target != "all-allies")
		"counter":
			actor.reflect = power
			actor.reflect_turns = 1
			run.log.append("%s braces: attackers take %d damage back until their next turn." % [actor.name, power])
		"bash":
			Damage.hurt(run, actor, target, ability, 1.0, power)
			if actor.hp > 0:
				State.guard(run, actor, Data.BASH_SHIELD)
		"bloom":
			Damage.hurt(run, actor, target, ability, 1.0, power)
			var hurt_most := State.most_wounded(run.party)
			if actor.hp > 0 and not hurt_most.is_empty():
				_heal_line(run, actor, hurt_most, Data.BLOOM_HEAL)
		"rally":
			for t in Abilities.reach(run, ability, target.id):
				State.fury(run, t, power)
		"fury":
			State.fury(run, target, power)
		"ward":
			State.ward(run, target)
		"smoke":
			target.smoke = true
			run.log.append("%s is hidden in smoke: the next attack misses." % target.name)
		"taunt":
			run.taunt_id = actor.id
			# Only the attacks still pending move; curses and benefits keep their target.
			for e in run.enemies:
				if e.get("plan", {}).get("kind", "") == "attack":
					e.plan.target_id = actor.id
					e.plan.redirected = true
			if power > 0:
				State.guard(run, actor, power)
			run.log.append("%s taunts: enemies attack this cat until its next turn." % actor.name)
		"ap":
			if target.id == actor.id:
				target.energy += power
			else:
				target.bonus_energy += power
			run.log.append("%s opens the Moonwell: %s gets +%d energy %s." % [actor.name, target.name, power, "this turn" if target.id == actor.id else "next turn"])
		"mirage":
			# The next living enemy after the attacker takes the blow.
			var alive := State.living(run.enemies)
			var next: Dictionary = alive[(alive.find(target) + 1) % alive.size()]
			target.plan.mirage_id = next.id
			run.log.append("%s conjures a Mirage: %s's attack will land on %s." % [actor.name, target.name, next.name])
		"mark":
			target.marked = true
			run.log.append("%s marks %s: +%d damage per hit until the round ends." % [actor.name, target.name, power])
		"burn":
			target.burn = power
			target.burn_turns = 2
			run.log.append("%s sets %s ablaze: %d damage at the start of each of its next 2 turns." % [actor.name, target.name, power])
		"roar":
			run.roar = power
			run.log.append("%s roars: every enemy deals %d less damage until the round ends." % [actor.name, power])
		"cleave":
			for t in Abilities.reach(run, ability, target.id):
				if actor.hp <= 0:
					break
				Damage.hurt(run, actor, t, ability, 1.0, power)
		"line":
			# The target takes the full hit; the enemies behind it take less.
			var reached := Abilities.reach(run, ability, target.id)
			for i in reached.size():
				if actor.hp > 0:
					Damage.hurt(run, actor, reached[i], ability, Data.LINE_FALLOFF[i], power)
		_:
			Damage.hurt(run, actor, target, ability, 1.0, power)
