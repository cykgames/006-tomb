extends Node
## Route-shape regression test (user 2026-12-20: "too boring, almost all
## straight lines"; W8 2026-12-23: multi-target fork routes).
## Assertions:
##   1. STATIC: every chamber's MAIN step list contains at least one "T" turn
##      step, and every fork branch (["H", [[steps...], ...]]) contains at
##      least one non-zero turn -- no route may ship straight.
##   2. GEOMETRIC: build every chamber headless; each goal target's
##      displacement from the spawn must have BOTH a non-zero X and a non-zero
##      Z component (>0.5). A straight corridor is collinear on one axis; any
##      real turn pattern (single turn, or +1/-1 pair) offsets the route.
## Run: Godot --headless --path . res://tools/test_routes.tscn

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
		var code := String(s[0])
		if code == "T" and int(s[1]) != 0:
			n += 1
		elif code == "H":
			for br in s[1]:
				n += _count_turns(br)
	return n


func _ready() -> void:
	# 1. Static: main route >=1 turn; every fork branch >=1 turn.
	for lvl in range(Game.LEVEL_COUNT):
		var cfg: Dictionary = LevelGen.LEVELS[lvl]
		var steps: Array = cfg["steps"]
		var turns := _count_turns(steps)
		_expect(turns >= 1, "L%d %s has %d turn step(s) (>=1)" % [lvl, cfg["name"], turns])
		var branches := 0
		for s in steps:
			if String(s[0]) == "H":
				for br in s[1]:
					branches += 1
					var bt := _count_turns(br)
					_expect(bt >= 1, "L%d %s branch %d has %d turn step(s) (>=1)" % [
						lvl, cfg["name"], branches, bt])
		_expect(branches >= 2, "L%d %s has %d fork branch(es) (>=2)" % [
			lvl, cfg["name"], branches])
	# 2. Geometric: every goal target bends on both axes.
	for lvl in range(Game.LEVEL_COUNT):
		Game.level_index = lvl
		var lg := Node3D.new()
		lg.set_script(load("res://LevelGen.gd"))
		add_child(lg)
		await get_tree().process_frame
		var goals: Array = lg.goal_positions
		_expect(goals.size() >= 2, "L%d %s has %d goal targets (>=2)" % [
			lvl, lg.cfg["name"], goals.size()])
		for gi in range(goals.size()):
			var d: Vector3 = (goals[gi] as Vector3) - lg.spawn_point
			_expect(absf(d.x) > 0.5 and absf(d.z) > 0.5,
				"L%d %s goal %d route bends both axes (dx=%.1f dz=%.1f)" % [
					lvl, lg.cfg["name"], gi, d.x, d.z])
		lg.queue_free()
		await get_tree().process_frame
	if _fails == 0:
		print("ROUTES_PASS")
	else:
		print("ROUTES_FAIL count=", _fails)
	get_tree().quit(0 if _fails == 0 else 1)
