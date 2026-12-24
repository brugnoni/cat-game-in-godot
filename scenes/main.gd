# The whole loop: camp, expedition, payout, camp.
extends Node

const Progress := preload("res://rules/progress.gd")
const Camp := preload("res://scenes/camp.gd")
const Battle := preload("res://scenes/battle.tscn")

var save_path := "user://save.json"  # tests point this elsewhere
var progress := {}
var screen: Node


func _ready() -> void:
	progress = Progress.read(save_path)
	show_camp()


func _swap(next: Node) -> void:
	if screen:
		remove_child(screen)
		screen.queue_free()
	screen = next
	add_child(next)


func show_camp() -> void:
	var camp := Camp.new()
	camp.progress = progress
	camp.changed.connect(_save)
	camp.embark.connect(_embark)
	_swap(camp)


func _embark() -> void:
	var battle := Battle.instantiate()
	battle.party_ids = progress.party.duplicate()
	battle.skills = progress.equipped.duplicate(true)
	battle.finished.connect(func(run):
		Progress.claim(progress, run)
		_save())
	battle.left.connect(show_camp)
	_swap(battle)


func _save() -> void:
	Progress.save(progress, save_path)
