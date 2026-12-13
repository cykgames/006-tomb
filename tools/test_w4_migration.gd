extends Node
## W4A RED/GREEN save-migration test. The 6-chamber game keyed progress.json
## by chamber index 0-5 (no version field). W4A expands to 30 chambers and
## MOVES the treasure finale: old chamber 5 (TREASURE SANCTUM) becomes new
## chamber 29; old chambers 0-4 keep their indices. Contract under test:
##   - old-format save (keys "0".."5", no version, relics array) remaps on
##     load: 0-4 identity, 5 -> 29; stars/time/coins preserved; relics
##     preserved; version 2 written back to the file
##   - new chamber 5 (SUNKEN COURT) starts fresh (old key 5 not left at 5)
##   - version-2 saves load unchanged (no remap, no rewrite)
##   - guard: keys >= 6 in an old save are dropped (ambiguous)
##   - fresh saves carry "version": 2
## Run: godot --headless --path . res://tools/test_w4_migration.tscn
## Prints W4MIG_OK/W4MIG_FAIL per assertion, then W4MIG_PASS or
## W4MIG_FAIL count=N. Exit code 0 on pass, 1 on fail.

var _fails := 0


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("W4MIG_OK: ", what)
	else:
		_fails += 1
		print("W4MIG_FAIL: ", what)


func _write_save(data: Dictionary) -> void:
	var f := FileAccess.open(Game.SAVE_PATH, FileAccess.WRITE)
	assert(f != null)
	f.store_string(JSON.stringify(data))
	f.close()


func _read_save() -> Dictionary:
	if not FileAccess.file_exists(Game.SAVE_PATH):
		return {}
	var f := FileAccess.open(Game.SAVE_PATH, FileAccess.READ)
	if f == null:
		return {}
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}


func _cleanup() -> void:
	if FileAccess.file_exists(Game.SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Game.SAVE_PATH))
	Game.progress = {"version": Game.SAVE_VERSION}


func _ready() -> void:
	# --- Case 1: old 6-chamber save (keys 0-5, no version) -> remap + v2.
	var old := {"relics": ["relic1", "relic2", "relic3"]}
	for k in range(6):
		# stars = 1 + (k % 4): distinct from remap targets so a no-op load
		# cannot pass by coincidence (old 5 -> new 29 must not sit at 5).
		old[str(k)] = {"stars": 1 + (k % 4), "time": 50.0 + float(k), "coins": k}
	_write_save(old)
	Game.load_progress()
	for k in range(5):
		_expect(Game.stars_for(k) == int(old[str(k)]["stars"]),
			"old key %d -> new %d (stars identity)" % [k, k])
	_expect(Game.stars_for(29) == int(old["5"]["stars"]), "old key 5 -> new 29 (stars)")
	_expect(float(Game.best_for(29).get("time", -1.0)) == 55.0, "old 5 time preserved (55.0)")
	_expect(int(Game.best_for(29).get("coins", -1)) == 5, "old 5 coins preserved (5)")
	_expect(Game.best_for(5).is_empty(), "old key 5 not left behind at new index 5")
	_expect(Game.relics() == ["relic1", "relic2", "relic3"], "relics preserved (3)")
	var saved := _read_save()
	_expect(int(saved.get("version", 0)) == 2, "version 2 written back to file")
	_expect(int(saved.get("29", {}).get("stars", 0)) == int(old["5"]["stars"]),
		"file on disk holds remapped key 29")
	_expect(not saved.has("5"), "file on disk has no stale key 5")

	# --- Case 2: version-2 save loads unchanged (no remap, no rewrite).
	var v2 := {
		"version": 2,
		"relics": ["relic1", "relic2", "relic3", "relic4", "relic5", "relic6"],
		"5": {"stars": 2, "time": 30.0, "coins": 4},
		"29": {"stars": 3, "time": 60.0, "coins": 3},
	}
	_write_save(v2)
	Game.load_progress()
	_expect(Game.stars_for(5) == 2, "v2 save: key 5 stars unchanged")
	_expect(float(Game.best_for(5).get("time", 0.0)) == 30.0, "v2 save: key 5 time unchanged")
	_expect(Game.stars_for(29) == 3, "v2 save: key 29 unchanged")
	_expect(Game.relics().size() == 6, "v2 save: 6 relics intact")
	_expect(_read_save().get("version", 0) == 2, "v2 save: version still 2 after load")

	# --- Case 3: guard - old save with key >= 6 (impossible but guarded): drop.
	var bad := {
		"0": {"stars": 1, "time": 10.0, "coins": 0},
		"7": {"stars": 3, "time": 5.0, "coins": 9},
	}
	_write_save(bad)
	Game.load_progress()
	_expect(Game.stars_for(0) == 1, "guard: valid old key 0 kept")
	_expect(Game.best_for(7).is_empty(), "guard: key 7 (>=6) dropped from old save")
	_expect(Game.best_for(29).is_empty(), "guard: dropped key 7 not remapped anywhere")

	# --- Case 4: fresh save carries version 2.
	_cleanup()
	Game.save_level_result(3, 42.0, 2, 5)
	var fresh := _read_save()
	_expect(int(fresh.get("version", 0)) == 2, "fresh save carries version 2")
	_expect(int(fresh.get("3", {}).get("stars", 0)) == 2, "fresh save result stored")

	_cleanup()
	if _fails == 0:
		print("W4MIG_PASS")
	else:
		print("W4MIG_FAIL count=", _fails)
	get_tree().quit(0 if _fails == 0 else 1)