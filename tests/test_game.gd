# Cases translated from catacomb-cats2 src/game.test.ts.
extends "res://tests/case.gd"

const Game := preload("res://rules/game.gd")
const State := preload("res://rules/state.gd")
const Abilities := preload("res://rules/abilities.gd")

const SKILLS := {"clover": ["heal", "renewal", "revive"]}


func _start() -> Dictionary:
	return Game.create_run(["pip", "miso", "clover"], 1, {"skills": SKILLS})


# Hands the turn to `id` with plenty of energy.
func _turn(run: Dictionary, id: String) -> Dictionary:
	var others: Array = run.party.filter(func(u): return u.id != id) + run.enemies
	run.order = [id] + others.map(func(u): return u.id)
	run.turn = 0
	run.uses = {}
	State.current_unit(run).energy = 6
	return run


# Wins the current room with one strike.
func _clear(run: Dictionary) -> Dictionary:
	for e in run.enemies:
		e.hp = 0
	run.enemies[0].hp = 1
	run.enemies[0].armor = 0
	run.enemies[0].guard = 0
	return Game.act(_turn(run, State.living(run.party)[0].id), "strike", "e0")


func _energy(run: Dictionary) -> int:
	return State.current_unit(run).energy


func test_initiative_energy_and_immutable_actions() -> void:
	var r := _start()
	eq(State.current_unit(r).id, "pip")
	var next := Game.act(r, "strike", "e0")
	eq([_energy(next), next.enemies[0].hp, r.enemies[0].hp], [2, 43, 47])
	eq(State.current_unit(Game.end_turn(next)).id, "miso")


func test_invalid_actions_never_mutate_or_spend_energy() -> void:
	var r := _start()
	ok(is_same(Game.act(r, "strike", "pip"), r), "ally as enemy")
	ok(is_same(Game.act(r, "bad", "e0"), r), "unknown skill")
	State.current_unit(r).energy = 0
	ok(is_same(Game.act(r, "line", "e0"), r), "no energy")


func test_one_energy_skills_stop_at_three_uses() -> void:
	var r := _turn(_start(), "pip")
	r.enemies[0].hp = 500
	for i in 3:
		r = Game.act(r, "strike", "e0")
	eq([_energy(r), Abilities.uses(r, "strike")], [3, 3])
	ok(is_same(Game.act(r, "strike", "e0"), r))
	eq(Abilities.uses(Game.end_turn(r), "strike"), 0)


func test_two_energy_skills_stop_at_two_uses() -> void:
	var r := _turn(_start(), "clover")
	r.party[1].hp = 1
	r = Game.act(Game.act(r, "heal", "miso"), "heal", "miso")
	eq(_energy(r), 2)
	ok(is_same(Game.act(r, "heal", "miso"), r))


func test_energy_resets_each_round() -> void:
	var r := Game.act(_start(), "strike", "e0")
	for i in 20:
		if r.round == 1:
			r = Game.end_turn(r)
	eq([r.round, _energy(r), Abilities.uses(r, "strike")], [2, 3, 0])


func test_room_rewards_recovery_and_victory() -> void:
	var r := _start()
	r.party[0].hp -= 20
	r = _clear(r)
	eq([r.status, r.fishbones, r.party[0].hp], ["reward", 40, 26])
	ok(is_same(Game.act(r, "strike", "e0"), r), "no action after the room")
	r = _clear(Game.next_room(_clear(Game.next_room(r))))
	eq([r.status, r.fishbones], ["victory", 180])


func test_an_idle_party_is_defeated() -> void:
	var r := _start()
	for i in 200:
		if r.status == "combat":
			r = Game.end_turn(r)
	eq(r.status, "defeat")


func test_a_run_needs_no_luck_and_is_reproducible() -> void:
	eq(Game.create_run(["miso", "luna", "ember"], 7), Game.create_run(["miso", "luna", "ember"], 7))
