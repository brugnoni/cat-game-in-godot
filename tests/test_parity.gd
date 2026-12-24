# Replays fights recorded on the original engine (tools/rules_trace/README.md).
extends "res://tests/case.gd"

const Game := preload("res://rules/game.gd")
const State := preload("res://rules/state.gd")
const Abilities := preload("res://rules/abilities.gd")
const Damage := preload("res://rules/damage.gd")
const EnemyAI := preload("res://rules/enemy_ai.gd")

const UNIT := ["id", "hp", "max_hp", "guard", "guard_turns", "fury", "fury_turns", "curse", "curse_turns",
	"armor", "reflect", "reflect_turns", "burn", "burn_turns", "ward_turns", "energy", "bonus_energy",
	"cooldowns", "smoke", "marked", "mark", "phase2", "blow_due", "plan"]


func _unit(u: Dictionary) -> Dictionary:
	var out := {}
	for key in UNIT:
		if u.has(key):
			out[key] = u[key]
	return out


func _view(run: Dictionary) -> Dictionary:
	var actor := State.current_unit(run)
	var all := State.units(run)
	return {
		"boons": run.boons, "boon_offer": run.boon_offer, "boon_rng": run.boon_rng, "kept_fishbones": run.kept_fishbones,
		"skills": run.party.map(func(u): return u.abilities),
		"status": run.status, "rng": run.rng, "crit_rng": run.crit_rng, "round": run.round,
		"turn": run.turn, "room": run.room, "order": run.order, "uses": run.uses,
		"room_uses": run.room_uses, "taunt_id": run.get("taunt_id", ""), "roar": run.get("roar", 0),
		"fishbones": run.fishbones, "log": run.log.slice(-40), "events": run.events,
		"party": run.party.map(_unit), "enemies": run.enemies.map(_unit),
		"intents": run.enemies.map(func(e): return EnemyAI.intent(run, e)),
		"options": actor.get("abilities", []).map(func(a): return {
			"why": Abilities.unavailable_reason(run, a),
			"targets": all.map(func(t): return Abilities.target_unavailable_reason(run, a, t.id)),
			"reach": Abilities.reach(run, a, "e1").map(func(u): return u.id),
			"damage": run.enemies.map(func(e): return Damage.preview(run, actor, a, e).damage),
		}),
	}


func test_port_matches_the_original_engine() -> void:
	var traces: Array = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/rules_traces.json"))
	ok(traces.size() > 0, "traces loaded")
	for n in traces.size():
		var trace: Dictionary = traces[n]
		var run := Game.create_run(trace.party, int(trace.seed), {"crit": trace.crit, "skills": trace.skills, "boons": true, "map": true})
		if trace.hp:
			for c in run.party:
				c.hp = int(trace.hp)
				c.max_hp = int(trace.hp)
		for i in trace.steps.size():
			var step: Array = trace.steps[i]
			match step[0]:
				"act":
					run = Game.act(run, step[1], step[2])
				"end_turn":
					run = Game.end_turn(run)
				"next_room":
					run = Game.next_room(run)
				"choose_node":
					run = Game.choose_node(run, int(step[1]))
				"rest":
					run = Game.rest(run)
				"study":
					run = Game.study(run)
				"pick_boon":
					run = Game.pick_boon(run, step[1])
			var view := JSON.stringify(_view(run), "", true)
			if view.md5_text() != step[-1]:
				eq(view, step[-1], "trace %d step %d %s" % [n, i, step.slice(0, -1)])
				return
