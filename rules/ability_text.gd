# What each skill does, in words (src/abilityText.ts).
extends RefCounted

const Data := preload("res://rules/data.gd")

const INSPIRED_TURNS := 3
const RENEWS := "Refreshing this ability restores the duration (does not stack)."


static func target_label(ability: Dictionary) -> String:
	match ability.get("effect", ""):
		"heal-all":
			return "All allies"
		"cleave", "roar":
			return "All enemies"
		"line":
			return "Line of enemies"
	return {"enemy": "1 enemy", "ally": "1 ally", "fallen-ally": "1 fallen ally",
		"all-allies": "All allies", "all-enemies": "All enemies", "self": "Self"}[ability.target]


# `power` is the current one, with Inspired and curses applied.
static func describe(ability: Dictionary, power: int) -> String:
	var turns: int = ability.get("duration", Data.GUARD_TURNS)
	var text := "Deal %d damage to 1 enemy." % power
	match ability.get("effect", ""):
		"pierce":
			text += " Ignores armor and shields."
		"line":
			text = "Hit 1 enemy for %d, the one behind it for %d and the next for %d." % [
				power, roundi(power * Data.LINE_FALLOFF[1]), roundi(power * Data.LINE_FALLOFF[2])]
		"cleave":
			text = "Deal %d damage to all enemies." % power
		"burn":
			text = "Burn 1 enemy: %d damage at the start of each of its next 2 turns. Burning again renews it (does not stack)." % power
		"roar":
			text = "Every enemy deals %d less damage until the round ends." % power
		"finish":
			text += " Only on an enemy below 40% HP."
		"smoke":
			text = "The next attack against 1 ally misses."
		"heal":
			text = "Heal 1 ally for %d HP. Also lifts a curse." % power
		"heal-all":
			text = "Heal all living allies for %d HP each. Also lifts curses." % power
		"revive":
			text = "Revive a fallen ally at %d%% max HP. They act next round." % ability.power
		"ward":
			text = "Heal 1 ally for %d HP at the start of each of its next %d turns. Also returns %d damage to attackers while it lasts." % [power, Data.WARD_TURNS, Data.WARD_REFLECT]
		"bash":
			text += " Also gives the caster a %d shield." % Data.BASH_SHIELD
		"bloom":
			text += " Also heals the most wounded ally for %d HP." % Data.BLOOM_HEAL
		"rally":
			text = "Inspire all living allies: +%d to damage, healing and shields for %d turns. %s" % [power, INSPIRED_TURNS, RENEWS]
		"guard":
			if ability.target == "all-allies":
				text = "Shield all living allies for %d for %d turns. Never lowers a stronger shield." % [power, turns]
			else:
				text = "Shield 1 ally for %d for %d turns. Using it again restores the full shield (does not stack)." % [power, turns]
		"fury":
			text = "Inspire 1 ally: +%d to damage, healing and shields for %d turns. %s" % [power, INSPIRED_TURNS, RENEWS]
		"taunt":
			text = "Enemies attack this cat until its next turn. Also gives it a %d shield for %d turns." % [power, turns]
		"counter":
			text = "Attackers take %d damage back until this cat's next turn. Only hits that deal damage are returned." % power
		"ap":
			text = "An ally gets +%d energy on its turn. Once per room." % power
		"mirage":
			text = "An announced attack of 1 enemy lands on another enemy. Not against a blow to the whole team."
		"mark":
			text = "1 enemy takes +%d damage per hit until the round ends." % power
	if ability.has("lifesteal"):
		text += " Heals the caster for %d%% of the damage dealt." % ability.lifesteal
	return text
