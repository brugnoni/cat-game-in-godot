extends "res://tests/case.gd"

const AbilityText := preload("res://rules/ability_text.gd")
const Data := preload("res://rules/data.gd")


func test_every_skill_says_what_it_does() -> void:
	for cat in Data.CATS.values():
		for ability in cat.abilities:
			var text := AbilityText.describe(ability, ability.power)
			# Only plain hits and their variants may use the default sentence.
			if ability.get("effect", "") not in ["", "pierce", "finish", "bash", "bloom"]:
				ok(not text.begins_with("Deal %d damage to 1 enemy" % ability.power), ability.name)
			ok(AbilityText.target_label(ability) != "" and "%" not in text.replace("% ", "").replace("%.", ""), ability.name + ": " + text)


func test_taunt_describes_the_taunt_and_its_shield() -> void:
	var taunt: Dictionary = Data.CATS.miso.abilities[2]
	eq(AbilityText.describe(taunt, 8), "Enemies attack this cat until its next turn. Also gives it a 8 shield for 3 turns.")
