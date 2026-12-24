# The playable fight: 3D room, combatants and the interface over the rules in rules/.
extends Node3D

const Game := preload("res://rules/game.gd")
const Data := preload("res://rules/data.gd")
const State := preload("res://rules/state.gd")
const Abilities := preload("res://rules/abilities.gd")
const EnemyAI := preload("res://rules/enemy_ai.gd")
const Actor := preload("res://scenes/actor.gd")
const Room := preload("res://scenes/dungeon_room.gd")

var run := {}
var party_ids: Array = ["miso", "pip", "clover"]
var step_seconds := 0.45  # pause between replayed events; tests set 0
var busy := false
var pending := ""  # skill waiting for a target

var actors := {}  # unit id -> Actor
var plates := {}  # unit id -> Button floating over it
var skill_buttons := {}  # ability id -> Button
var end_button: Button
var restart_button: Button
var overlay_button: Button

var _camera := Camera3D.new()
var _stage := Node3D.new()
var _ui := Control.new()
var _title := Label.new()
var _prompt := Label.new()
var _skills := HBoxContainer.new()
var _log := RichTextLabel.new()
var _overlay := PanelContainer.new()
var _overlay_text := Label.new()


func _ready() -> void:
	add_child(Room.new())
	add_child(_stage)
	add_child(_camera)
	_camera.fov = 50.0
	_camera.position = Vector3(2.6, 4.8, 8.8)
	_camera.look_at(Vector3(0.2, 0.0, -0.4))
	_build_ui()
	start(randi())


func start(run_seed: int) -> void:
	run = Game.create_run(party_ids, run_seed, {"crit": true})
	pending = ""
	_populate()
	refresh()


func _populate() -> void:
	for child in _stage.get_children() + plates.values():
		child.queue_free()
	actors.clear()
	plates.clear()
	for i in run.party.size():
		var cat: Dictionary = run.party[i]
		_add_actor(cat.id, Vector3((i - 1) * 2.0, 0, 2.2), PI).setup_cat(cat.id)
	for i in run.enemies.size():
		var enemy: Dictionary = run.enemies[i]
		_add_actor(enemy.id, Vector3((i - (run.enemies.size() - 1) / 2.0) * 2.6, 0, -2.4), 0.0).setup_enemy(enemy.name)


func _add_actor(id: String, at: Vector3, yaw: float) -> Actor:
	var actor := Actor.new()
	actor.position = at
	actor.rotation.y = yaw
	_stage.add_child(actor)
	actors[id] = actor
	var plate := Button.new()
	plate.focus_mode = Control.FOCUS_NONE
	plate.add_theme_font_size_override("font_size", 13)
	plate.pressed.connect(pick_target.bind(id))
	_ui.add_child(plate)
	plates[id] = plate
	return actor


func _process(_delta: float) -> void:
	for id in plates:
		var actor: Actor = actors[id]
		var at := _camera.unproject_position(actor.global_position + Vector3(0, actor.height, 0))
		var plate: Button = plates[id]
		# Cats stand near the camera, so their plates sit below their feet.
		if State.find(run.party, id):
			at = _camera.unproject_position(actor.global_position) + Vector2(0, plate.size.y + 6)
		plate.position = at - Vector2(plate.size.x / 2, plate.size.y)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT):
		pending = ""
		refresh()


# ---- input ----

func pick_skill(id: String) -> void:
	if busy:
		return
	var actor := State.current_unit(run)
	var ability := State.find(actor.abilities, id)
	if ability.target in ["self", "all-allies", "all-enemies"]:
		_apply(Game.act(run, id, actor.id))
	else:
		pending = "" if pending == id else id
		refresh()


func pick_target(id: String) -> void:
	if busy or pending == "":
		return
	var next := Game.act(run, pending, id)
	if not is_same(next, run):
		_apply(next)


func end_turn() -> void:
	if not busy:
		_apply(Game.end_turn(run))


func _overlay_pressed() -> void:
	if run.status == "reward":
		run = Game.next_room(run)
		_populate()
		refresh()
		_replay(run.events)
	else:
		start(randi())


func _apply(next: Dictionary) -> void:
	if is_same(next, run):
		return
	var actor := State.current_unit(run)
	if next.events.any(func(e): return not e.has("actor_id") and e.type != "ready"):
		actors[actor.id].attack()
	run = next
	pending = ""
	_replay(run.events)


# Plays what just happened, one event at a time, then redraws.
func _replay(events: Array) -> void:
	busy = true
	refresh(false)
	for event: Dictionary in events:
		if not actors.has(event.target_id):
			continue
		if event.has("lines") and actors.has(event.actor_id):
			actors[event.actor_id].attack()
		var target: Actor = actors[event.target_id]
		match event.type:
			"hit":
				target.hit()
				_float(target, "-%d%s" % [event.damage, "!" if event.get("crit", false) else ""], Color("ff6a5a"))
			"heal":
				_float(target, "+%d" % event.amount, Color("7be08a"))
			"avoid":
				_float(target, "MISS" if event.kind == "miss" else "EVADE", Color("c8c8d8"))
			_:
				continue
		if step_seconds > 0:
			await get_tree().create_timer(step_seconds).timeout
	busy = false
	refresh()


