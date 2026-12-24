# Skill upgrades picked during a run (src/engine/boons.ts).
extends RefCounted

const Rng := preload("res://rules/rng.gd")

# Order matters: the whole table is shuffled before filtering.
const BOONS := {
	"Warm coals": {"companion": "ember", "skill": "strike", "rarity": "common", "text": "Cinder jab deals 2 more damage.", "change": {"power": 2}},
	"Fanned flame": {"companion": "ember", "skill": "strike", "rarity": "epic", "text": "Cinder jab deals 3 more damage and heals 30% of it.", "change": {"power": 3, "lifesteal": 30}},
	"Heavy paw": {"companion": "ember", "skill": "slam", "rarity": "common", "text": "Flame paw deals 5 more damage.", "change": {"power": 5}},
	"Hungry flame": {"companion": "ember", "skill": "slam", "rarity": "rare", "text": "Flame paw heals 25% more of the damage it deals.", "change": {"lifesteal": 25}},
	"Wide embers": {"companion": "ember", "skill": "cleave", "rarity": "common", "text": "Sweeping embers deals 3 more damage to every foe.", "change": {"power": 3}},
	"Banked fire": {"companion": "ember", "skill": "cleave", "rarity": "epic", "text": "Sweeping embers costs 1 less energy and has no cooldown.", "change": {"cheaper": true, "no_cooldown": true}},
	"Deep burn": {"companion": "ember", "skill": "scorch", "rarity": "rare", "text": "Scorch burns for 4 more damage each turn.", "change": {"power": 4}},
	"Rolling thunder": {"companion": "ember", "skill": "roar", "rarity": "rare", "text": "War roar weakens enemies by 2 more and has no cooldown.", "change": {"power": 2, "no_cooldown": true}},
	"Sharpened claws": {"companion": "miso", "skill": "strike", "rarity": "common", "text": "Valiant slash deals 2 more damage.", "change": {"power": 2}},
	"Dense coat": {"companion": "miso", "skill": "guard", "rarity": "common", "text": "Nine lives gives 4 more shield.", "change": {"power": 4}},
	"Ninth life": {"companion": "miso", "skill": "guard", "rarity": "epic", "text": "Nine lives gives 5 more shield and can be used once more each turn.", "change": {"power": 5, "turn_limit": 3}},
	"Loud purr": {"companion": "miso", "skill": "taunt", "rarity": "rare", "text": "Stand behind me gives 4 more shield.", "change": {"power": 4}},
	"Unmoved": {"companion": "miso", "skill": "taunt", "rarity": "epic", "text": "Stand behind me costs 1 less energy and gives 3 more shield.", "change": {"cheaper": true, "power": 3}},
	"Tower shield": {"companion": "miso", "skill": "wall", "rarity": "common", "text": "Shield wall gives 3 more shield to every cat.", "change": {"power": 3}},
	"Spiked fur": {"companion": "miso", "skill": "counter", "rarity": "rare", "text": "Counter stance hits back for 4 more damage.", "change": {"power": 4}},
	"Heavy bash": {"companion": "miso", "skill": "bash", "rarity": "rare", "text": "Shield bash deals 5 more damage.", "change": {"power": 5}},
	"Bright bolt": {"companion": "luna", "skill": "strike", "rarity": "common", "text": "Moon bolt deals 2 more damage.", "change": {"power": 2}},
	"Silver glint": {"companion": "luna", "skill": "strike", "rarity": "epic", "text": "Moon bolt deals 3 more damage and heals 25% of it.", "change": {"power": 3, "lifesteal": 25}},
	"Gentle glow": {"companion": "luna", "skill": "fury", "rarity": "common", "text": "Moon blessing gives 1 more damage.", "change": {"power": 1}},
	"Brimming moon": {"companion": "luna", "skill": "fury", "rarity": "epic", "text": "Moon blessing gives 2 more damage and costs 1 less energy.", "change": {"power": 2, "cheaper": true}},
	"Folded light": {"companion": "luna", "skill": "mirage", "rarity": "rare", "text": "Mirage costs 1 less energy.", "change": {"cheaper": true}},
	"Overflowing well": {"companion": "luna", "skill": "surge", "rarity": "rare", "text": "Moonwell gives 1 more energy.", "change": {"power": 1}},
	"Tidal pull": {"companion": "luna", "skill": "surge", "rarity": "epic", "text": "Moonwell can be used twice in a room.", "change": {"room_limit": 1}},
	"Waxing mark": {"companion": "luna", "skill": "mark", "rarity": "common", "text": "Lunar mark adds 1 more damage per hit.", "change": {"power": 1}},
	"Quick knives": {"companion": "pip", "skill": "strike", "rarity": "common", "text": "Claw strike deals 2 more damage.", "change": {"power": 2}},
	"Keen edge": {"companion": "pip", "skill": "strike", "rarity": "epic", "text": "Claw strike deals 3 more damage and heals 25% of it.", "change": {"power": 3, "lifesteal": 25}},
	"Long dagger": {"companion": "pip", "skill": "line", "rarity": "common", "text": "Dagger line deals 2 more damage.", "change": {"power": 2}},
	"Hungry blade": {"companion": "pip", "skill": "line", "rarity": "rare", "text": "Dagger line heals 20% more of the damage it deals.", "change": {"lifesteal": 20}},
	"Needle point": {"companion": "pip", "skill": "pierce", "rarity": "common", "text": "Needle strike deals 3 more damage.", "change": {"power": 3}},
	"Hollow needle": {"companion": "pip", "skill": "pierce", "rarity": "epic", "text": "Needle strike deals 4 more damage and costs 1 less energy.", "change": {"power": 4, "cheaper": true}},
	"Killing edge": {"companion": "pip", "skill": "finish", "rarity": "rare", "text": "Finisher deals 6 more damage.", "change": {"power": 6}},
	"Thick smoke": {"companion": "pip", "skill": "smoke", "rarity": "rare", "text": "Smoke bomb has no cooldown.", "change": {"no_cooldown": true}},
	"Sharper thorns": {"companion": "clover", "skill": "strike", "rarity": "common", "text": "Thorn swipe deals 2 more damage.", "change": {"power": 2}},
	"Warm purr": {"companion": "clover", "skill": "heal", "rarity": "common", "text": "Healing purr heals 3 more.", "change": {"power": 3}},
	"Brimming purr": {"companion": "clover", "skill": "heal", "rarity": "epic", "text": "Healing purr turns healing beyond full HP into a shield.", "change": {"overflow_shield": true}},
	"Wide circle": {"companion": "clover", "skill": "renewal", "rarity": "common", "text": "Circle of renewal heals 2 more to every ally.", "change": {"power": 2}},
	"Easy circle": {"companion": "clover", "skill": "renewal", "rarity": "rare", "text": "Circle of renewal costs 1 less energy.", "change": {"cheaper": true}},
	"Warm hearth": {"companion": "clover", "skill": "revive", "rarity": "rare", "text": "Return to the hearth revives at 20% more HP.", "change": {"power": 20}},
	"Deep bloom": {"companion": "clover", "skill": "bloom", "rarity": "rare", "text": "Thorn bloom deals 3 more damage.", "change": {"power": 3}},
	"Four-leaf charm": {"companion": "clover", "skill": "charm", "rarity": "epic", "text": "Clover charm gives 1 more damage and can be used once more each turn.", "change": {"power": 1, "turn_limit": 1}},
}


