extends Node
## W10 visual proof: loads the real Main scene, teleports the player next to
## a target (lower deck / enemy / boss), snaps the chase cam, captures one
## frame to build/w10_<tag>.png.
## Run (windowed): Godot --path . res://tools/shot_w10.tscn -- <level> <target> <out.png>
## target: deck | enemy | boss

var _main: Node
var _f := 0
var _level := 0
var _target := "deck"
var _out := "build/w10_shot.png"


func _ready() -> void:
	AudioServer.set_bus_mute(0, true)
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_level = int(args[0])
	if args.size() > 1:
		_target = String(args[1])
	if args.size() > 2:
		_out = String(args[2])
	Game.test_no_save = true
	Game.level_index = _level
	get_window().size = Vector2i(960, 540)
	_main = load("res://Main.tscn").instantiate()
	add_child(_main)


func _process(_d: float) -> void:
	_f += 1
	if _f == 30:
		_teleport()
	if _f == 60:
		var img := get_viewport().get_texture().get_image()
		img.save_png(_out)
		print("W10_SHOT_SAVED ", _out, " level=", _level, " target=", _target)
		get_tree().quit(0)


func _teleport() -> void:
	var player: Node3D = _main.get_node("Player")
	var level: Node = _main.get_node("LevelGen")
	var cam: Camera3D = _main.get_node("CameraRig")
	var pos := player.position
	match _target:
		"deck":
			var dps: Array = level.get("deck_points")
			if not dps.is_empty():
				pos = dps[0] + Vector3(0, 0.6, 0)
		"enemy", "boss":
			var grp := "boss" if _target == "boss" else "enemy"
			var nodes := get_tree().get_nodes_in_group(grp)
			if not nodes.is_empty():
				var e: Node3D = nodes[0]
				# Stand 7 m to the side of the creature, facing it.
				pos = e.global_position + Vector3(7, 0.6, 0)
				var dir := (e.global_position - pos)
				dir.y = 0.0
				if dir.length() > 0.05:
					dir = dir.normalized()
					# Player forward = (-sin f, 0, -cos f) => f = atan2(-dx, -dz).
					player.set("_facing", atan2(-dir.x, -dir.z))
	player.position = pos
	player.velocity = Vector3.ZERO
	cam.snap()