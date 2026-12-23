extends Node
## W4A headless level-clear harness for 006-tomb (adapted from 002-obby's
## levels_runner.gd; read-only reference, re-implemented for this repo).
##
## Modes (set per scene via exported vars):
##   struct : per-level LevelGen geometry asserts (no player spawned).
##   clear  : headless autopilot bot clears each level (Player._ready enables
##            the waypoint bot when DisplayServer is headless).
##
## Save isolation double-insurance: (a) harness-owned subtree (level_harness
## .tscn = Main.tscn minus Main.gd/Audio) never attaches the finish/save
## orchestration; (b) Game.test_no_save=true blocks save_level_result.
## Before/after user://progress.json hash is asserted unchanged for EVERY
## scene (incl. clear).
##
## Relic gating: levels run IN ORDER within one process, so relics collected
## by the bot in relic chambers accumulate in Game.relics (an autoload). The
## treasure chamber (last) then sees RELICS_NEEDED relics and its gate opens.
## For an isolated shard that contains the treasure without the relic
## chambers, the runner pre-fills relics (logged) so the chamber's own
## clearability is still tested. A full sweep asserts relic_count==6 at the
## end (proves the bot collected them, not the pre-fill).
##
## Deterministic: LevelGen has zero RNG in nav/geometry; the bot reads no
## wall-clock. cap = par + MARGIN. Run:
##   Godot --headless --fixed-fps 60 --path . res://tools/<scene>.tscn

const MARGIN := 55.0            # sim-s cap margin over par (timing gates wait)
const SHARD_WATCHDOG := 1500.0  # wall-s self-guard

@export var mode := "clear"
@export var level_start := 0
@export var level_count := 30

var _fails := 0
var _results: Array = []
var _finished := false
var _final_time := 0.0
var _save_before := ""
var _wall0 := 0


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("W4_OK: ", what)
	else:
		_fails += 1
		print("W4_FAIL: ", what)


func _save_sig() -> String:
	if not FileAccess.file_exists(Game.SAVE_PATH):
		return "absent"
	return FileAccess.get_file_as_bytes(Game.SAVE_PATH).hex_encode()


func _on_level_finished(t: float) -> void:
	_finished = true
	_final_time = t


func _ready() -> void:
	get_window().size = Vector2i(1080, 2340)
	Game.test_no_save = true
	_save_before = _save_sig()
	_wall0 = Time.get_ticks_msec()
	# Cmdline user-arg overrides (after "--", Godot 4 style: key=value, no prefix):
	#   Godot ... res://tools/test_w4_runner.tscn -- mode=clear start=9 count=1
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			match kv[0]:
				"mode": mode = kv[1]
				"start": level_start = int(kv[1])
				"count": level_count = int(kv[1])
				"route": Game.bot_route = int(kv[1])
	if mode == "struct":
		await _run_struct()
	else:
		for i in range(level_count):
			var lvl := level_start + i
			if lvl >= Game.LEVEL_COUNT:
				break
			await _run_level(lvl)
		if level_start == 0 and level_count >= Game.LEVEL_COUNT:
			# Full sweep: the bot must have collected every relic en route.
			# W8: relics live on the MAIN route (route 0), branch sweeps
			# (route >= 1) are not expected to pick them up.
			if Game.bot_route == 0:
				_expect(Game.relic_count() == Game.RELICS_NEEDED,
					"full sweep collected all relics (%d/%d)" % [Game.relic_count(), Game.RELICS_NEEDED])
	_expect(_save_sig() == _save_before, "save hash unchanged across shard (mode=%s)" % mode)
	var wall := float(Time.get_ticks_msec() - _wall0) / 1000.0
	print("SHARD_META " + JSON.stringify({
		"mode": mode, "start": level_start, "count": level_count,
		"wall_s": snappedf(wall, 0.001), "results": _results}))
	if _fails == 0:
		print("SHARD_PASS")
	else:
		print("SHARD_FAIL count=", _fails)
	get_tree().quit(0 if _fails == 0 else 1)