func _float(actor: Actor, text: String, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.modulate = color
	label.font_size = 96
	label.outline_size = 24
	label.pixel_size = 0.006
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position = actor.position + Vector3(0, actor.height, 0)
	add_child(label)
	var tween := create_tween()
	tween.tween_property(label, "position:y", label.position.y + 0.8, 0.9)
	tween.tween_callback(label.queue_free)


# ---- drawing ----

func refresh(settled := true) -> void:
	# Summoned or raised units keep their place; fallen ones lie down.
	for unit: Dictionary in State.units(run):
		actors[unit.id].set_down(unit.hp <= 0)
		_draw_plate(unit)
	var actor := State.current_unit(run)
	var order: Array = run.order.map(func(id): return State.find(State.units(run), id).name)
	if run.turn < order.size():
		order[run.turn] = "[%s]" % order[run.turn]
	_title.text = "Room %d/%d   Round %d   Fishbones %d\n%s" % [run.room + 1, Data.ROOMS.size(), run.round, run.fishbones, "  >  ".join(order)]
	_log.text = "\n".join(run.log.slice(-9))

	for child in _skills.get_children():
		_skills.remove_child(child)
		child.queue_free()
	skill_buttons.clear()
	var my_turn: bool = run.status == "combat" and not actor.is_empty() and State.is_cat(run, actor)
	_prompt.text = ""
	end_button.disabled = busy or not my_turn
	if my_turn:
		_prompt.text = "%s   Energy %d/%d" % [actor.name, actor.energy, Data.ENERGY_PER_TURN]
		if pending:
			_prompt.text += "   Choose a target (right click cancels)"
		for ability: Dictionary in actor.abilities:
			var why := Abilities.unavailable_reason(run, ability)
			var button := Button.new()
			button.text = "%s\n%d energy, power %d%s" % [ability.name, ability.cost, Abilities.power(run, actor, ability), "\n" + why if why else ""]
			button.disabled = busy or why != ""
			button.toggle_mode = true
			button.button_pressed = pending == ability.id
			button.custom_minimum_size = Vector2(170, 64)
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(pick_skill.bind(ability.id))
			_skills.add_child(button)
			skill_buttons[ability.id] = button

	var over: bool = settled and run.status != "combat"
	_overlay.visible = over
	if over:
		_overlay_text.text = {"reward": "Room cleared", "victory": "Victory! The Hollow King is defeated", "defeat": "Your expedition has fallen"}[run.status]
		overlay_button.text = "Next room" if run.status == "reward" else "Play again"


func _draw_plate(unit: Dictionary) -> void:
	var plate: Button = plates[unit.id]
	var lines: Array = ["%s  %d/%d" % [unit.name, unit.hp, unit.max_hp]]
	var status: Array = []
	for pair in [["guard", "Shield"], ["armor", "Armor"], ["fury", "Inspired"], ["curse", "Cursed"], ["burn_turns", "Burning"], ["reflect", "Reflect"], ["ward_turns", "Warded"]]:
		if unit[pair[0]] > 0:
			status.append("%s %d" % [pair[1], unit[pair[0]]])
	for pair in [["smoke", "Smoke"], ["marked", "Marked"]]:
		if unit.get(pair[0], false):
			status.append(pair[1])
	if status:
		lines.append(", ".join(status))
	var intent := EnemyAI.intent(run, unit) if not State.is_cat(run, unit) else {}
	if intent:
		var to: String = intent.get("target_id", intent.get("ally_id", intent.get("mirage_id", "")))
		var whom := State.find(State.units(run), to)
		lines.append("Next: %s%s" % [intent.label, " > " + whom.name if whom else ""])
	plate.text = "\n".join(lines)
	plate.size = Vector2.ZERO
	var valid := false
	if pending and not busy:
		var ability := State.find(State.current_unit(run).abilities, pending)
		valid = Abilities.target_unavailable_reason(run, ability, unit.id) == ""
	plate.disabled = not valid
	plate.add_theme_color_override("font_disabled_color", Color("ffffff") if unit.hp > 0 else Color("707080"))
	plate.modulate = Color("ffe070") if valid else Color.WHITE


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(_ui)
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_title.position = Vector2(16, 12)
	_ui.add_child(_title)

	var log_panel := PanelContainer.new()
	log_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_panel.modulate.a = 0.85
	_log.custom_minimum_size = Vector2(330, 200)
	_log.scroll_following = true
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log.add_theme_font_size_override("normal_font_size", 12)
	log_panel.add_child(_log)
	_ui.add_child(log_panel)
	log_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	log_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN

	var bottom := VBoxContainer.new()
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom.add_child(_prompt)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_skills)
	end_button = Button.new()
	end_button.text = "End turn"
	end_button.focus_mode = Control.FOCUS_NONE
	end_button.pressed.connect(end_turn)
	row.add_child(end_button)
	restart_button = Button.new()
	restart_button.text = "Restart"
	restart_button.focus_mode = Control.FOCUS_NONE
	restart_button.pressed.connect(func(): if not busy: start(randi()))
	row.add_child(restart_button)
	bottom.add_child(row)
	_ui.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 10)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN

	var box := VBoxContainer.new()
	_overlay_text.add_theme_font_size_override("font_size", 28)
	box.add_child(_overlay_text)
	overlay_button = Button.new()
	overlay_button.pressed.connect(_overlay_pressed)
	box.add_child(overlay_button)
	_overlay.add_child(box)
	# A full screen centre container keeps the panel centred whatever its text.
	var centre := CenterContainer.new()
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.add_child(_overlay)
	_ui.add_child(centre)
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
