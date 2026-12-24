# What survives between runs: Fishbones, bought skills, loadouts (src/engine/save.ts).
extends RefCounted

const Data := preload("res://rules/data.gd")

const SKILL_PRICE := 120
const PARTY_SIZE := 3


static func fresh() -> Dictionary:
	var owned := {}
	var equipped := {}
	for id in Data.CATS:
		owned[id] = Data.CATS[id].free.duplicate()
		equipped[id] = Data.CATS[id].free.duplicate()
	return {"fishbones": 0, "wins": 0, "party": ["miso", "pip", "clover"], "owned": owned, "equipped": equipped}


# Victory pays everything; defeat a quarter of the cleared rooms plus Elite drops.
static func payout(run: Dictionary) -> int:
	if run.status == "victory":
		return run.fishbones
	if run.status != "defeat":
		return 0
	var cleared := 0
	for room in run.room:
		cleared += Data.ROOM_FISHBONES[room]
	return floori(cleared * Data.DEFEAT_FISHBONES_PCT / 100.0) + run.kept_fishbones


static func claim(progress: Dictionary, run: Dictionary) -> void:
	progress.fishbones += payout(run)
	if run.status == "victory":
		progress.wins += 1


static func buy(progress: Dictionary, cat: String, skill: String) -> bool:
	if skill in progress.owned[cat] or progress.fishbones < SKILL_PRICE \
			or not Data.CATS[cat].abilities.slice(1).any(func(a): return a.id == skill):
		return false
	progress.fishbones -= SKILL_PRICE
	progress.owned[cat].append(skill)
	return true


# Two skills besides the basic one; a new one replaces the oldest.
static func equip(progress: Dictionary, cat: String, skill: String) -> bool:
	if skill not in progress.owned[cat] or skill in progress.equipped[cat]:
		return false
	progress.equipped[cat].pop_front()
	progress.equipped[cat].append(skill)
	return true


static func save(progress: Dictionary, path: String) -> void:
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		push_warning("Could not save: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify(progress))
	file.close()
	DirAccess.rename_absolute(path + ".tmp", path)


# The file is outside the game, so every field is checked. A broken one is set aside, not lost.
static func read(path: String) -> Dictionary:
	var progress := fresh()
	if not FileAccess.file_exists(path):
		return progress
	var json := JSON.new()  # parse() reports a bad file without logging an engine error
	var saved: Variant = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
	if not saved is Dictionary:
		DirAccess.rename_absolute(path, path + ".bad")
		return progress
	for key in ["fishbones", "wins"]:
		if saved.get(key) is float:
			progress[key] = maxi(0, int(saved[key]))
	for id in Data.CATS:
		var skills: Array = Data.CATS[id].abilities.slice(1).map(func(a): return a.id)
		for skill in _list(saved, "owned", id):
			if skill in skills and skill not in progress.owned[id]:
				progress.owned[id].append(skill)
		var pair: Array = _list(saved, "equipped", id)
		if pair.size() == 2 and pair[0] != pair[1] and pair.all(func(s): return s in progress.owned[id]):
			progress.equipped[id] = pair
	if saved.get("party") is Array:
		var party: Array = []
		for id in saved.party:
			if Data.CATS.has(id) and id not in party and party.size() < PARTY_SIZE:
				party.append(id)
		progress.party = party
	return progress


static func _list(saved: Dictionary, key: String, id: String) -> Array:
	var group: Variant = saved.get(key)
	return group[id] if group is Dictionary and group.get(id) is Array else []