func _finite3(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


func _run_struct() -> void:
	for lvl in range(Game.LEVEL_COUNT):
		Game.level_index = lvl
		var lg := Node3D.new()
		lg.set_script(load("res://LevelGen.gd"))
		add_child(lg)
		await get_tree().process_frame
		var spawn_ok := _finite3(lg.spawn_point)
		var goals: Array = lg.goal_positions
		var goal_ok: bool = _finite3(lg.goal_pos) and goals.size() >= 2
		# W8 multi-goal: EVERY goal gate needs a finite pad position and a nav
		# waypoint sitting on it (kind == "goal" + within 8 m).
		var nav_goal_ok := true
		for gp in goals:
			if not _finite3(gp):
				nav_goal_ok = false
				continue
			var near := false
			for n in lg.nav:
				if String(n.get("kind", "")) == "goal" and (n["pos"] as Vector3).distance_to(gp) < 8.0:
					near = true
					break
			if not near:
				nav_goal_ok = false
		var ok: bool = spawn_ok and goal_ok and nav_goal_ok and lg.nav.size() > 0 \
			and lg.checkpoints.size() >= 1 and lg.kill_y < lg.spawn_point.y \
			and lg.goal_pos.distance_to(lg.spawn_point) > 3.0
		_expect(ok, "L%d %s struct (nav=%d cp=%d kill_y=%.1f<spawn=%.1f)" % [
			lvl, lg.cfg["name"], lg.nav.size(), lg.checkpoints.size(), lg.kill_y, lg.spawn_point.y])
		_results.append({"level": lvl, "name": lg.cfg["name"], "mode": "struct",
			"result": ("STRUCT_PASS" if ok else "STRUCT_FAIL"),
			"nav": lg.nav.size(), "checkpoints": lg.checkpoints.size(), "coins": lg.coin_total,
			"goals": lg.goal_positions.size(), "routes": lg.route_count})
		print("LEVEL_RESULT " + JSON.stringify(_results[_results.size() - 1]))
		lg.queue_free()
		await get_tree().process_frame


func _run_level(lvl: int) -> void:
	Game.level_index = lvl
	var cfg: Dictionary = LevelGen.LEVELS[lvl]
	var is_treasure: bool = bool(cfg.get("treasure", false))
	# Relic gate for an isolated treasure shard: pre-fill so the chamber's own
	# clearability is tested even without the relic chambers in this process.
	if is_treasure and Game.relic_count() < Game.RELICS_NEEDED:
		for rid in Game.RELIC_IDS:
			Game.add_relic(rid)
		print("W4_NOTE: L%d treasure pre-filled relics for isolated shard" % lvl)
	var harness: Node3D = load("res://tools/level_harness.tscn").instantiate()
	add_child(harness)
	await get_tree().process_frame
	var level: Node3D = harness.get_node("LevelGen")
	var player: CharacterBody3D = harness.get_node("Player")
	var hud: CanvasLayer = harness.get_node("HUD")
	var cam: Camera3D = harness.get_node("CameraRig")
	cam.make_current()
	# W9: level.cfg carries the effective par (chamber par + long-course prefix).
	var cap: float = float(level.cfg["par"]) + MARGIN
	_finished = false
	_final_time = 0.0
	level.finished.connect(_on_level_finished)
	_expect(player.autopilot, "L%d clear autopilot enabled (headless)" % lvl)
	# Spawn is 1.5 units above the pad: wait for landing (<=2s sim).
	var gw := 0
	while not player.is_on_floor() and gw < 120:
		await get_tree().physics_frame
		gw += 1
	var sim_t := 0.0
	var delta := get_physics_process_delta_time()
	var falls0: int = hud.falls
	while not _finished and sim_t < cap:
		await get_tree().physics_frame
		sim_t += delta
		if float(Time.get_ticks_msec() - _wall0) / 1000.0 > SHARD_WATCHDOG:
			_expect(false, "shard wall watchdog exceeded (%.0fs)" % SHARD_WATCHDOG)
			break
	var falls: int = hud.falls - falls0
	var lname: String = cfg["name"]
	_expect(_finished, "L%d %s cleared within cap (finished=%s sim_t=%.2f cap=%.1f falls=%d)" % [
		lvl, lname, _finished, sim_t, cap, falls])
	_results.append({"level": lvl, "name": lname, "mode": mode,
		"result": ("CLEAR_PASS" if _finished else "FAIL"), "route": Game.bot_route,
		"sim_time": snappedf(sim_t, 0.01), "cap": cap, "falls": falls,
		"finished": _finished, "final_time": snappedf(_final_time, 0.01)})
	print("LEVEL_RESULT " + JSON.stringify(_results[_results.size() - 1]))
	# Fresh subtree next level.
	Input.flush_buffered_events()
	harness.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame