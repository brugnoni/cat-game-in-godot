# Base for test files.
extends RefCounted

var failures: Array = []


func eq(actual: Variant, expected: Variant, what := "") -> void:
	if typeof(actual) != typeof(expected) or actual != expected:
		failures.append("%s expected %s, got %s" % [what, expected, actual])


func ok(condition: bool, what := "") -> void:
	eq(condition, true, what)
