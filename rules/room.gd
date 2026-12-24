# End of a room: reward, recovery and revival (src/engine/room.ts).
extends RefCounted

const Data := preload("res://rules/data.gd")
const State := preload("res://rules/state.gd")
const Boons := preload("res://rules/boons.gd")


# Ends the room when a side has fallen. Returns true when the room is over.
static func settle(run: Dictionary) -> bool:
	if State.living(run.party).is_empty():
		run.status = "defeat"
		run.log.append("Your expedition has fallen. Banked treasures remain.")
		return true
	if not State.living(run.enemies).is_empty():
		return false
	var fishbones: int = Data.ROOM_FISHBONES[run.room]
	var boss: bool = run.room == Data.ROOMS.size() - 1
	run.fishbones += fishbones
	if run.get("node", "") == "elite" and not boss:
		run.fishbones += Data.ELITE_FISHBONES
		run.kept_fishbones += Data.ELITE_FISHBONES
	run.status = "victory" if boss else "reward"
	run.log.append("Room rewards: +%d Fishbones. Spoils are banked when the boss is defeated." % fishbones)
	for c in run.party:
		if boss:
			c.hp = c.max_hp
			State.clear_effects(c)
			c.cooldowns = {}
			run.log.append("%s fully recovers after expedition victory (%d/%d HP)." % [c.name, c.hp, c.max_hp])
		elif c.hp <= 0:
			c.hp = maxi(1, ceili(c.max_hp * Data.FIGHT_RAISE / 100.0))
			State.clear_effects(c)
			if run.get("taunt_id", "") == c.id:
				run.erase("taunt_id")
			run.log.append("%s resurrects at 25%% HP (%d/%d); no additional room recovery." % [c.name, c.hp, c.max_hp])
		else:
			var healed := mini(maxi(Data.ROOM_HEAL_FLAT, ceili(c.max_hp * Data.ROOM_HEAL_PERCENT / 100.0)), c.max_hp - c.hp)
			c.hp += healed
			run.log.append("%s recovers %d HP (%d/%d)." % [c.name, healed, c.hp, c.max_hp])
	if boss:
		run.erase("taunt_id")
	if not boss and run.use_boons:
		run.boon_offer = Boons.roll(run)
		if not run.boon_offer.is_empty():
			run.status = "boon"
	var fallen_boss := "The Hollow King"
	for e in run.enemies:
		if Data.ENEMY_TRAITS.get(e.name, {}).get("boss", false):
			fallen_boss = e.name
			break
	run.log.append("%s is defeated!" % fallen_boss if boss else "Room cleared. Choose your next descent.")
	return true
