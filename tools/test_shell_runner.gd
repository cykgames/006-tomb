extends Node
## Headless shell assertions for the spacious indoor shell feature
## (user request 2026-12-14). Builds every chamber and checks the shell
## stats contract returned by InteriorShell.build():
##   walls == 4, beams > 0, pilasters > 0, torches > 0, props > 0,
##   lights <= LIGHT_CAP, floor_y < kill_y, ceil_y > highest pad top,
##   and nav/spawn/goal untouched (bot-critical geometry).
##
## Run: godot --headless --path . res://tools/test_shell_runner.tscn

const LG = preload("res://LevelGen.gd")
const SHELL = preload("res://InteriorShell.gd")

var _fails := 0


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("SHELL_OK: ", what)
	else:
		_fails += 1
		print("SHELL_FAIL: ", what)


func _ready() -> void:
	get_window().size = Vector2i(1080, 2340)
	Game.test_no_save = true
	for lvl in range(Game.LEVEL_COUNT):
		Game.level_index = lvl
		var lg := Node3D.new()
		lg.set_script(load("res://LevelGen.gd"))
		add_child(lg)
		await get_tree().process_frame
		var stats = lg.get("_shell_stats")
		var ok_stats: bool = stats != null and not (stats as Dictionary).is_empty()
		_expect(ok_stats, "L%d shell stats present" % lvl)
		if ok_stats:
			var top_max := 0.0
			for n in lg.nav:
				top_max = maxf(top_max, float(n["pos"].y))
			_expect(int(stats.get("walls", 0)) == 4, "L%d walls==4 (got %s)" % [lvl, stats.get("walls")])
			_expect(int(stats.get("beams", 0)) > 0, "L%d ceiling beams>0" % lvl)
			_expect(int(stats.get("pilasters", 0)) > 0, "L%d pilasters>0" % lvl)
			_expect(int(stats.get("torches", 0)) > 0, "L%d wall torches>0" % lvl)
			_expect(int(stats.get("props", 0)) > 0, "L%d GLB props>0" % lvl)
			_expect(int(stats.get("lights", 0)) <= int(SHELL.LIGHT_CAP),
				"L%d lights<=%d (got %s)" % [lvl, SHELL.LIGHT_CAP, stats.get("lights")])
			_expect(float(stats.get("floor_y", 0.0)) < lg.kill_y,
				"L%d pit floor below kill_y (%.1f < %.1f)" % [lvl, stats.get("floor_y", 0.0), lg.kill_y])
			_expect(float(stats.get("ceil_y", 0.0)) > top_max,
				"L%d ceiling above highest pad (%.1f > %.1f)" % [lvl, stats.get("ceil_y", 0.0), top_max])
			var kinds: Array = stats.get("prop_kinds", [])
			_expect(kinds.size() >= 4, "L%d prop variety>=4 (got %d)" % [lvl, kinds.size()])
		# bot-critical geometry untouched
		_expect(lg.nav.size() > 0 and is_finite(lg.spawn_point.x) and is_finite(lg.goal_pos.x),
			"L%d nav/spawn/goal intact" % lvl)
		lg.queue_free()
		await get_tree().process_frame
	print("TEST_SHELL ", "PASS" if _fails == 0 else "FAIL count=%d" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)