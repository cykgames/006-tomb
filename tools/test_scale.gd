extends Node
## W9 long-course regression test (user 2026-12-23: "太快抵達終點了吧，
## 規模大點，路徑至少要現在的 6 倍").
## For EVERY chamber and EVERY route (main + both fork branches):
##   1. PATH_LEN: built nav path length >= 6x the pre-W9 baseline route
##      length (BASELINE table = the measured route lengths of commit 921d958).
##   2. PREFIX: the shared serpentine prefix covers >= 330 m on its own and
##      carries turns (it is the part that scales every route at once).
##   3. PAR: effective par >= baseline par + 300 s (3-star window still ample).
## Run: Godot --headless --path . res://tools/test_scale.tscn

const SCALE_MIN := 6.0
## Route nav-path lengths (m, rounded) measured on the pre-W9 build
## (921d958): per level [main, upper branch, lower branch].
const BASELINE := [
	[42, 52, 47], [62, 57, 43], [53, 45, 43], [56, 56, 43], [56, 57, 43],
	[48, 45, 43], [52, 56, 48], [48, 59, 45], [53, 56, 48], [66, 57, 45],
	[58, 59, 48], [40, 45, 43], [40, 45, 48], [46, 62, 48], [45, 62, 48],
	[41, 62, 48], [52, 45, 48], [47, 56, 48], [47, 44, 43], [41, 45, 43],
	[42, 44, 43], [41, 45, 45], [36, 44, 43], [57, 44, 43], [52, 45, 48],
	[46, 62, 48], [45, 56, 40], [54, 57, 45], [42, 44, 43], [45, 59, 54],
]

var _fails := 0


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("SCALE_OK: ", what)
	else:
		_fails += 1
		print("SCALE_FAIL: ", what)


func _route_path_len(lg: Node, r: int) -> float:
	var pts: Array = []
	for n in lg.nav:
		var nr: int = int(n.get("route", -1))
		if nr == -1 or nr == r:
			pts.append(n["pos"])
	var d := 0.0
	for i in range(1, pts.size()):
		d += (pts[i] as Vector3).distance_to(pts[i - 1] as Vector3)
	return d


func _steps_len(steps: Array) -> float:
	var acc := 0.0
	for s in steps:
		match String(s[0]):
			"G", "K", "X", "Y", "E", "U":
				acc += float(s[1])
			"P":
				acc += float(s[2])
			"N":
				acc += float(s[2])
			"F":
				acc += 1.2 + 2.2 * (float(int(s[1])) - 1.0) + 1.2
			"T":
				pass
	return acc


func _ready() -> void:
	Game.test_no_save = true
	# 2) Prefix sanity via the real builder (deterministic, no RNG).
	var lg_script: Script = load("res://LevelGen.gd")
	var lg0 := Node3D.new()
	lg0.set_script(lg_script)
	var snake: Array = lg0.call("_snake_steps", 0, 0)
	var slen: float = _steps_len(snake)
	var turns := 0
	for s in snake:
		if String(s[0]) == "T":
			turns += 1
	_expect(slen >= 330.0, "snake prefix covers %.1f m (>= 330)" % slen)
	_expect(turns >= 12, "snake prefix has %d turn steps (>= 12)" % turns)
	lg0.free()

	for lvl in range(Game.LEVEL_COUNT):
		Game.level_index = lvl
		var lg := Node3D.new()
		lg.set_script(lg_script)
		add_child(lg)
		await get_tree().process_frame
		var nm: String = String(lg.cfg["name"])
		var base: Array = BASELINE[lvl]
		for r in range(int(lg.route_count)):
			var ln := _route_path_len(lg, r)
			var b := float(base[r])
			_expect(ln >= SCALE_MIN * b,
				"L%d %s route %d path %.0f m >= %.1fx baseline %.0f m (x%.2f)" % [
					lvl, nm, r, ln, SCALE_MIN, b, ln / b])
		var par: float = float(lg.cfg["par"])
		var par_base: float = float(LevelGen.LEVELS[lvl]["par"])
		_expect(par >= par_base + 290.0,
			"L%d %s par %.0f s covers long course (base %.0f)" % [lvl, nm, par, par_base])
		lg.queue_free()
		await get_tree().process_frame
	if _fails == 0:
		print("SCALE_PASS")
	else:
		print("SCALE_FAIL count=", _fails)
	get_tree().quit(0 if _fails == 0 else 1)
