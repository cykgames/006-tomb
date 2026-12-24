extends Node
## Rendered visual proof: instantiates the real Main scene for a given level,
## waits for the first frames, captures one frame to build/vfx_<level>.png.
## Run (windowed): Godot --path . res://tools/shot_vfx.tscn -- <level> <out.png>

var _main: Node
var _f := 0
var _level := 0
var _out := "build/vfx_shot.png"


func _ready() -> void:
	AudioServer.set_bus_mute(0, true)
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_level = int(args[0])
	if args.size() > 1:
		_out = String(args[1])
	Game.test_no_save = true
	Game.level_index = _level
	get_window().size = Vector2i(960, 540)
	_main = load("res://Main.tscn").instantiate()
	add_child(_main)


func _process(_d: float) -> void:
	_f += 1
	if _f == 45:
		var img := get_viewport().get_texture().get_image()
		img.save_png(_out)
		print("VFX_SHOT_SAVED ", _out, " level=", _level)
		get_tree().quit(0)
