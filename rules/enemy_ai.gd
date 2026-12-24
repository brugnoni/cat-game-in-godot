# Enemy intents and enemy turns (src/engine/enemyAI.ts).
extends RefCounted

const Data := preload("res://rules/data.gd")
const State := preload("res://rules/state.gd")
const Abilities := preload("res://rules/abilities.gd")
const Damage := preload("res://rules/damage.gd")
const Room := preload("res://rules/room.gd")

const INTENT_LABELS := {
	"attack": "Attack", "curse": "Curse", "heal": "Heal an ally", "inspire": "Inspire an ally",
	"ward": "Shield an ally", "mirror": "Raise Mirror spores", "charge": "Wind up",
	"slam": "Heavy blow", "raise": "Raise a fallen ally", "blow": "Blow to the whole team",
}
const SLAM_SCALE := 2.0


# What this enemy declared for the round, until it acts; {} otherwise.
static func intent(run: Dictionary, enemy: Dictionary) -> Dictionary:
	if run.status != "combat" or enemy.hp <= 0 or not enemy.has("plan"):
		return {}
	var shown: Dictionary = enemy.plan.duplicate()
	shown.label = INTENT_LABELS[shown.kind]
	var marked := State.find(State.living(run.party), shown.get("target_id", ""))
	shown.erase("target_id")
	if not marked.is_empty() and not shown.has("mirage_id"):
		shown.target_id = marked.id
	return shown


# True if the current cat can still use at least one skill on some valid target.
static func can_act(run: Dictionary, actor: Dictionary) -> bool:
	var targets: Array = [actor.id] + State.units(run).map(func(u): return u.id)
	return actor.abilities.any(func(ability):
		return (Abilities.unavailable_reason(run, ability) == ""
			and targets.any(func(id): return Abilities.target_unavailable_reason(run, ability, id) == "")))


# Advances the queue until a cat has something to do or the room ends.
static func resolve_enemies(run: Dictionary) -> void:
	var safety := 0
	while run.status == "combat" and safety < 100:
		safety += 1
		if State.living(run.party).is_empty():
			Room.settle(run)
			return
		var actor := State.current_unit(run)
		if actor.is_empty() or actor.hp <= 0:
			State.advance(run)
			continue
		if State.is_cat(run, actor):
			if can_act(run, actor):
				return
			run.log.append("%s passes: no usable skills left this turn." % actor.name if actor.energy > 0
				else "%s automatically passes: no energy remains." % actor.name)
		else:
			_enemy_turn(run, actor)
			if Room.settle(run):
				return
		State.advance(run)


static func _enemy_turn(run: Dictionary, actor: Dictionary) -> void:
	var first_event: int = run.events.size()
	var first_line: int = run.log.size()
	var plan: Dictionary = actor.plan if actor.has("plan") else State.plan_enemy_action(run, actor)
	var kind: String = plan.kind
	var ally := State.find(run.enemies.filter(func(u): return (u.hp <= 0) == (kind == "raise")), plan.get("ally_id", ""))
	var victim := {}
	if (kind == "attack" and not plan.has("mirage_id")) or kind in ["curse", "charge", "slam"]:
		# A cat that fell before this turn is replaced now; an attack asks Taunt first.
		var cats := State.living(run.party)
		victim = State.find(cats, plan.get("target_id", ""))
		if victim.is_empty() and kind == "attack":
			victim = State.find(cats, run.get("taunt_id", ""))
		if victim.is_empty():
			victim = State.find(cats, State.pick_living(run, run.party))
	if actor.burn_turns > 0:
		var lost := mini(actor.hp, actor.burn)
		actor.hp -= lost
		actor.burn_turns -= 1
		run.events.append({"type": "hit", "target_id": actor.id, "damage": lost, "absorbed": 0})
		run.log.append("%s burns: %d damage (%d/%d HP)." % [actor.name, lost, actor.hp, actor.max_hp])
	if actor.hp > 0:
		_execute(run, actor, plan, ally, victim)
	if run.events.size() == first_event:
		run.events.append({"type": "act", "target_id": actor.id})
	for i in range(first_event, run.events.size()):
		run.events[i].actor_id = actor.id
		run.events[i].round = run.round
	run.events[first_event].lines = run.log.slice(first_line)
	actor.erase("plan")


static func _execute(run: Dictionary, actor: Dictionary, plan: Dictionary, ally: Dictionary, victim: Dictionary) -> void:
	var attack: Dictionary = actor.abilities[0]
	if plan.has("ally_id") and ally.is_empty():
		# A benefit is lost with its ally.
		run.log.append("%s has no one left to help." % actor.name)
		return
	match plan.kind:
		"heal":
			run.room_uses[actor.id + ":heal"] = run.room_uses.get(actor.id + ":heal", 0) + 1
			var healed: int = State.heal_unit(run, actor, ally, maxi(0, 6 + actor.fury - actor.curse))[0]
			run.log.append("%s heals %s: +%d HP (%d/%d)." % [actor.name, ally.name, healed, ally.hp, ally.max_hp])
		"raise":
			run.room_uses[actor.id + ":raise"] = run.room_uses.get(actor.id + ":raise", 0) + 1
			ally.hp = mini(ally.max_hp, Data.RAISE_HP)
			State.clear_effects(ally)
			run.log.append("%s raises %s (%d/%d)." % [actor.name, ally.name, ally.hp, ally.max_hp])
		"inspire":
			State.fury(run, ally, maxi(0, 2 - actor.curse), 2)
		"ward":
			State.guard(run, ally, maxi(0, 5 + actor.fury - actor.curse), 2)
		"mirror":
			if actor.reflect_turns == 0:
				actor.reflect = 2
			actor.reflect_turns = 2
			run.log.append("%s raises Mirror spores: reflect %d damage for 2 turns (does not stack)." % [actor.name, actor.reflect])
		"curse":
			var power := maxi(0, Data.ENEMY_TRAITS.get(actor.name, {}).get("curse", 1) - actor.curse)
			victim.curse = maxi(victim.curse, power)
			victim.curse_turns = 2
			run.log.append("%s curses %s: -%d to all skill output for 2 turns (active -%d)." % [actor.name, victim.name, power, victim.curse])
			if plan.get("warns", false):
				actor.blow_due = true
				run.log.append("%s gathers its strength: a blow to the whole team comes next round." % actor.name)
		"charge":
			actor.mark = victim.id
			run.log.append("%s winds up a heavy blow at %s." % [actor.name, victim.name])
		"slam":
			actor.erase("mark")
			Damage.hurt(run, actor, victim, attack, SLAM_SCALE)
		"blow":
			actor.blow_due = false
			var base := maxi(0, Data.ENEMY_TRAITS.get(actor.name, {}).get("blow", 0) - actor.curse)
			for cat in run.party:
				if cat.hp > 0:
					Damage.hurt(run, actor, cat, attack, 1.0, base)
		_:
			if plan.has("mirage_id"):
				var lured := State.find(State.living(run.enemies), plan.mirage_id)
				if lured.is_empty():
					run.log.append("%s's attack finds no one." % actor.name)
				else:
					Damage.hurt(run, actor, lured, attack)
			else:
				Damage.hurt(run, actor, victim, attack)
