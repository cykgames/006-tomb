extends Node
## W11 visual proof: boss chase HEAD cam. Loads Main at L29, freezes the
## mummy_lord boss, teleports the player 8 m away facing it, waits for the
## auto HEAD cam to engage + settle, then captures build/w11_bosscam2.png.
## Run (windowed): Godot --path . res://tools/shot_w11_boss.tscn

var _main: Node
var _f := 0
var _done := false


func _ready() -> void:
	AudioServer.set_bus_mute(0, true)
	Game.test_no_save = true
	Game.level_index = 29
	get_window().size = Vector2i(960, 540)
	_main = load("res://Main.tscn").instantiate()
	add_child(_main)


func _process(_d: float) -> void:
	_f += 1
	if _f == 20 and not _done:
		_setup()
	if _f == 90:
		var img := get_viewport().get_texture().get_image()
		img.save_png("build/w11_bosscam2.png")
		print("W11_BOSS_SHOT_SAVED build/w11_bosscam2.png")
		get_tree().quit(0)


func _setup() -> void:
	_done = true
	var player: Node3D = _main.get_node("Player")
	var level: Node = _main.get_node("LevelGen")
	var cam: Camera3D = _main.get_node("CameraRig")
	player.set("autopilot", false)
	player.set("started", true)
	var boss: Node3D = null
	for e in level.get("enemies"):
		if is_instance_valid(e) and bool(e.get("is_boss")):
			boss = e
	if boss == null:
		return
	boss.set("speed", 0.0)  # freeze so it stays in frame
	# Place the player on the nearest real nav waypoint (on-course, safe),
	# then nudge toward the boss so it is in frame but the player stays put.
	var nav: Array = level.get("nav")
	var best: Vector3 = boss.global_position
	var best_d := 1e9
	for n in nav:
		var r: int = int(n.get("route", -1))
		if r > 0:
			continue
		var p: Vector3 = n["pos"]
		var d: float = p.distance_to(boss.global_position)
		if d < best_d:
			best_d = d
			best = p
	var pos: Vector3 = best + Vector3(0, 0.6, 0)
	player.position = pos
	player.velocity = Vector3.ZERO
	var dir := boss.global_position - pos
	dir.y = 0.0
	if dir.length() > 0.05:
		dir = dir.normalized()
		player.set("_facing", atan2(-dir.x, -dir.z))
	cam.view_mode = 1
	cam.set("_auto_saved_mode", 1)
	cam.snap()