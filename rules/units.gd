# Builds cats and enemies (src/engine/units.ts).
extends RefCounted

const Data := preload("res://rules/data.gd")


static func _unit(id: String, unit_name: String, hp: int, initiative: int, abilities: Array, color: String) -> Dictionary:
	return {
		"id": id, "name": unit_name, "hp": hp, "max_hp": hp, "initiative": initiative,
		"abilities": abilities, "color": color,
		"guard": 0, "guard_turns": 0, "fury": 0, "fury_turns": 0, "curse": 0, "curse_turns": 0,
		"armor": 0, "reflect": 0, "reflect_turns": 0, "burn": 0, "burn_turns": 0,
		"ward_turns": 0, "energy": 0, "bonus_energy": 0, "cooldowns": {},
	}


# The basic attack and the two equipped skills (the free pair by default).
static func cat(id: String, equipped: Array = []) -> Dictionary:
	var c: Dictionary = Data.CATS[id]
	var pair: Array = c.free if equipped.is_empty() else equipped
	var carried: Array = []
	for i in c.abilities.size():
		if i == 0 or c.abilities[i].id in pair:
			carried.append(c.abilities[i].duplicate(true))
	return _unit(id, c.name, c.hp, c.initiative, carried, c.color)


static func room_enemies(room: int, elite := false) -> Array:
	var team: Array = []
	var specs: Array = Data.ROOMS[mini(room, Data.ROOMS.size() - 1)].duplicate()
	if elite and Data.ELITE.has(room):
		specs[Data.ELITE[room][0]] = Data.ELITE[room][1]
	for i in specs.size():
		var spec: Array = specs[i]
		var attack := {"id": "strike", "name": "Attack", "cost": 1, "power": spec[3], "target": "enemy"}
		var foe := _unit("e%d" % i, spec[0], spec[1], spec[2], [attack], "#b282b8")
		var traits: Dictionary = Data.ENEMY_TRAITS.get(spec[0], {})
		foe.armor = traits.get("armor", 0)
		if traits.has("opening_guard"):
			foe.guard = traits.opening_guard
			foe.guard_turns = 2
		team.append(foe)
	return team
