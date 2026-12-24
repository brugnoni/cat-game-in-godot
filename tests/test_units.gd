extends "res://tests/case.gd"

const Rng := preload("res://rules/rng.gd")
const Units := preload("res://rules/units.gd")


func test_rng_matches_the_typescript_engine() -> void:
	var run := {"rng": 12345}
	for expected in [4207900869, 1317490944, 2079646450, 3513001552]:
		eq(int(Rng.next(run, "rng") * 4294967296.0), expected)
	eq(run.rng, 3031308301, "state")


func test_cat_carries_basic_attack_and_two_skills() -> void:
	eq(Units.cat("miso").abilities.map(func(a): return a.id), ["strike", "guard", "taunt"])
	eq(Units.cat("clover", ["bloom", "heal"]).abilities.map(func(a): return a.id), ["strike", "heal", "bloom"])


func test_tank_foes_start_with_armor_and_guard() -> void:
	var sentry: Dictionary = Units.room_enemies(1)[0]
	eq([sentry.name, sentry.armor, sentry.guard, sentry.guard_turns], ["Bone sentry", 2, 6, 2])
