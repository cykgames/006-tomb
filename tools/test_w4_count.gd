extends Node
## W4A RED/GREEN count + structure test (static, no gameplay).
## Asserts the 30-chamber expansion contract:
##   - LevelGen.LEVELS.size() == 30
##   - Game.LEVEL_COUNT == 30, WORLD_COUNT == 5, PER_WORLD == 6
##   - WORLD_COUNT * PER_WORLD == LEVEL_COUNT
##   - unique chamber names
##   - every chamber par > 0 and >= 6 steps
##   - every chamber world in [0, WORLD_COUNT), theme in [0, THEMES.size())
##   - THEMES.size() == 17 (9 original + 8 W1 expansion themes)
##   - relic ids: relic1..relic6, each referenced exactly once across LEVELS
##   - RELICS_NEEDED == 6 == distinct relic count
##   - exactly one treasure chamber, at the LAST index, in the last wing
##   - baseline 6 chambers pinned (name+par+steps): chambers 0-4 and the
##     treasure chamber at index 29. Re-pinned 2026-12-20 to the turn-rich
##     redesign (see ORIG comment) -- guards against accidental drift.
## Run: godot --headless --path . res://tools/test_w4_count.tscn
## Prints W4COUNT_OK/W4COUNT_FAIL per assertion, then W4COUNT_PASS or
## W4COUNT_FAIL count=N. Exit code 0 on pass, 1 on fail.

var _fails := 0

