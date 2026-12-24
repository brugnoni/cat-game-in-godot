# Combat data ported from catacomb-cats2 src/engine/data.ts, progression.ts and expeditions.ts.
extends RefCounted

const CRIT_MULTIPLIER := 1.5
const BASE_CRIT_CHANCE := 10
const MISS_CHANCE := 5
const GUARD_TURNS := 3
const ENERGY_PER_TURN := 3
const ROOM_HEAL_FLAT := 4
const ROOM_HEAL_PERCENT := 15
const FIGHT_RAISE := 25
const BASH_SHIELD := 4
const BLOOM_HEAL := 4
const LUNAR_MARK := 3
const LINE_FALLOFF := [1.0, 0.5, 0.35]
const RAISE_HP := 12
const RAISE_LIMIT := 1
const WARD_HEAL := 4
const WARD_REFLECT := 3
const WARD_TURNS := 2
const ROOM_FISHBONES := [40, 60, 80]
const ELITE_FISHBONES := 10
const DEFEAT_FISHBONES_PCT := 25
const REST_HEAL := 40
const REST_RAISE := 50
# The Elite path swaps one foe of the room: room index to [slot, spec].
const ELITE := {0: [1, ["Grave charger", 45, 10, 11]], 1: [2, ["Bone caller", 28, 8, 15]]}

