extends Node
## W5B cross-game integration helper for 006-tomb (headless, no gameplay).
## Section (cmdline user args after "--", e.g. `-- section=count`):
##   count : LevelGen.LEVELS.size() == 30, Game.LEVEL_COUNT == 30,
##           WORLD_COUNT == 5, PER_WORLD == 6
## Music coverage for 006 is asserted by the pre-existing
## tools/test_music_map.tscn (per-chamber track_for_chamber), run by the
## W5B driver separately; this helper stays count-only.
## Run: godot --headless --path . res://tools/w5_count.tscn [-- section=count]
## Prints W5_COUNT_PASS/FAIL then W5_PASS or W5_FAIL count=N.
## Exit 0 only if every executed section passes.

const EXPECT_COUNT := 30
const EXPECT_WORLDS := 5
const EXPECT_PER_WORLD := 6

var _fails := 0


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("W5_OK: ", what)
	else:
		_fails += 1
		print("W5_FAIL: ", what)


func _ready() -> void:
	var sections := "all"
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2 and kv[0] == "section":
			sections = kv[1]
	var list := sections.split(",")
	if list.has("all") or list.has("count"):
		_sec_count()
	if _fails == 0:
		print("W5_PASS")
		get_tree().quit(0)
	else:
		print("W5_FAIL count=", _fails)
		get_tree().quit(1)


func _sec_count() -> void:
	var f0 := _fails
	var levels: Array = LevelGen.LEVELS
	_expect(levels.size() == EXPECT_COUNT,
		"LevelGen.LEVELS.size()==%d (got %d)" % [EXPECT_COUNT, levels.size()])
	_expect(Game.LEVEL_COUNT == EXPECT_COUNT,
		"Game.LEVEL_COUNT==%d (got %d)" % [EXPECT_COUNT, Game.LEVEL_COUNT])
	_expect(Game.WORLD_COUNT == EXPECT_WORLDS,
		"Game.WORLD_COUNT==%d (got %d)" % [EXPECT_WORLDS, Game.WORLD_COUNT])
	_expect(Game.PER_WORLD == EXPECT_PER_WORLD,
		"Game.PER_WORLD==%d (got %d)" % [EXPECT_PER_WORLD, Game.PER_WORLD])
	_sec_report("COUNT", f0)


func _sec_report(name: String, f0: int) -> void:
	if _fails == f0:
		print("W5_%s_PASS" % name)
	else:
		print("W5_%s_FAIL count=%d" % [name, _fails - f0])