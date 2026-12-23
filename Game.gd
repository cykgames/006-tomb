extends Node
## Autoload singleton: level index, progress (user://progress.json), unlocks.
## 006-tomb W4A: 30 chambers in 5 wings (5 x 6). Sequential unlock; 6 relics
## gate the treasure finale (chamber 29). Relics persist across chambers in
## progress["relics"].
##
## Save schema version. v1 (6-chamber game): keys "0".."5" = chamber index,
## no version field. v2: 30-chamber indices + "version": 2. The treasure
## finale moved: old chamber 5 (TREASURE SANCTUM) -> new chamber 29; old
## chambers 0-4 keep their indices. Old saves are remapped on load.

const SAVE_PATH := "user://progress.json"
const SAVE_VERSION := 2
const LEVEL_COUNT := 30
const WORLD_COUNT := 5
const PER_WORLD := 6
const RELICS_NEEDED := 6
## The six relic ids scattered across the tomb (chambers 2,3,4,8,14,20).
const RELIC_IDS: Array = ["relic1", "relic2", "relic3", "relic4", "relic5", "relic6"]

var level_index := 0
var headless := false
## W8 multi-route: which route the headless bot follows on fork levels.
## 0 = main route (default), 1..N = fork branches in level-data order.
var bot_route := 0
var progress := {"version": SAVE_VERSION}
## Test-only guard: harness sets true to block all progress writes.
## Default false -> gameplay/save behavior unchanged.
var test_no_save := false


func _ready() -> void:
	headless = DisplayServer.get_name() == "headless"
	load_progress()


func load_progress() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if data is Dictionary:
		if int(data.get("version", 0)) >= SAVE_VERSION:
			progress = data
		else:
			# v1 save (old 6-chamber keys, no version): remap to 30 chambers.
			progress = _migrate_v1(data)
			if not test_no_save:
				_write_progress()


## Remap a v1 (pre-version) progress dict to the v2 30-chamber index space.
## Old key k (0..5): chambers 0-4 keep their index; old chamber 5
## (TREASURE SANCTUM) moved to 29. Keys >= 6 are impossible in the old
## format and dropped. Collisions keep the best of each field (max stars,
## min time, max coins) -- remapping alone is injective, this guards
## hand-edited/merged saves. The relics array is preserved as-is.
func _migrate_v1(data: Dictionary) -> Dictionary:
	var out := {"version": SAVE_VERSION}
	var r = data.get("relics", [])
	if r is Array:
		out["relics"] = r
	for k in data.keys():
		var ks := String(k)
		if not ks.is_valid_int():
			continue
		var old := int(ks)
		if old < 0 or old > 5:
			continue
		var entry = data[k]
		if not (entry is Dictionary):
			continue
		var key := str(29 if old == 5 else old)
		var prev = out.get(key, {})
		if prev is Dictionary and not prev.is_empty():
			entry = {
				"stars": maxi(int(entry.get("stars", 0)), int(prev.get("stars", 0))),
				"time": minf(float(entry.get("time", 1e9)), float(prev.get("time", 1e9))),
				"coins": maxi(int(entry.get("coins", 0)), int(prev.get("coins", 0))),
			}
		out[key] = entry
	return out


func _write_progress() -> void:
	if test_no_save:
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(progress))


func best_for(idx: int) -> Dictionary:
	var r = progress.get(str(idx), {})
	return r if r is Dictionary else {}


func stars_for(idx: int) -> int:
	return int(best_for(idx).get("stars", 0))


func is_unlocked(idx: int) -> bool:
	if idx <= 0:
		return true
	return stars_for(idx - 1) >= 1


func total_stars() -> int:
	var n := 0
	for i in range(LEVEL_COUNT):
		n += stars_for(i)
	return n


## Relics collected across the tomb (distinct ids, persisted).
func relics() -> Array:
	var r = progress.get("relics", [])
	return r if r is Array else []


func relic_count() -> int:
	return relics().size()


func add_relic(id: String) -> bool:
	var r := relics()
	if r.has(id):
		return false
	r.append(id)
	progress["relics"] = r
	_write_progress()
	return true


## Store the best result per level (max stars, min time, max coins).
## Returns true if anything improved.
func save_level_result(idx: int, time: float, stars: int, coins: int) -> bool:
	if test_no_save:
		return false
	var key := str(idx)
	var prev := best_for(idx)
	var improved := false
	var entry := {
		"stars": maxi(stars, int(prev.get("stars", 0))),
		"time": minf(time, float(prev.get("time", 1e9))),
		"coins": maxi(coins, int(prev.get("coins", 0))),
	}
	if prev.is_empty() or entry["stars"] > int(prev.get("stars", 0)) \
			or entry["time"] < float(prev.get("time", 1e9)) \
			or entry["coins"] > int(prev.get("coins", 0)):
		improved = true
	progress[key] = entry
	_write_progress()
	return improved