const CATS := {
	"miso": {"name": "Miso", "role": "Vanguard", "color": "#f4ae68", "hp": 40, "initiative": 12, "free": ["guard", "taunt"], "abilities": [
		{"id": "strike", "name": "Valiant slash", "cost": 1, "power": 5, "target": "enemy"},
		{"id": "guard", "name": "Nine lives", "cost": 1, "power": 8, "target": "ally", "effect": "guard"},
		{"id": "taunt", "name": "Stand behind me", "cost": 2, "power": 8, "target": "self", "effect": "taunt", "turn_limit": 1},
		{"id": "wall", "name": "Shield wall", "cost": 2, "power": 4, "target": "all-allies", "effect": "guard", "turn_limit": 1},
		{"id": "counter", "name": "Counter stance", "cost": 1, "power": 4, "target": "self", "effect": "counter", "turn_limit": 1},
		{"id": "bash", "name": "Shield bash", "cost": 2, "power": 8, "target": "enemy", "effect": "bash", "turn_limit": 1},
		{"id": "rally", "name": "Rallying cry", "cost": 2, "power": 2, "target": "all-allies", "effect": "rally", "turn_limit": 1},
	]},
	"luna": {"name": "Luna", "role": "Mystic", "color": "#a99bea", "hp": 30, "initiative": 15, "free": ["fury", "mirage"], "abilities": [
		{"id": "strike", "name": "Moon bolt", "cost": 1, "power": 5, "target": "enemy"},
		{"id": "fury", "name": "Moon blessing", "cost": 2, "power": 2, "target": "ally", "effect": "fury", "turn_limit": 1},
		{"id": "mirage", "name": "Mirage", "cost": 3, "power": 0, "target": "enemy", "effect": "mirage", "turn_limit": 1, "cooldown_turns": 1},
		{"id": "surge", "name": "Moonwell", "cost": 1, "power": 2, "target": "ally", "effect": "ap", "room_limit": 1, "turn_limit": 1},
		{"id": "mark", "name": "Lunar mark", "cost": 1, "power": 3, "target": "enemy", "effect": "mark", "turn_limit": 1},
		{"id": "starfall", "name": "Starfall", "cost": 3, "power": 5, "target": "all-enemies", "effect": "cleave", "turn_limit": 1, "cooldown_turns": 1},
		{"id": "mend", "name": "Moon mend", "cost": 1, "power": 4, "target": "ally", "effect": "heal", "turn_limit": 1},
	]},
	"pip": {"name": "Pursian", "role": "Scout", "color": "#88ceb3", "hp": 40, "initiative": 20, "free": ["line", "pierce"], "abilities": [
		{"id": "strike", "name": "Claw strike", "cost": 1, "power": 4, "target": "enemy"},
		{"id": "line", "name": "Dagger line", "cost": 1, "power": 5, "target": "enemy", "effect": "line", "turn_limit": 1, "cooldown_turns": 1, "lifesteal": 30},
		{"id": "pierce", "name": "Needle strike", "cost": 2, "power": 8, "target": "enemy", "effect": "pierce", "turn_limit": 1, "lifesteal": 30},
		{"id": "finish", "name": "Finisher", "cost": 2, "power": 18, "target": "enemy", "effect": "finish", "turn_limit": 1},
		{"id": "smoke", "name": "Smoke bomb", "cost": 2, "power": 0, "target": "ally", "effect": "smoke", "turn_limit": 1, "cooldown_turns": 2},
		{"id": "dart", "name": "Poison dart", "cost": 2, "power": 5, "target": "enemy", "effect": "burn", "turn_limit": 1},
		{"id": "flurry", "name": "Flurry", "cost": 2, "power": 4, "target": "all-enemies", "effect": "cleave", "turn_limit": 1, "cooldown_turns": 1},
	]},
	"clover": {"name": "Mei", "role": "Healer", "color": "#d2d98d", "hp": 36, "initiative": 10, "free": ["heal", "revive"], "abilities": [
		{"id": "strike", "name": "Thorn swipe", "cost": 1, "power": 4, "target": "enemy"},
		{"id": "heal", "name": "Healing purr", "cost": 2, "power": 7, "target": "ally", "effect": "heal"},
		{"id": "renewal", "name": "Circle of renewal", "cost": 3, "power": 5, "target": "all-allies", "effect": "heal-all", "turn_limit": 1},
		{"id": "revive", "name": "Return to the hearth", "cost": 3, "power": 60, "target": "fallen-ally", "effect": "revive", "turn_limit": 1, "cooldown_turns": 2},
		{"id": "bramble", "name": "Bramble ward", "cost": 2, "power": 4, "target": "ally", "effect": "ward", "turn_limit": 1},
		{"id": "bloom", "name": "Thorn bloom", "cost": 2, "power": 7, "target": "enemy", "effect": "bloom", "turn_limit": 1},
		{"id": "charm", "name": "Clover charm", "cost": 1, "power": 2, "target": "ally", "effect": "fury", "turn_limit": 1},
	]},
	"ember": {"name": "Tuntun", "role": "Brawler", "color": "#e98e91", "hp": 42, "initiative": 12, "free": ["slam", "cleave"], "abilities": [
		{"id": "strike", "name": "Cinder jab", "cost": 1, "power": 5, "target": "enemy"},
		{"id": "slam", "name": "Flame paw", "cost": 3, "power": 24, "target": "enemy", "cooldown_turns": 1, "lifesteal": 30},
		{"id": "cleave", "name": "Sweeping embers", "cost": 3, "power": 8, "target": "all-enemies", "effect": "cleave", "turn_limit": 1, "cooldown_turns": 1, "lifesteal": 30},
		{"id": "scorch", "name": "Scorch", "cost": 2, "power": 6, "target": "enemy", "effect": "burn", "turn_limit": 1},
		{"id": "roar", "name": "War roar", "cost": 2, "power": 3, "target": "self", "effect": "roar", "turn_limit": 1, "cooldown_turns": 1},
		{"id": "dare", "name": "Bonfire dare", "cost": 2, "power": 4, "target": "self", "effect": "taunt", "turn_limit": 1},
		{"id": "brand", "name": "Cinder brand", "cost": 1, "power": 3, "target": "enemy", "effect": "mark", "turn_limit": 1},
	]},
}

# Only the traits The Catacombs uses, on Normal.
const ENEMY_TRAITS := {
	"Royal wisp": {"cycle": {1: "heal"}},
	"Moss slime": {"cycle": {1: "inspire"}},
	"Spore imp": {"cycle": {0: "mirror", 1: "curse", 2: "ward"}},
	"The Hollow King": {"cycle": {1: "curse"}, "armor": 1, "curse": 2, "boss": true, "phase_at": 0.5, "blow": 16},
	"Bone sentry": {"armor": 2, "opening_guard": 6},
	"Grave charger": {"cycle": {1: "charge", 2: "slam"}},
	"Bone caller": {"armor": 2, "cycle": {0: "raise", 1: "raise", 2: "raise"}},
}

# The Catacombs, one team per room: [name, hp, initiative, power].
const ROOMS := [
	[["Crypt rat", 47, 14, 10], ["Moss slime", 57, 7, 10]],
	[["Bone sentry", 41, 13, 14], ["Grave charger", 40, 10, 12], ["Spore imp", 37, 9, 13]],
	[["The Hollow King", 70, 11, 25], ["Royal wisp", 38, 17, 14], ["Bone caller", 34, 8, 15]],
]
