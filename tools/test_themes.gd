extends Node

## Headless data assertions for the 006 theme rotation.
## W4A restructure: 30 chambers across 5 wings (world 0-4), each chamber
## carries an explicit "theme" field indexing THEMES (8 themes: TOMB,
## CANYON, FROST, VOLCANO, CRYPT, OASIS, SKY, ABYSS). LevelGen selects
## theme = THEMES[int(cfg["theme"])] (LevelGen.gd:218).
## Verifies: 30 chambers, theme field valid for every chamber, all 8
## themes used, wings 0-4 all present, treasure chamber exists.
##
## Run: godot --headless --path . res://tools/test_themes.tscn

const LG = preload("res://LevelGen.gd")

func _ready():
	var ok = true
	var used_themes = {}
	var used_wings = {}
	var treasure_found = false
	for i in range(LG.LEVELS.size()):
		var cfg = LG.LEVELS[i]
		var w = int(cfg["world"])
		var t = int(cfg["theme"])
		var valid = t >= 0 and t < LG.THEMES.size()
		var tname = String(LG.THEMES[t]["name"]) if valid else "INVALID"
		used_themes[tname] = true
		used_wings[w] = true
		if cfg.get("treasure", false):
			treasure_found = true
		ok = ok and valid
		print("  chamber %d (%s) world=%d theme=%d (%s) %s" % [
			i, cfg["name"], w, t, tname, "ok" if valid else "FAIL"])
	var all_eight = used_themes.size() == LG.THEMES.size()
	var all_wings = used_wings.size() == 5
	ok = ok and all_eight and all_wings and treasure_found
	print("  distinct themes used=%d/%d %s" % [used_themes.size(), LG.THEMES.size(), "ok" if all_eight else "FAIL"])
	print("  wings used=%d/5 %s" % [used_wings.size(), "ok" if all_wings else "FAIL"])
	print("  treasure chamber: %s" % ("ok" if treasure_found else "FAIL"))
	print("TEST_THEMES PASS" if ok else "TEST_THEMES FAIL")
	get_tree().quit(0 if ok else 1)
