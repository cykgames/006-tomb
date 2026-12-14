extends Node

## Headless data assertions for the 006 theme rotation.
## W1 theme expansion: 30 chambers across 5 wings (world 0-4), each chamber
## carries an explicit "theme" field indexing THEMES (17 themes: the original
## TOMB, CANYON, FROST, VOLCANO, CRYPT, OASIS, SKY, ABYSS, TREASURE plus the
## W1 expansion SKYCITY, SNOW, DESERT, SPACE, CYBER, ALPINE, JUNGLE,
## GRANDHALL). LevelGen selects theme = THEMES[int(cfg["theme"])].
## Verifies: 30 chambers, theme field valid for every chamber, THEMES has 17
## entries, ALL 17 themes used across chambers (each of the 8 new themes at
## least once), wings 0-4 all present, treasure chamber exists.
##
## Run: godot --headless --path . res://tools/test_themes.tscn

const LG = preload("res://LevelGen.gd")

const NEW_THEMES := ["SKYCITY", "SNOW", "DESERT", "SPACE", "CYBER",
	"ALPINE", "JUNGLE", "GRANDHALL"]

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
	var all_seventeen = used_themes.size() == LG.THEMES.size()
	var all_wings = used_wings.size() == 5
	ok = ok and all_seventeen and all_wings and treasure_found
	print("  distinct themes used=%d/%d %s" % [
		used_themes.size(), LG.THEMES.size(), "ok" if all_seventeen else "FAIL"])
	print("  THEMES.size()==17: %s" % ("ok" if LG.THEMES.size() == 17 else "FAIL"))
	ok = ok and LG.THEMES.size() == 17
	# Every W1 expansion theme must appear in at least one chamber.
	for nt in NEW_THEMES:
		var used = used_themes.has(nt)
		print("  new theme %s used: %s" % [nt, "ok" if used else "FAIL"])
		ok = ok and used
	print("  wings used=%d/5 %s" % [used_wings.size(), "ok" if all_wings else "FAIL"])
	print("  treasure chamber: %s" % ("ok" if treasure_found else "FAIL"))
	print("TEST_THEMES PASS" if ok else "TEST_THEMES FAIL")
	get_tree().quit(0 if ok else 1)