# Runs every tests/test_*.gd: godot --headless --path . -s tests/run.gd
extends SceneTree


# A script error does not stop Godot, so count them: otherwise a crashed test would pass.
class Errors extends Logger:
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String,
			_editor_notify: bool, _error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		count += 1


func _init() -> void:
	var failures := 0
	var total := 0
	var errors := Errors.new()
	OS.add_logger(errors)
	for file in DirAccess.get_files_at("res://tests"):
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		var script: GDScript = load("res://tests/" + file)
		if not script.can_instantiate():
			printerr("FAIL %s does not compile" % file)
			failures += 1
			continue
		var suite: RefCounted = script.new()
		for method in suite.get_method_list():
			if method.name.begins_with("test_"):
				total += 1
				var before: int = suite.failures.size()
				suite.call(method.name)
				for message in suite.failures.slice(before):
					printerr("FAIL %s %s: %s" % [file, method.name, message])
		failures += suite.failures.size()
	failures += errors.count
	print("%d tests, %d failures" % [total, failures])
	quit(1 if failures or total == 0 else 0)
