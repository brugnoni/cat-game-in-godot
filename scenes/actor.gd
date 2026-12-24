# One combatant on the floor: model, tint and animations.
extends Node3D

const SKELETONS := "res://assets/kits/KayKit_Skeletons_1.1_FREE/"
# Stand-ins until each character has its own model: [model, scale, tint].
const CAT_TINTS := {"miso": Color.WHITE, "luna": Color("a99bea"), "pip": Color("88ceb3"),
	"clover": Color("d2d98d"), "ember": Color("e98e91")}
const ENEMY_LOOKS := {
	"Crypt rat": ["Skeleton_Minion", 0.65, Color("b08060")],
	"Moss slime": ["Skeleton_Minion", 0.85, Color("70d070")],
	"Bone sentry": ["Skeleton_Warrior", 0.85, Color.WHITE],
	"Grave charger": ["Skeleton_Rogue", 1.0, Color("d0b0a0")],
	"Spore imp": ["Skeleton_Rogue", 0.7, Color("c080e0")],
	"The Hollow King": ["Skeleton_Warrior", 1.45, Color("f0c850")],
	"Royal wisp": ["Skeleton_Mage", 0.8, Color("80c0ff")],
	"Bone caller": ["Skeleton_Mage", 0.9, Color.WHITE],
}

var height := 1.8
var _player: AnimationPlayer
var _idle := "idle"
var _hit := "hit"
var _death := "defeat"
var _attack := "attack"
var _down := false
var _home: Vector3
var _lunge: Tween
var outline := Color.TRANSPARENT  # transparent means none


func setup_cat(id: String) -> void:
	_home = position
	var model: Node3D = load("res://assets/models/miso.glb").instantiate()
	add_child(model)
	_tint(model, CAT_TINTS[id])
	_player = model.get_node("AnimationPlayer")
	_play(_idle)


func setup_enemy(enemy_name: String) -> void:
	_home = position
	var look: Array = ENEMY_LOOKS[enemy_name]
	var model: Node3D = load(SKELETONS + "characters/gltf/%s.glb" % look[0]).instantiate()
	add_child(model)
	model.scale = Vector3.ONE * look[1]
	height = 2.2 * look[1]
	_tint(model, look[2])
	# The character files carry no clips; they share the rig of the animation file.
	var source: Node = load(SKELETONS + "Animations/gltf/Rig_Medium/Rig_Medium_General.glb").instantiate()
	var library: AnimationLibrary = source.find_children("*", "AnimationPlayer", true, false)[0].get_animation_library("")
	source.free()
	library.get_animation("Idle_A").loop_mode = Animation.LOOP_LINEAR
	_player = AnimationPlayer.new()
	model.add_child(_player)
	_player.add_animation_library("", library)
	_idle = "Idle_A"
	_hit = "Hit_A"
	_death = "Death_A"
	_attack = ""
	_play(_idle)


# A coloured rim around the whole body: a slightly grown copy showing only its back faces.
func set_outline(color: Color) -> void:
	if color == outline:
		return
	outline = color
	var rim: StandardMaterial3D = null
	if color.a > 0:
		rim = StandardMaterial3D.new()
		rim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rim.albedo_color = color
		rim.cull_mode = BaseMaterial3D.CULL_FRONT
		rim.grow = true
		rim.grow_amount = 0.06
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		mesh.material_overlay = rim


func set_down(down: bool) -> void:
	if down == _down:
		return
	_down = down
	_play(_death if down else _idle)


func hit() -> void:
	if not _down:
		_play(_hit, _idle)


# Steps toward the other side and back; cats also swing.
func attack() -> void:
	if _down:
		return
	if _attack:
		_play(_attack, _idle)
	# A new lunge starts from home, or quick attacks would walk the actor away.
	if _lunge:
		_lunge.kill()
	position = _home
	_lunge = create_tween()
	_lunge.tween_property(self, "position", _home + Vector3(0, 0, -0.7 if _attack else 0.7), 0.12)
	_lunge.tween_property(self, "position", _home, 0.18)


func _play(clip: String, then := "") -> void:
	_player.stop()
	_player.clear_queue()
	_player.play(clip, 0.1)
	if then:
		_player.queue(then)


func _tint(model: Node, color: Color) -> void:
	if color == Color.WHITE:
		return
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			var material: BaseMaterial3D = mesh.get_active_material(i).duplicate()
			material.albedo_color = material.albedo_color * color
			mesh.set_surface_override_material(i, material)
