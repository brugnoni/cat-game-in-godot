# Plays whole runs by pressing the buttons of the real battle scene.
#   godot --headless --path . -s tests/play_battle.gd
# Without --headless, add `-- --shots=DIR` to save screenshots.
extends SceneTree

var _errors := 0
var _shots := ""
var _off_screen := 0
var _wrong_target := 0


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


func _shot(file: String) -> void:
	if _shots:
		for i in 40:
			await process_frame
		root.get_texture().get_image().save_png(_shots.path_join(file + ".png"))


# A button nobody can see is a button nobody can press.
func _check_on_screen(battle: Node) -> void:
	var screen := Rect2(Vector2.ZERO, root.get_visible_rect().size)
	var buttons: Array = battle.skill_buttons.values() + [battle.end_button, battle.restart_button]
	if battle.run.status != "combat":
		buttons.append_array(battle.choice_buttons)
	for button: Button in buttons:
		if not screen.encloses(button.get_global_rect()):
			_off_screen += 1


# Pointing at a body must find that unit and outline it: yellow if allowed, red if not.
func _check_pointing(battle: Node) -> void:
	for id in battle.actors:
		var actor: Node3D = battle.actors[id]
		var camera: Camera3D = root.get_camera_3d()
		var middle: Vector2 = camera.unproject_position(actor.global_position + Vector3(0, actor.height * 0.5, 0))
		if battle.actor_at(middle) != id:
			_wrong_target += 1
		var motion := InputEventMouseMotion.new()
		motion.position = middle
		battle._unhandled_input(motion)
		var expected: Color = battle.VALID if id.begins_with("e") else battle.INVALID
		if actor.outline != expected:
			_wrong_target += 1
	await _shot("2b_outline")
	# Clicking a body uses the pending skill on it.
	var target: Node3D = battle.actors["e1"]
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = root.get_camera_3d().unproject_position(target.global_position + Vector3(0, target.height * 0.5, 0))
	var before: Dictionary = battle.run
	battle._unhandled_input(click)
	if is_same(battle.run, before):
		_wrong_target += 1
	while battle.busy:
		await process_frame


func _play() -> void:
	var errors := Errors.new()
	OS.add_logger(errors)
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	root.add_child(battle)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var rooms := {}
	var ends := {}
	for game in 12:
		battle.start(game + 1)
		# Sturdy cats in most games, so every room is reached through the interface.
		if game % 4:
			for cat in battle.run.party:
				cat.hp = 600
				cat.max_hp = 600
		battle.choice_buttons[1].pressed.emit()  # path: Campfire
		battle.choice_buttons[0].pressed.emit()  # rest
		while battle.busy:
			await process_frame
		if game == 0:
			# The checks below need the first turn to be a cat's.
			await _shot("1_start")
			battle.pick_skill(battle.skill_buttons.keys()[0])
			await _check_pointing(battle)
			await _shot("2_targeting")
		# The first game keeps the real pauses, to cover the replay of events.
		battle.step_seconds = 0.05 if game == 0 else 0.0
		var presses := 0
		while not battle.run.status in ["victory", "defeat"] and presses < 600:
			presses += 1
			await process_frame
			await process_frame
			while battle.busy:
				await process_frame
			_check_on_screen(battle)
			rooms[battle.run.room] = true
			if battle.run.status in ["victory", "defeat"]:
				continue
			if battle.run.status != "combat":
				if game == 1:
					await _shot("3_%s_%d" % [battle.run.status, battle.run.room])
				battle.choice_buttons[rng.randi() % battle.choice_buttons.size()].pressed.emit()
				continue
			var usable: Array = battle.skill_buttons.values().filter(func(b): return not b.disabled)
			if usable.is_empty() or rng.randi() % 12 == 0:
				battle.end_button.pressed.emit()
				continue
			usable[rng.randi() % usable.size()].pressed.emit()
			if battle.pending:
				var targets: Array = battle.plates.values().filter(func(p): return not p.disabled)
				if targets.is_empty():
					battle.pick_skill(battle.pending)
				else:
					targets[rng.randi() % targets.size()].pressed.emit()
		ends[battle.run.status] = ends.get(battle.run.status, 0) + 1
		await process_frame
		_check_on_screen(battle)
		if game < 2:
			await _shot("5_end_%d" % game)
	var passed: bool = errors.count == 0 and _off_screen == 0 and _wrong_target == 0 and rooms.size() == 3 and ends.has("victory") and ends.has("defeat")
	print("rooms %s ends %s errors %d off-screen %d wrong-target %d" % [rooms.keys(), ends, errors.count, _off_screen, _wrong_target])
	quit(0 if passed else 1)
