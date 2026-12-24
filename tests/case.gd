# Base for test files. A script error does not stop Godot, so eq() is the only way to pass or fail.
extends RefCounted

var failures: Array = []


func eq(actual: Variant, expected: Variant, what := "") -> void:
	if typeof(actual) != typeof(expected) or actual != expected:
		failures.append("%s expected %s, got %s" % [what, expected, actual])


func ok(condition: bool, what := "") -> void:
	eq(condition, true, what)
