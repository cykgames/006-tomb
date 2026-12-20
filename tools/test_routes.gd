extends Node
## Route-shape regression test (user 2026-12-20: "too boring, almost all
## straight lines"). Two assertions:
##   1. STATIC: every chamber's step list contains at least one "T" turn
##      step -- no level may ship as a pure straight corridor again.
##   2. GEOMETRIC: for every level with turns, the spawn->goal displacement
##      must have BOTH a non-zero X and a non-zero Z component (>0.5).
##      A straight corridor is collinear on one axis; any real turn pattern
##      (single turn, or +1/-1 pair) offsets the route on both axes.
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tools/test_routes.tscn

var _fails := 0


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("ROUTE_OK: ", what)
	else:
		_fails += 1
		print("ROUTE_FAIL: ", what)


func _count_turns(steps: Array) -> int:
	var n := 0
	for s in steps:
		if String(s[0]) == "T":
			n += 1
	return n


func _ready() -> void:
	# 1. Static: every level has >=1 turn step.
	for lvl in range(Game.LEVEL_COUNT):
		var cfg: Dictionary = LevelGen.LEVELS[lvl]
		var turns := _count_turns(cfg["steps"])
		_expect(turns >= 1, "L%d %s has %d turn step(s) (>=1)" % [lvl, cfg["name"], turns])
	# 2. Geometric: build each level headless and check the route bends on
	#    both axes (a straight corridor would be collinear on one axis).
	for lvl in range(Game.LEVEL_COUNT):
		Game.level_index = lvl
		var lg := Node3D.new()
		lg.set_script(load("res://LevelGen.gd"))
		add_child(lg)
		await get_tree().process_frame
		var d: Vector3 = lg.goal_pos - lg.spawn_point
		_expect(absf(d.x) > 0.5 and absf(d.z) > 0.5,
			"L%d %s route bends both axes (dx=%.1f dz=%.1f)" % [
				lvl, lg.cfg["name"], d.x, d.z])
		lg.queue_free()
		await get_tree().process_frame
	if _fails == 0:
		print("ROUTES_PASS")
	else:
		print("ROUTES_FAIL count=", _fails)
	get_tree().quit(0 if _fails == 0 else 1)