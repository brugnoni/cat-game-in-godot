extends Node3D
## Model viewer: Miso in a corner of a dungeon, to judge the look and the animations.
## Run with `-- --demo` to play a fixed tour (used to record videos).

const CLIPS: Array[String] = ["idle", "run", "attack", "hit", "defeat"]
const LABELS: Array[String] = ["Reposo", "Correr", "Atacar", "Golpeado", "Derrota"]
# Seconds, clip, turntable yaw at the start of the step, in degrees.
const DEMO: Array = [[3.0, "idle", -40.0], [2.5, "idle", 60.0], [1.8, "run", 70.0],
		[1.4, "attack", 150.0], [1.4, "attack", 215.0], [1.0, "hit", 55.0], [2.4, "defeat", 40.0]]

var yaw := 35.0
var pitch := 14.0
var distance := 3.6
var torches: Array[OmniLight3D] = []
var camera := Camera3D.new()

@onready var player: AnimationPlayer = $Miso/AnimationPlayer


func _ready() -> void:
	_build_room()
	_build_ui()
	add_child(camera)
	camera.fov = 40.0
	for clip in CLIPS:
		assert(player.has_animation(clip), "Missing animation: " + clip)
	player.animation_finished.connect(_on_finished)
	player.play("idle")
	if "--demo" in OS.get_cmdline_user_args():
		_run_demo()


func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for i in torches.size():
		torches[i].light_energy = 1.7 + 0.35 * sin(t * 9.0 + i * 2.0) + 0.3 * sin(t * 23.0 + i)
	var target := Vector3(0, 0.85, 0)
	var offset := Vector3(0, 0, distance).rotated(Vector3.RIGHT, -deg_to_rad(pitch))
	camera.position = target + offset
	camera.look_at(target)
	$Miso.rotation.y = -deg_to_rad(yaw)  # turntable: the wall always stays behind


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		yaw -= event.relative.x * 0.4
		pitch = clampf(pitch + event.relative.y * 0.3, 2.0, 60.0)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(distance - 0.25, 1.8)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(distance + 0.25, 6.0)
	elif event is InputEventKey and event.pressed and not event.echo:
		var index: int = event.keycode - KEY_1
		if index >= 0 and index < CLIPS.size():
			_play(CLIPS[index])


func _play(clip: String) -> void:
	player.stop(true)
	player.play(clip, 0.12)


func _on_finished(clip: StringName) -> void:
	if clip != &"defeat":
		player.play("idle", 0.15)


func _run_demo() -> void:
	for step: Array in DEMO:
		_play(step[1])
		yaw = step[2]
		var tween := create_tween()
		tween.tween_property(self, "yaw", yaw + 30.0, step[0])
		await tween.finished
	get_tree().quit()


func _build_ui() -> void:
	var bar := HBoxContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 24)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var layer := CanvasLayer.new()
	layer.add_child(bar)
	add_child(layer)
	for i in CLIPS.size():
		var button := Button.new()
		button.text = "%d  %s" % [i + 1, LABELS[i]]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_play.bind(CLIPS[i]))
		bar.add_child(button)
	var hint := Label.new()
	hint.text = "Arrastra para girar. Rueda para acercar."
	bar.add_child(hint)


# Placeholder stone pieces until the dungeon kit arrives.
func _build_room() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0a0a14")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("6a63a8")
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.fog_enabled = true
	env.fog_light_color = Color("1a1730")
	env.fog_density = 0.05
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)

	var moon := DirectionalLight3D.new()
	moon.light_color = Color("8f86ff")
	moon.light_energy = 0.55
	moon.rotation_degrees = Vector3(-50, 150, 0)
	add_child(moon)

	var key := SpotLight3D.new()  # firelight from the viewer's side
	key.light_color = Color("ffc48a")
	key.light_energy = 3.2
	key.spot_range = 9.0
	key.spot_angle = 38.0
	key.shadow_enabled = true
	key.shadow_bias = 0.08
	key.shadow_normal_bias = 3.0
	add_child(key)
	key.look_at_from_position(Vector3(-2.2, 3.0, 3.4), Vector3(0, 0.8, 0))

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var stones: Array[Transform3D] = []
	for x in range(-6, 7):  # floor slabs
		for z in range(-4, 9):
			stones.append(_stone(Vector3(x * 0.8, -0.1 + rng.randf_range(-0.015, 0.0), z * 0.8), Vector3(0.77, 0.2, 0.77)))
	for row in range(10):  # back wall
		for col in range(-8, 9):
			var x := col * 0.7 + (0.35 if row % 2 else 0.0)
			stones.append(_stone(Vector3(x, 0.17 + row * 0.35, -3.0 + rng.randf_range(-0.04, 0.04)), Vector3(0.67, 0.32, 0.4)))
	for x: float in [-2.4, 2.4]:  # pillars
		stones.append(_stone(Vector3(x, 0.15, -2.2), Vector3(0.9, 0.3, 0.9)))
		for i in range(6):
			stones.append(_stone(Vector3(x, 0.55 + i * 0.5, -2.2), Vector3(0.62, 0.47, 0.62)))
		_add_torch(Vector3(x, 1.75, -1.72))

	var box := BoxMesh.new()
	var stone_material := StandardMaterial3D.new()
	stone_material.vertex_color_use_as_albedo = true
	stone_material.roughness = 0.95
	box.material = stone_material
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.mesh = box
	multi.instance_count = stones.size()
	for i in stones.size():
		multi.set_instance_transform(i, stones[i])
		multi.set_instance_color(i, Color("343c58").lerp(Color("4a4870"), rng.randf()).darkened(rng.randf() * 0.25))
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	add_child(node)


func _stone(at: Vector3, size: Vector3) -> Transform3D:
	return Transform3D(Basis.from_scale(size), at)


func _add_torch(at: Vector3) -> void:
	var stick := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.05
	cylinder.bottom_radius = 0.03
	cylinder.height = 0.45
	cylinder.radial_segments = 6
	stick.mesh = cylinder
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("4e2a1e")
	stick.material_override = wood
	stick.position = at + Vector3(0, -0.2, 0)
	stick.rotation_degrees.x = 20
	add_child(stick)

	var light := OmniLight3D.new()
	light.light_color = Color("ff9a45")
	light.omni_range = 6.5
	light.shadow_enabled = true
	light.shadow_bias = 0.12
	light.shadow_normal_bias = 3.0
	light.position = at + Vector3(0, 0.25, 0.35)
	add_child(light)
	torches.append(light)

	var flame := CPUParticles3D.new()
	var quad := BoxMesh.new()
	quad.size = Vector3.ONE * 0.11
	var fire := StandardMaterial3D.new()
	fire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire.vertex_color_use_as_albedo = true
	quad.material = fire
	flame.mesh = quad
	flame.amount = 18
	flame.lifetime = 0.6
	flame.preprocess = 1.0
	flame.direction = Vector3.UP
	flame.spread = 12.0
	flame.gravity = Vector3(0, 1.0, 0)
	flame.initial_velocity_min = 0.3
	flame.initial_velocity_max = 0.7
	flame.angle_max = 90.0
	flame.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	flame.emission_sphere_radius = 0.05
	var shrink := Curve.new()
	shrink.add_point(Vector2(0, 1))
	shrink.add_point(Vector2(1, 0))
	flame.scale_amount_curve = shrink
	var colors := Gradient.new()
	colors.set_color(0, Color("ffe08a"))
	colors.set_color(1, Color("d9421e"))
	flame.color_ramp = colors
	flame.position = at + Vector3(0, 0.05, 0.08)
	add_child(flame)
