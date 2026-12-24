# The 3D room, built from KayKit Dungeon Pack pieces. Scenery only.
extends Node3D

const KIT := "res://assets/kits/KayKit_Dungeon_Pack_1.1_FREE/Assets/gltf/"

var _torches: Array[OmniLight3D] = []


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0a0a14")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("8a84c0")
	env.ambient_light_energy = 0.4
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("ffe0c0")
	sun.light_energy = 0.35
	sun.rotation_degrees = Vector3(-50, 25, 0)
	sun.shadow_enabled = true
	add_child(sun)

	for x in [-6, -2, 2, 6]:
		for z in [-6, -2, 2, 6]:
			_piece("floor_tile_large", Vector3(x, -0.15, z))
	for x in [-6, -2, 2, 6]:
		_piece("wall", Vector3(x, 0, -8.5))
	for z in [-6, -2, 2, 6]:
		_piece("wall", Vector3(-8.5, 0, z), 90)
		_piece("wall", Vector3(8.5, 0, z), -90)
	for x in [-6, 6]:
		_piece("pillar", Vector3(x, 0, -6))
		var light := OmniLight3D.new()
		light.light_color = Color("ff9a45")
		light.omni_range = 8.0
		light.position = Vector3(x, 2.6, -4.8)
		add_child(light)
		_torches.append(light)
		_piece("torch_lit", Vector3(x, 1.4, -5.2))


func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for i in _torches.size():
		_torches[i].light_energy = 2.0 + 0.35 * sin(t * 9.0 + i * 2.0) + 0.3 * sin(t * 23.0 + i)


func _piece(piece: String, at: Vector3, yaw := 0.0) -> void:
	var path := KIT + piece + ".gltf"
	assert(ResourceLoader.exists(path), "Missing kit piece: " + piece)
	var node: Node3D = load(path).instantiate()
	node.position = at
	node.rotation_degrees.y = yaw
	add_child(node)