## Baseline chambers, verbatim from the LEVELS table. Re-pinned 2026-12-20
## (turn-rich redesign), again 2026-12-23 for W8 multi-route forks
## ["H", [...]], and again 2026-12-25 for the W10 two-layer ["Z", 16] drop
## decks (chambers 0 ENTRANCE + 4 CRUMBLE DEPTHS). The comparison is now
## deep/recursive and the relic scan also descends into fork branches. This
## guards against ACCIDENTAL drift from the current design.
const ORIG := [
	{"name": "ENTRANCE", "par": 45.0, "steps": [
		["G", 1.5], ["P", 6, 8], ["C", 3.5], ["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 6]],
		]], ["T", 1], ["P", 4, 12], ["Z", 16], ["K", 3.0], ["P", 4, 8]]},
	{"name": "BLADE HALL", "par": 55.0, "steps": [
		["G", 2.5], ["P", 4, 6], ["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["X", 6], ["P", 4, 6], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["X", 6], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]], ["T", -1], ["X", 6], ["G", 3.0], ["P", 4, 6], ["F", 3], ["P", 4, 8], ["X", 6], ["G", 2.5], ["P", 4, 8]]},
	{"name": "LEVER GATE", "par": 55.0, "steps": [
		["G", 2.5], ["P", 4, 6], ["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 6]],
		]], ["T", 1], ["W", 0], ["G", 2.5], ["P", 4, 4], ["D", 0, 6], ["G", 2.5], ["P", 4, 8], ["R", "relic1"], ["G", 3.0], ["P", 4, 8]]},
	{"name": "PRESSURE PATH", "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6], ["H", [
			[["G", 3.0], ["P", 4, 8], ["K", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 6]],
		]], ["T", -1], ["A", 1], ["K", 3.0], ["P", 4, 6], ["D", 1, 6], ["G", 2.5], ["P", 4, 8], ["R", "relic2"], ["G", 3.0], ["P", 4, 8]]},
	{"name": "CRUMBLE DEPTHS", "par": 65.0, "steps": [
		["G", 2.5], ["P", 4, 6], ["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["X", 6], ["P", 4, 6], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 6]],
		]], ["T", 1], ["F", 3], ["X", 6], ["P", 4, 6], ["Z", 16], ["R", "relic3"], ["G", 3.0], ["P", 4, 6], ["C", 3.5], ["P", 4, 8]]},
	{"name": "TREASURE SANCTUM", "par": 70.0, "steps": [
		["G", 2.5], ["P", 4, 6], ["C", 3.5], ["T", -1], ["W", 2], ["G", 2.5], ["P", 4, 4], ["H", [
			[["T", 1], ["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 6]],
		]], ["D", 2, 6], ["G", 2.5], ["P", 4, 10]]},
]


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("W4COUNT_OK: ", what)
	else:
		_fails += 1
		print("W4COUNT_FAIL: ", what)


## All relic ids referenced by a step list, descending into W8 fork branches.
func _relic_ids(steps: Array) -> Array:
	var out: Array = []
	for s in steps:
		var sa: Array = s
		var code := String(sa[0])
		if code == "R" and sa.size() >= 2:
			out.append(String(sa[1]))
		elif code == "H":
			for br in sa[1]:
				out.append_array(_relic_ids(br))
	return out


## Deep value comparison for step tables: nested arrays (W8 fork branch step
## lists) recurse, numbers compare within 1e-6, strings/bools exactly.
func _deep_eq(va, vb) -> bool:
	if va is Array or vb is Array:
		if not (va is Array) or not (vb is Array):
			return false
		if va.size() != vb.size():
			return false
		for i in range(va.size()):
			if not _deep_eq(va[i], vb[i]):
				return false
		return true
	if va is String or vb is String:
		return String(va) == String(vb)
	if va is bool or vb is bool:
		return bool(va) == bool(vb)
	return absf(float(va) - float(vb)) <= 1e-6


## Structural step comparison: same length, same code, args equal (recursive
## for nested W8 fork branch arrays).
func _steps_eq(a: Array, b: Array) -> bool:
	return _deep_eq(a, b)


func _ready() -> void:
	var levels: Array = LevelGen.LEVELS
	_expect(levels.size() == 30, "LEVELS.size()==30 (got %d)" % levels.size())
	_expect(Game.LEVEL_COUNT == 30, "Game.LEVEL_COUNT==30 (got %d)" % Game.LEVEL_COUNT)
	_expect(Game.WORLD_COUNT == 5, "Game.WORLD_COUNT==5 (got %d)" % Game.WORLD_COUNT)
	_expect(Game.PER_WORLD == 6, "Game.PER_WORLD==6 (got %d)" % Game.PER_WORLD)
	_expect(Game.WORLD_COUNT * Game.PER_WORLD == Game.LEVEL_COUNT,
		"WORLD_COUNT*PER_WORLD==LEVEL_COUNT (%d*%d==%d)" % [Game.WORLD_COUNT, Game.PER_WORLD, Game.LEVEL_COUNT])
	_expect(LevelGen.THEMES.size() == 17,
		"THEMES.size()==17 (got %d)" % LevelGen.THEMES.size())

	# Unique names.
	var seen := {}
	var dupes := 0
	for i in range(levels.size()):
		var nm := String(levels[i].get("name", ""))
		if seen.has(nm):
			dupes += 1
			print("W4COUNT_FAIL: duplicate chamber name '%s' at %d and %d" % [nm, seen[nm], i])
		else:
			seen[nm] = i
	_fails += dupes
	_expect(dupes == 0, "all chamber names unique (%d dupes)" % dupes)

	# Per-chamber par/steps/world/theme sanity.
	var bad_par := 0
	var bad_steps := 0
	var bad_world := 0
	var bad_theme := 0
	for i in range(levels.size()):
		var lv: Dictionary = levels[i]
		var par := float(lv.get("par", 0.0))
		var steps: Array = lv.get("steps", [])
		var w: int = int(lv.get("world", -1))
		var th: int = int(lv.get("theme", -1))
		if par <= 0.0:
			bad_par += 1
			print("W4COUNT_FAIL: L%d '%s' par<=0 (%.1f)" % [i, lv.get("name", "?"), par])
		if steps.size() < 6:
			bad_steps += 1
			print("W4COUNT_FAIL: L%d '%s' steps<6 (%d)" % [i, lv.get("name", "?"), steps.size()])
		if w < 0 or w >= Game.WORLD_COUNT:
			bad_world += 1
			print("W4COUNT_FAIL: L%d '%s' world out of range (%d)" % [i, lv.get("name", "?"), w])
		if th < 0 or th >= LevelGen.THEMES.size():
			bad_theme += 1
			print("W4COUNT_FAIL: L%d '%s' theme out of range (%d)" % [i, lv.get("name", "?"), th])
	_expect(bad_par == 0, "every chamber par>0 (%d bad)" % bad_par)
	_expect(bad_steps == 0, "every chamber >=6 steps (%d bad)" % bad_steps)
	_expect(bad_world == 0, "every chamber world in range (%d bad)" % bad_world)
	_expect(bad_theme == 0, "every chamber theme in range (%d bad)" % bad_theme)

	# Relic ids: relic1..relic6, each exactly once (W8: also scans branch steps).
	var relic_counts := {}
	for i in range(levels.size()):
		for rid in _relic_ids(levels[i].get("steps", [])):
			relic_counts[rid] = int(relic_counts.get(rid, 0)) + 1
	var expected_relics := ["relic1", "relic2", "relic3", "relic4", "relic5", "relic6"]
	var bad_relic := 0
	for rid in expected_relics:
		var c := int(relic_counts.get(rid, 0))
		if c != 1:
			bad_relic += 1
			print("W4COUNT_FAIL: relic '%s' referenced %d times (want 1)" % [rid, c])
	for rid in relic_counts:
		if not expected_relics.has(rid):
			bad_relic += 1
			print("W4COUNT_FAIL: unexpected relic id '%s'" % rid)
	_fails += bad_relic
	_expect(bad_relic == 0, "relic1..relic6 each referenced exactly once (%d bad)" % bad_relic)
	_expect(Game.RELICS_NEEDED == 6, "Game.RELICS_NEEDED==6 (got %d)" % Game.RELICS_NEEDED)
	_expect(Game.RELICS_NEEDED == relic_counts.size(),
		"RELICS_NEEDED==distinct relic count (%d==%d)" % [Game.RELICS_NEEDED, relic_counts.size()])

	# Treasure chamber: exactly one, at the last index, last wing.
	var treasure_idx := -1
	var treasure_count := 0
	for i in range(levels.size()):
		if bool(levels[i].get("treasure", false)):
			treasure_count += 1
			treasure_idx = i
	_expect(treasure_count == 1, "exactly one treasure chamber (got %d)" % treasure_count)
	_expect(treasure_idx == levels.size() - 1,
		"treasure chamber is last (idx %d == %d)" % [treasure_idx, levels.size() - 1])
	if treasure_idx >= 0:
		_expect(int(levels[treasure_idx].get("world", -1)) == Game.WORLD_COUNT - 1,
			"treasure chamber in last wing")

	# Original chambers preserved (re-indexed: old 5 -> new 29).
	if levels.size() >= 30:
		for k in range(5):
			var lv: Dictionary = levels[k]
			var nm_ok := String(lv.get("name", "")) == String(ORIG[k]["name"])
			var par_ok := absf(float(lv.get("par", 0.0)) - float(ORIG[k]["par"])) < 1e-6
			var st_ok := _steps_eq(lv.get("steps", []), ORIG[k]["steps"])
			_expect(nm_ok and par_ok and st_ok,
				"original chamber %d '%s' preserved (name=%s par=%s steps=%s)" % [
					k, ORIG[k]["name"], nm_ok, par_ok, st_ok])
		var lv29: Dictionary = levels[29]
		var nm29 := String(lv29.get("name", "")) == String(ORIG[5]["name"])
		var par29 := absf(float(lv29.get("par", 0.0)) - float(ORIG[5]["par"])) < 1e-6
		var st29 := _steps_eq(lv29.get("steps", []), ORIG[5]["steps"])
		_expect(nm29 and par29 and st29,
			"original TREASURE SANCTUM preserved at index 29 (name=%s par=%s steps=%s)" % [
				nm29, par29, st29])

	if _fails == 0:
		print("W4COUNT_PASS")
	else:
		print("W4COUNT_FAIL count=", _fails)
	get_tree().quit(0 if _fails == 0 else 1)