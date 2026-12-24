# Runs every tests/test_*.gd: godot --headless --path . -s tests/run.gd
extends SceneTree


func _init() -> void:
	var failures := 0
	var total := 0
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
	print("%d tests, %d failures" % [total, failures])
	quit(1 if failures or total == 0 else 0)
