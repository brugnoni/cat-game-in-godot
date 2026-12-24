# Seeded mulberry32, bit for bit the same as the TypeScript engine.
extends RefCounted

const MASK := 0xFFFFFFFF


# Advances run[key] and returns a number in [0, 1).
static func next(run: Dictionary, key: String) -> float:
	var state: int = (run[key] + 0x6d2b79f5) & MASK
	run[key] = state
	var t: int = ((state ^ (state >> 15)) * (state | 1)) & MASK
	t ^= (t + (((t ^ (t >> 7)) * (t | 61)) & MASK)) & MASK
	return float(t ^ (t >> 14)) / 4294967296.0
