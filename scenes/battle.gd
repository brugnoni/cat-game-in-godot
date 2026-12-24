# The playable expedition: 3D room, combatants and the interface over the rules in rules/.
extends Node3D

signal finished(run: Dictionary)  # once, when the run is won or lost
signal left  # back to camp

const Game := preload("res://rules/game.gd")
const Data := preload("res://rules/data.gd")
const State := preload("res://rules/state.gd")
const Abilities := preload("res://rules/abilities.gd")
const EnemyAI := preload("res://rules/enemy_ai.gd")
const Actor := preload("res://scenes/actor.gd")
const AbilityText := preload("res://rules/ability_text.gd")
const Room := preload("res://scenes/dungeon_room.gd")
const Boons := preload("res://rules/boons.gd")
const Progress := preload("res://rules/progress.gd")

const VALID := Color("ffd23a")
const INVALID := Color("ff3b30")

var run := {}
var party_ids: Array = ["miso", "pip", "clover"]
var skills := {}  # cat id -> its two equipped skills
var step_seconds := 0.45  # pause between replayed events; tests set 0
var busy := false
var pending := ""  # skill waiting for a target
var hovered := ""  # unit under the mouse
var previewed := ""  # skill button under the mouse

var actors := {}  # unit id -> Actor
var plates := {}  # unit id -> Button floating over it
var skill_buttons := {}  # ability id -> Button
var end_button: Button
var restart_button: Button
var choice_buttons: Array[Button] = []

var _camera := Camera3D.new()
var _stage := Node3D.new()
var _ui := Control.new()
var _title := Label.new()
var _prompt := Label.new()
var _hint := Label.new()
var _skills := HBoxContainer.new()
var _log := RichTextLabel.new()
var _overlay := PanelContainer.new()
var _overlay_text := Label.new()
var _choices := VBoxContainer.new()
var _room: Room


func _ready() -> void:
	_room = Room.new()
	add_child(_room)
	add_child(_stage)
	add_child(_camera)
	_camera.fov = 50.0
	_camera.position = Vector3(2.6, 4.8, 8.8)
	_camera.look_at(Vector3(0.2, -0.45, -0.3))
	_build_ui()
	start(randi())


func start(run_seed: int) -> void:
	run = Game.create_run(party_ids, run_seed, {"crit": true, "boons": true, "map": true, "skills": skills})
	pending = ""
	hovered = ""
	previewed = ""
	_populate()
	refresh()


func _populate() -> void:
	for child in _stage.get_children() + plates.values():
		child.queue_free()
	actors.clear()
	plates.clear()
	_room.dress(run.room)
	for i in run.party.size():
		var cat: Dictionary = run.party[i]
		_add_actor(cat.id, Vector3((i - 1) * 2.0, 0, 2.2), PI).setup_cat(cat.id)
	# No foes are shown until the room is entered.
	for i in (0 if run.status in ["map", "campfire"] else run.enemies.size()):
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
	plate.mouse_entered.connect(hover.bind(id))
	plate.mouse_exited.connect(hover.bind(""))
	_ui.add_child(plate)
	_ui.move_child(plate, 0)  # under the panels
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
	if event is InputEventMouseMotion:
		hover(actor_at(event.position))
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pick_target(actor_at(event.position))
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT):
		pending = ""
		refresh()


# ---- input ----

# The unit whose body covers that screen point, or "". The nearest one wins.
func actor_at(point: Vector2) -> String:
	var found := ""
	var nearest := INF
	for id in actors:
		var actor: Actor = actors[id]
		var feet := _camera.unproject_position(actor.global_position)
		var head := _camera.unproject_position(actor.global_position + Vector3(0, actor.height, 0))
		var half := (feet.y - head.y) * 0.3
		var distance := _camera.global_position.distance_to(actor.global_position)
		if Rect2(head.x - half, head.y, half * 2, feet.y - head.y).has_point(point) and distance < nearest:
			nearest = distance
			found = id
	return found


func hover(id: String) -> void:
	if id != hovered:
		hovered = id
		_draw_outlines()


func preview(ability_id: String) -> void:
	previewed = ability_id
	_draw_outlines()


# Yellow on everyone the choice would reach, red on a target that is not allowed.
func _draw_outlines() -> void:
	var colors := {}
	var hint := ""
	var actor := State.current_unit(run)
	if not busy and run.status == "combat" and not actor.is_empty() and State.is_cat(run, actor):
		var group := State.find(actor.abilities, previewed)
		if pending and hovered:
			var ability := State.find(actor.abilities, pending)
			var target := State.find(State.units(run), hovered)
			var why := Abilities.target_unavailable_reason(run, ability, hovered)
			hint = "%s: %s" % [target.name, why] if why else "Target: " + target.name
			if why:
				colors[hovered] = INVALID
			else:
				colors[hovered] = VALID
				for unit in Abilities.reach(run, ability, hovered):
					colors[unit.id] = VALID
		# Skills without a target show who they reach while the mouse is on their button.
		elif group and group.target in ["self", "all-allies", "all-enemies"] and Abilities.unavailable_reason(run, group) == "":
			for unit in Abilities.reach(run, group, actor.id):
				colors[unit.id] = VALID
	for id in actors:
		actors[id].set_outline(colors.get(id, Color.TRANSPARENT))
	_hint.text = hint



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


