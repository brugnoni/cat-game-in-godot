extends "res://tests/case.gd"

const Damage := preload("res://rules/damage.gd")
const Units := preload("res://rules/units.gd")


func _run() -> Dictionary:
	var run := {"status": "combat", "party": [Units.cat("pip")], "enemies": Units.room_enemies(1),
		"order": ["pip"], "turn": 0, "uses": {}, "room_uses": {}, "events": [], "log": [],
		"luck": false, "crit_chance": 0}
	return run


func test_armor_then_guard_absorb_a_regular_attack() -> void:
	var run := _run()
	var sentry: Dictionary = run.enemies[0]
	var strike: Dictionary = run.party[0].abilities[0]
	strike.power = 10
	Damage.hurt(run, run.party[0], sentry, strike)
	eq([sentry.hp, sentry.guard], [39, 0])


func test_pierce_ignores_every_defense() -> void:
	var run := _run()
	var pierce: Dictionary = run.party[0].abilities[2]
	eq(Damage.preview(run, run.party[0], pierce, run.enemies[0]).damage, 8)


func test_a_critical_hit_rounds_up_before_armor() -> void:
	var run := _run()
	var line: Dictionary = run.party[0].abilities[1]
	eq(Damage.preview(run, run.party[0], line, run.enemies[2], 1.0, true).power, 8)