# Up to three Boons for skills the party carries and the run has not taken.
static func roll(run: Dictionary) -> Array:
	var order: Array = BOONS.keys()
	for i in range(order.size() - 1, 0, -1):
		var j := int(Rng.next(run, "boon_rng") * (i + 1))
		var held: String = order[i]
		order[i] = order[j]
		order[j] = held
	return order.filter(func(name): return fits(run, name)).slice(0, 3)


static func fits(run: Dictionary, name: String) -> bool:
	var boon: Dictionary = BOONS[name]
	return name not in run.boons and run.party.any(func(u):
		return u.id == boon.companion and u.abilities.any(func(a): return a.id == boon.skill))


static func apply(run: Dictionary, name: String) -> void:
	var boon: Dictionary = BOONS[name]
	for unit in run.party:
		if unit.id != boon.companion:
			continue
		for a in unit.abilities:
			if a.id != boon.skill:
				continue
			var change: Dictionary = boon.change
			if change.has("power"):
				a.power += int(change.power)
			if change.has("lifesteal"):
				a.lifesteal = a.get("lifesteal", 0) + int(change.lifesteal)
			if change.has("cheaper"):
				a.cost = maxi(1, a.cost - 1)
			if change.has("no_cooldown"):
				a.erase("cooldown_turns")
			if change.has("turn_limit"):
				a.turn_limit = a.get("turn_limit", int(change.turn_limit)) + 1
			if change.has("room_limit"):
				a.room_limit = a.get("room_limit", int(change.room_limit)) + 1
			if change.has("overflow_shield"):
				a.overflow_shield = true
