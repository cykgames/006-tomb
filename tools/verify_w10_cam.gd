extends Node
## W10 verification harness (WINDOWED): item 3 -- auto HEAD cam.
## The CameraRig auto-switch is gated on a real display, so this runs
## windowed (not --headless). Deterministic flow:
##   1) force chase mode 1 (view_mode is static; reset any prior auto-switch)
##   2) teleport 8 m from a creature (inside HEAD_CHASE_R = 16 m)
##   3) assert view_mode flips to HEAD (4) and the pitch is ~15 deg down
##   4) free the enemies, wait past HEAD_RELEASE_S (2.5 s), assert release
##      back to chase mode 1.
## Run: Godot --path . res://tools/verify_w10_cam.tscn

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
	Game.level_index = 0
	var main: Node = load("res://Main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var player: Node3D = main.get_node("Player")
	var level: Node = main.get_node("LevelGen")
	var cam: Camera3D = main.get_node("CameraRig")
	cam.make_current()
	var enemies: Array = level.get("enemies")
	_check(not enemies.is_empty(), "L0 enemies present (%d)" % enemies.size())
	if enemies.is_empty():
		_finish()
		return
	# Force a known chase mode. view_mode is a STATIC var, so a prior
	# auto-switch (an enemy near the spawn) may have left it at HEAD; reset
	# it here. No await between this and the teleport, so _process cannot
	# re-switch before the player is moved next to a creature.
	cam.view_mode = CHASE_MODE
	cam.set("_auto_saved_mode", CHASE_MODE)
	cam.snap()
	# Step 2: teleport 8 m from the first creature (inside the 16 m trigger).
	var e: Node3D = enemies[0]
	player.position = e.global_position + Vector3(8, 0.6, 0)
	player.velocity = Vector3.ZERO
	cam.snap()
	# Step 3: a few frames so _process() sees the enemy in range.
	for i in range(20):
		await get_tree().physics_frame
	_check(cam.view_mode == HEAD_MODE,
		"enemy within 16m -> auto HEAD view (view_mode=%d)" % cam.view_mode)
	var fwd: Vector3 = -cam.global_transform.basis.z
	var pitch := rad_to_deg(asin(clampf(-fwd.y, -1.0, 1.0)))
	_check(pitch > 11.0 and pitch < 18.0,
		"HEAD pitch %.1f deg down (target ~15)" % pitch)
	# Step 4: free the enemies -> coast clear -> auto-release after 2.5 s.
	for en in enemies:
		if is_instance_valid(en):
			en.queue_free()
	level.set("enemies", [])
	await get_tree().create_timer(3.2).timeout
	_check(cam.view_mode == CHASE_MODE,
		"coast clear 2.5s -> released to chase mode %d (view_mode=%d)" % [CHASE_MODE, cam.view_mode])
	_finish()


func _finish() -> void:
	print("VERIFY_W10_CAM ", "PASS" if _fails == 0 else "FAIL count=%d" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)