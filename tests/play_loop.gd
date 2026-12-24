# Plays the whole loop through the real screens: camp, expedition, payout, shop, reload.
#   godot --headless --path . -s tests/play_loop.gd
# Without --headless, add `-- --shots=DIR` to save screenshots.
extends SceneTree

const Progress := preload("res://rules/progress.gd")

const SAVE := "user://test_loop.json"

var _shots := ""
var _failures: Array[String] = []


class Errors extends Logger:
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String,
			_editor_notify: bool, _error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		count += 1


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.trim_prefix("--shots=")
	_play.call_deferred()


func _check(condition: bool, what: String) -> void:
	if not condition:
		_failures.append(what)


func _frames(file := "") -> void:
	for i in (40 if _shots and file else 2):
		await process_frame
	if _shots and file:
		root.get_texture().get_image().save_png(_shots.path_join(file + ".png"))


func _on_screen(button: Button) -> bool:
	return root.get_visible_rect().encloses(button.get_global_rect())


func _main() -> Node:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.save_path = SAVE
	root.add_child(main)
	return main


# Wins the run with sturdy cats and fragile foes, pressing only real buttons.
func _win(main: Node) -> void:
	var battle: Node = main.screen
	battle.step_seconds = 0.0
	var seen := {}
	for press in 400:
		await _frames()
		while battle.busy:
			await process_frame
		var status: String = battle.run.status
		if not seen.has(status):
			seen[status] = true
			if status != "combat":
				await _frames("loop_" + status)
		for button: Button in battle.choice_buttons:
			_check(_on_screen(button), "choice off screen in " + status)
		if status in ["victory", "defeat"]:
			break
		if status != "combat":
			battle.choice_buttons[0 if status != "campfire" else press % 2].pressed.emit()
			continue
		for cat in battle.run.party:
			cat.hp = 900
			cat.max_hp = 900
		for enemy in battle.run.enemies:
			enemy.hp = mini(enemy.hp, 4)
		var usable: Array = battle.skill_buttons.values().filter(func(b): return not b.disabled)
		if usable.is_empty():
			battle.end_button.pressed.emit()
			continue
		usable[0].pressed.emit()
		if battle.pending:
			var targets: Array = battle.plates.values().filter(func(p): return not p.disabled)
			if targets.is_empty():
				battle.pick_skill(battle.pending)
				battle.end_button.pressed.emit()
			else:
				targets[-1].pressed.emit()
	_check(battle.run.status == "victory", "did not win, ended in " + battle.run.status)
	for status in ["map", "boon", "reward", "victory"]:
		_check(seen.has(status), "never saw " + status)
	battle.choice_buttons[0].pressed.emit()
	await _frames()


func _play() -> void:
	var errors := Errors.new()
	OS.add_logger(errors)
	DirAccess.remove_absolute(SAVE)
	var main := _main()
	var camp: Node = main.screen
	await _frames("loop_camp")
	for button: Button in camp.skill_cards.values() + [camp.start_button, camp.join_button]:
		_check(_on_screen(button), "camp button off screen")
	# Swap Mei for Luna.
	camp.cat_buttons.clover.pressed.emit()
	camp.join_button.pressed.emit()
	_check(camp.start_button.disabled, "set out with two cats")
	camp.cat_buttons.luna.pressed.emit()
	camp.join_button.pressed.emit()
	camp.start_button.pressed.emit()
	_check(main.screen.run.party.map(func(c): return c.id) == ["miso", "pip", "luna"], "wrong party")
	await _win(main)

	camp = main.screen
	_check(main.progress.fishbones >= 180 and main.progress.wins == 1, "no payout: %d" % main.progress.fishbones)
	var before: int = main.progress.fishbones
	camp.cat_buttons.miso.pressed.emit()
	camp.skill_cards.wall.pressed.emit()  # buy
	camp.skill_cards.wall.pressed.emit()  # equip
	_check(main.progress.fishbones == before - Progress.SKILL_PRICE, "shop did not charge once")
	await _frames("loop_camp_after")

	# A new session reads what was saved and carries the new skill into the run.
	root.remove_child(main)
	main.queue_free()
	main = _main()
	_check(main.progress.wins == 1 and "wall" in main.progress.equipped.miso, "save was not restored")
	main.screen.start_button.pressed.emit()
	_check(main.screen.run.party[0].abilities.any(func(a): return a.id == "wall"), "bought skill not carried")
	# Leaving asks twice, pays nothing and returns to camp.
	var paid: int = main.progress.fishbones
	main.screen.restart_button.pressed.emit()
	main.screen.restart_button.pressed.emit()
	await _frames()
	_check(main.screen.get("cat_buttons") != null and main.progress.fishbones == paid, "leaving did not return to camp")

	DirAccess.remove_absolute(SAVE)
	_check(errors.count == 0, "%d script errors" % errors.count)
	print("loop: %s" % ("ok" if _failures.is_empty() else ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)
