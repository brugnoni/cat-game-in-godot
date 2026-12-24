# The camp between runs: choose three cats, buy and equip their skills, set out.
extends Node3D

signal changed
signal embark

const Data := preload("res://rules/data.gd")
const Progress := preload("res://rules/progress.gd")
const AbilityText := preload("res://rules/ability_text.gd")
const Actor := preload("res://scenes/actor.gd")
const Room := preload("res://scenes/dungeon_room.gd")

var progress := {}
var shown := "miso"  # cat whose sheet is open

var cat_buttons := {}  # cat id -> Button
var skill_cards := {}  # ability id -> Button
var join_button := Button.new()
var start_button := Button.new()

var _actors := {}
var _title := Label.new()
var _info := Label.new()
var _cards := GridContainer.new()


func _ready() -> void:
	var room := Room.new()
	add_child(room)
	room.dress(-1)
	var camera := Camera3D.new()
	add_child(camera)
	camera.fov = 45.0
	camera.position = Vector3(0, 3.6, 10.5)
	camera.look_at(Vector3(0, -1.0, 0))
	var i := 0
	for id: String in Data.CATS:
		var actor := Actor.new()
		actor.position = Vector3((i - 2) * 2.1, 0, 0)
		add_child(actor)
		actor.setup_cat(id)
		_actors[id] = actor
		i += 1
	_build_ui()
	refresh()


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var ui := Control.new()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title.position = Vector2(16, 12)
	_title.add_theme_font_size_override("font_size", 22)
	ui.add_child(_title)

	var bottom := VBoxContainer.new()
	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	for id: String in Data.CATS:
		var button := _button(tabs, func(): show_cat(id))
		button.custom_minimum_size = Vector2(190, 36)
		button.toggle_mode = true
		cat_buttons[id] = button
	bottom.add_child(tabs)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom.add_child(_info)
	_cards.columns = 4
	_cards.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bottom.add_child(_cards)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(join_button)
	join_button.pressed.connect(toggle_member)
	row.add_child(start_button)
	start_button.pressed.connect(func(): embark.emit())
	for button in [join_button, start_button]:
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(260, 40)
	bottom.add_child(row)
	var panel := PanelContainer.new()
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.07, 0.07, 0.12, 0.92)
	back.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", back)
	panel.add_child(bottom)
	ui.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN


func _button(parent: Node, pressed: Callable) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(pressed)
	parent.add_child(button)
	return button


func show_cat(id: String) -> void:
	shown = id
	refresh()


func toggle_member() -> void:
	if shown in progress.party:
		progress.party.erase(shown)
	elif progress.party.size() < Progress.PARTY_SIZE:
		progress.party.append(shown)
	changed.emit()
	refresh()


func use_skill(id: String) -> void:
	if Progress.buy(progress, shown, id) or Progress.equip(progress, shown, id):
		changed.emit()
		refresh()


func refresh() -> void:
	_title.text = "The Burrow     Fishbones %d     Expeditions won %d" % [progress.fishbones, progress.wins]
	for id: String in Data.CATS:
		var member: bool = id in progress.party
		cat_buttons[id].text = "%s%s" % [Data.CATS[id].name, "  (in party)" if member else ""]
		cat_buttons[id].button_pressed = id == shown
		_actors[id].set_outline(Color("ffd23a") if id == shown else Color.TRANSPARENT)
		# Party members step forward.
		_actors[id].position.z = 1.2 if member else 0.0
	var cat: Dictionary = Data.CATS[shown]
	_info.text = "%s the %s     HP %d     Initiative %d     Skills carried: the basic one and two more" % [cat.name, cat.role, cat.hp, cat.initiative]

	for child in _cards.get_children():
		_cards.remove_child(child)
		child.queue_free()
	skill_cards.clear()
	for i in cat.abilities.size():
		var ability: Dictionary = cat.abilities[i]
		var state := "Always carried"
		var usable := false
		if i > 0:
			if ability.id in progress.equipped[shown]:
				state = "Equipped"
			elif ability.id in progress.owned[shown]:
				state = "Click to equip"
				usable = true
			else:
				state = "Click to buy: %d Fishbones" % Progress.SKILL_PRICE
				usable = progress.fishbones >= Progress.SKILL_PRICE
		var card := _button(_cards, use_skill.bind(ability.id))
		card.text = "%s  (%d energy)\n%s\n%s" % [ability.name, ability.cost, AbilityText.describe(ability, ability.power), state]
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.add_theme_font_size_override("font_size", 12)
		card.custom_minimum_size = Vector2(300, 108)
		card.disabled = not usable
		card.add_theme_color_override("font_disabled_color", Color("ffe070") if state in ["Equipped", "Always carried"] else Color("9090a0"))
		skill_cards[ability.id] = card

	join_button.text = "Leave at camp" if shown in progress.party else "Add to party"
	join_button.disabled = shown not in progress.party and progress.party.size() >= Progress.PARTY_SIZE
	start_button.disabled = progress.party.size() != Progress.PARTY_SIZE
	start_button.text = "Set out: The Catacombs" if not start_button.disabled else "Choose three cats (%d/3)" % progress.party.size()