# Every step of the run goes through here.
func _advance(next: Dictionary) -> void:
	var before: String = run.status
	run = next
	pending = ""
	if before != "combat" and run.status in ["map", "campfire", "combat"]:
		_populate()
	if before != run.status and run.status in ["victory", "defeat"]:
		finished.emit(run)
	_replay(run.events if before == "combat" or run.status == "combat" else [])


func _leave() -> void:
	if run.status in ["victory", "defeat"] or restart_button.text == "Sure? No pay":
		left.emit()
		# Standalone, with nothing listening, a new run starts instead.
		if left.get_connections().is_empty():
			restart_button.text = "Leave"
			start(randi())
	else:
		restart_button.text = "Sure? No pay"


func _apply(next: Dictionary) -> void:
	if is_same(next, run):
		return
	var actor := State.current_unit(run)
	if next.events.any(func(e): return not e.has("actor_id") and e.type != "ready"):
		actors[actor.id].attack()
	_advance(next)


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
		if not actors.has(unit.id):
			continue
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
			button.text = "%s\n%d energy  -  %s\n%s%s" % [ability.name, ability.cost, AbilityText.target_label(ability),
				AbilityText.describe(ability, Abilities.power(run, actor, ability)), "\n" + why if why else ""]
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.add_theme_font_size_override("font_size", 13)
			button.disabled = busy or why != ""
			button.toggle_mode = true
			button.button_pressed = pending == ability.id
			button.custom_minimum_size = Vector2(270, 112)
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(pick_skill.bind(ability.id))
			button.mouse_entered.connect(preview.bind(ability.id))
			button.mouse_exited.connect(preview.bind(""))
			_skills.add_child(button)
			skill_buttons[ability.id] = button

	_draw_outlines()
	_overlay.visible = settled and run.status != "combat"
	if _overlay.visible:
		_draw_choices()


# The screens between fights: path, campfire, Boon, reward and the end.
func _draw_choices() -> void:
	for button in choice_buttons:
		_choices.remove_child(button)
		button.queue_free()
	choice_buttons.clear()
	var team := "   ".join(run.party.map(func(c): return "%s %d/%d" % [c.name, c.hp, c.max_hp]))
	match run.status:
		"map":
			_overlay_text.text = "Room %d: choose a path\n%s" % [run.room + 1, team]
			_choice("Elite fight: a stronger foe, +%d Fishbones" % Data.ELITE_FISHBONES, func(): _advance(Game.choose_node(run, 0)))
			_choice("Campfire first, then a normal fight", func(): _advance(Game.choose_node(run, 1)))
		"campfire":
			_overlay_text.text = "Campfire\n%s" % team
			_choice("Rest: heal %d%%, fallen cats rise at %d%%" % [Data.REST_HEAL, Data.REST_RAISE], func(): _advance(Game.rest(run)))
			_choice("Study: choose a Boon instead", func(): _advance(Game.study(run)))
		"boon":
			_overlay_text.text = "Choose a Boon"
			for name: String in run.boon_offer:
				var boon: Dictionary = Boons.BOONS[name]
				_choice("%s  (%s, %s)\n%s" % [name, Data.CATS[boon.companion].name, boon.rarity, boon.text],
					func(): _advance(Game.pick_boon(run, name)))
		"reward":
			_overlay_text.text = "Room cleared\n%s" % team
			_choice("Continue", func(): _advance(Game.next_room(run)))
		"victory", "defeat":
			_overlay_text.text = "%s\n+%d Fishbones" % ["Victory! The Hollow King is defeated" if run.status == "victory" else "Your expedition has fallen", Progress.payout(run)]
			_choice("Return to camp", _leave)


func _choice(text: String, pressed: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(420, 44)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(pressed)
	_choices.add_child(button)
	choice_buttons.append(button)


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
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_color_override("font_color", VALID)
	bottom.add_child(_hint)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_skills)
	end_button = Button.new()
	end_button.text = "End turn"
	end_button.focus_mode = Control.FOCUS_NONE
	end_button.pressed.connect(end_turn)
	row.add_child(end_button)
	restart_button = Button.new()
	restart_button.text = "Leave"
	restart_button.focus_mode = Control.FOCUS_NONE
	restart_button.pressed.connect(func(): if not busy: _leave())
	row.add_child(restart_button)
	bottom.add_child(row)
	_ui.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 10)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN

	var box := VBoxContainer.new()
	_overlay_text.add_theme_font_size_override("font_size", 22)
	_overlay_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_overlay_text)
	box.add_child(_choices)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.07, 0.07, 0.12, 0.96)
	back.set_content_margin_all(18)
	back.set_corner_radius_all(10)
	_overlay.add_theme_stylebox_override("panel", back)
	_overlay.add_child(box)
	# A full screen centre container keeps the panel centred whatever its text.
	var centre := CenterContainer.new()
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.add_child(_overlay)
	_ui.add_child(centre)
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
