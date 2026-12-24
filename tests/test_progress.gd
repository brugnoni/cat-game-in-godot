extends "res://tests/case.gd"

const Progress := preload("res://rules/progress.gd")

const PATH := "user://test_progress.json"


func test_payout_by_result() -> void:
	var run := {"status": "victory", "room": 2, "fishbones": 190, "kept_fishbones": 10}
	eq(Progress.payout(run), 190)
	run.status = "defeat"
	eq(Progress.payout(run), 35)  # 25% of 40 + 60, plus the Elite drop
	run.status = "combat"
	eq(Progress.payout(run), 0)


func test_buy_equip_and_reload() -> void:
	var p := Progress.fresh()
	ok(not Progress.buy(p, "miso", "wall"), "bought without Fishbones")
	p.fishbones = 130
	ok(not Progress.buy(p, "miso", "strike"), "bought the basic skill")
	ok(Progress.buy(p, "miso", "wall"))
	eq(p.fishbones, 10)
	ok(Progress.equip(p, "miso", "wall"))
	eq(p.equipped.miso, ["taunt", "wall"])
	Progress.save(p, PATH)
	eq(Progress.read(PATH), p)


func test_a_broken_save_is_set_aside() -> void:
	FileAccess.open(PATH, FileAccess.WRITE).store_string('{"fishbones": -5, "party": ["miso", "miso", "nobody"], "equipped": {"miso": ["wall", "bash"]}}')
	var p := Progress.read(PATH)
	eq([p.fishbones, p.party, p.equipped.miso], [0, ["miso"], ["guard", "taunt"]])
	FileAccess.open(PATH, FileAccess.WRITE).store_string("not json")
	eq(Progress.read(PATH), Progress.fresh())
	ok(FileAccess.file_exists(PATH + ".bad"), "broken save was not kept")
	DirAccess.remove_absolute(PATH + ".bad")
