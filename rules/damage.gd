# Hit resolution (src/engine/damage.ts).
extends RefCounted

const Data := preload("res://rules/data.gd")
const State := preload("res://rules/state.gd")
const Abilities := preload("res://rules/abilities.gd")


# What a hit would do. `scale` shrinks it (Dagger line). Piercing ignores armor and Guard.
static func preview(run: Dictionary, actor: Dictionary, ability: Dictionary, target: Dictionary,
		scale := 1.0, crit := false, base := -1) -> Dictionary:
	if base < 0:
		base = Abilities.power(run, actor, ability)
	var scaled: int = (base if scale == 1.0 else roundi(base * scale)) + (Data.LUNAR_MARK if target.get("marked", false) else 0)
	var power: int = ceili(scaled * Data.CRIT_MULTIPLIER) if crit else scaled
	var pierce: bool = ability.get("effect", "") == "pierce"
	var armor: int = 0 if pierce else mini(target.armor, power)
	var after_armor := maxi(0, power - armor)
	var blocked: int = 0 if pierce else mini(target.guard, after_armor)
	var damage: int = mini(target.hp, maxi(0, after_armor - blocked))
	return {"power": power, "armor": armor, "blocked": blocked, "damage": damage, "remaining_hp": target.hp - damage}


static func hurt(run: Dictionary, actor: Dictionary, target: Dictionary, ability: Dictionary,
		scale := 1.0, base := -1) -> void:
	if target.get("smoke", false):
		target.erase("smoke")
		run.events.append({"type": "avoid", "target_id": target.id, "kind": "miss"})
		run.log.append("%s's attack is lost in the smoke around %s." % [actor.name, target.name])
		return
	var avoided := State.roll_avoid(run, target)
	if avoided:
		run.events.append({"type": "avoid", "target_id": target.id, "kind": avoided})
		run.log.append("%s misses %s!" % [actor.name, target.name] if avoided == "miss"
			else "%s evades %s's attack!" % [target.name, actor.name])
		return
	var crit := State.roll_crit(run, actor)
	var hit := preview(run, actor, ability, target, scale, crit, base)
	var dealt: int = hit.damage
	target.guard -= hit.blocked
	if target.guard == 0:
		target.guard_turns = 0
	target.hp = hit.remaining_hp
	var event := {"type": "hit", "target_id": target.id, "damage": dealt, "absorbed": hit.armor + hit.blocked}
	if crit:
		event.crit = true
		run.log.append("%s scores a critical hit on %s!" % [actor.name, target.name])
	run.events.append(event)
	var steal: int = ability.get("lifesteal", 0)
	if steal > 0 and dealt > 0 and actor.hp > 0:
		var drained := mini(actor.max_hp - actor.hp, ceili(dealt * steal / 100.0))
		if drained > 0:
			actor.hp += drained
			run.events.append({"type": "heal", "target_id": actor.id, "amount": drained})
			run.log.append("%s drains %d HP from %s." % [actor.name, drained, target.name])
	run.log.append("%s hits %s: %d damage (%d attack power, %d armor, %d Guard blocked; %d/%d HP)." % [
		actor.name, target.name, dealt, hit.power, hit.armor, hit.blocked, target.hp, target.max_hp])
	var returned: int = (target.reflect if target.reflect_turns > 0 else 0) + (Data.WARD_REFLECT if target.ward_turns > 0 else 0)
	# Returned damage is applied directly, so it can never be returned again.
	if dealt > 0 and returned > 0 and actor.hp > 0:
		var reflected := mini(actor.hp, returned)
		actor.hp -= reflected
		run.events.append({"type": "hit", "target_id": actor.id, "damage": reflected, "absorbed": 0})
		run.log.append("%s reflects %d damage to %s (%d/%d HP)." % [target.name, reflected, actor.name, actor.hp, actor.max_hp])
