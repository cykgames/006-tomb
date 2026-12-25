extends Node
## W11 verification harness (WINDOWED): boss chase triggers the same auto
## HEAD cam as regular enemies. L29 TREASURE SANCTUM spawns the mummy_lord
## boss (hunts from 400 m). Flow:
##   1) force chase mode 1, freeze the boss (speed 0) for determinism
##   2) teleport 8 m from the boss (inside HEAD_CHASE_R = 16 m)
##   3) assert view_mode flips to HEAD (4) and pitch is ~15 deg down
##   4) free all enemies, wait past HEAD_RELEASE_S (2.5 s), assert release
## Run: Godot --path . res://tools/verify_w11_bosscam.tscn

const HEAD_MODE := 4
const CHASE_MODE := 1

var _fails := 0


func _check(ok: bool, msg: String) -> void:
	if ok:
		print("PASS  ", msg)
	else:
		_fails += 1
		print("FAIL  ", msg)


func _ready() -> void:
	AudioServer.set_bus_mute(0, true)
	Game.test_no_save = true
	get_window().size = Vector2i(640, 360)
	Game.level_index = 29
	var main: Node = load("res://Main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var player: Node3D = main.get_node("Player")
	var level: Node = main.get_node("LevelGen")
	var cam: Camera3D = main.get_node("CameraRig")
	cam.make_current()
	player.set("autopilot", false)
	player.set("started", true)
	var enemies: Array = level.get("enemies")
	var boss: Node3D = null
	for e in enemies:
		if is_instance_valid(e) and bool(e.get("is_boss")):
			boss = e
	_check(boss != null, "L29 boss present (kind=%s)" % (String(boss.get("kind")) if boss != null else "-"))
	if boss == null:
		_finish()
		return
	_check(String(boss.get("kind")) == "mummy_lord", "L29 boss kind = mummy_lord")
	# Freeze the boss so it cannot chase / contact-damage during the test.
	boss.set("speed", 0.0)
	# Force a known chase mode (static var; a prior auto-switch may persist).
	cam.view_mode = CHASE_MODE
	cam.set("_auto_saved_mode", CHASE_MODE)
	cam.snap()
	# Teleport 8 m from the boss (inside the 16 m trigger).
	player.position = boss.global_position + Vector3(8, 0.6, 0)
	player.velocity = Vector3.ZERO
	cam.snap()
	for i in range(20):
		await get_tree().physics_frame
	_check(cam.view_mode == HEAD_MODE,
		"boss within 16m -> auto HEAD view (view_mode=%d)" % cam.view_mode)
	var fwd: Vector3 = -cam.global_transform.basis.z
	var pitch := rad_to_deg(asin(clampf(-fwd.y, -1.0, 1.0)))
	_check(pitch > 11.0 and pitch < 18.0,
		"HEAD pitch %.1f deg down (target ~15)" % pitch)
	# Free everything -> coast clear -> auto-release after 2.5 s.
	for en in enemies:
		if is_instance_valid(en):
			en.queue_free()
	level.set("enemies", [])
	await get_tree().create_timer(3.2).timeout
	_check(cam.view_mode == CHASE_MODE,
		"coast clear 2.5s -> released to chase mode %d (view_mode=%d)" % [CHASE_MODE, cam.view_mode])
	_finish()


func _finish() -> void:
	print("VERIFY_W11_BOSSCAM ", "PASS" if _fails == 0 else "FAIL count=%d" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)