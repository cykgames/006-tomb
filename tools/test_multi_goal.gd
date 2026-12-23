extends Node
## W8 multi-route regression test (user 2026-12-23: "多點目標，任一路線達成
## 都算數"). For EVERY chamber:
##   1. STATIC: >= 2 goal targets, route_count == goal_positions.size().
##   2. STRUCT: one GoalArea gate per goal (meta route_coins present), goals
##      spaced apart, vertical variety (an upper AND a lower goal exist --
##      the user also asked for up/down routes).
##   3. GEOMETRY: pads of DIFFERENT routes never overlap in XZ (the shared
##      prefix vs main corner is the normal L-turn and exempt).
##   4. LOGIC: entering ANY gate emits finished() exactly once and reports
##      that gate's own route coin total (all-coins star per route).
## Save-safe: Game.test_no_save = true, no progress file writes.
## Run: Godot --headless --path . res://tools/test_multi_goal.tscn

var _fails := 0
var _emitted: Array = []


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("MGOAL_OK: ", what)
	else:
		_fails += 1
		print("MGOAL_FAIL: ", what)


func _gate_areas(lg: Node) -> Array:
	var out: Array = []
	for c in lg.get_children():
		if c is Area3D and c.has_meta("route_coins"):
			out.append(c)
	return out


func _on_finished_cb(t: float) -> void:
	_emitted.append(t)


func _xz_overlap(a: Dictionary, b: Dictionary) -> float:
	var amin: Vector3 = a["min"]
	var asz: Vector3 = a["size"]
	var bmin: Vector3 = b["min"]
	var bsz: Vector3 = b["size"]
	var ox := minf(amin.x + asz.x, bmin.x + bsz.x) - maxf(amin.x, bmin.x)
	var oz := minf(amin.z + asz.z, bmin.z + bsz.z) - maxf(amin.z, bmin.z)
	if ox <= 0.0 or oz <= 0.0:
		return 0.0
	return ox * oz


## First CollisionShape3D anywhere under a node (global transform aware).
func _first_shape(n: Node) -> CollisionShape3D:
	for c in n.get_children():
		if c is CollisionShape3D:
			return c
		var sub := _first_shape(c)
		if sub != null:
			return sub
	return null


func _has_kill_area(n: Node) -> bool:
	if n is Area3D and n.is_in_group("lava"):
		return true
	for c in n.get_children():
		if _has_kill_area(c):
			return true
	return false


## World AABB [min, max] of the node's first collision shape (empty = none).
func _node_aabb(n: Node) -> Array:
	var cs := _first_shape(n)
	if cs == null:
		return []
	var sh = cs.shape
	var origin: Vector3 = cs.global_position
	if sh is BoxShape3D:
		var sz: Vector3 = sh.size
		return [origin - sz / 2.0, origin + sz / 2.0]
	if sh is SphereShape3D:
		var r: float = sh.radius
		return [origin - Vector3(r, r, r), origin + Vector3(r, r, r)]
	if sh is CapsuleShape3D:
		var r2: float = sh.radius
		var h: float = sh.height
		return [origin - Vector3(r2, h / 2.0, r2), origin + Vector3(r2, h / 2.0, r2)]
	return []


func _ready() -> void:
	Game.test_no_save = true
	# Pre-fill relics so the treasure finale's relic gate stays open for the
	# per-gate logic check (in-memory only: test_no_save blocks disk writes).
	for rid in Game.RELIC_IDS:
		Game.add_relic(rid)
	var dummy := Node3D.new()
	dummy.add_to_group("player")
	add_child(dummy)
	for lvl in range(Game.LEVEL_COUNT):
		Game.level_index = lvl
		var lg := Node3D.new()
		lg.set_script(load("res://LevelGen.gd"))
		add_child(lg)
		await get_tree().process_frame
		var nm: String = String(lg.cfg["name"])
		var goals: Array = lg.goal_positions
		# 1. Static counts.
		_expect(goals.size() >= 2, "L%d %s has %d goal targets (>=2)" % [lvl, nm, goals.size()])
		_expect(int(lg.route_count) == goals.size(),
			"L%d %s route_count==goals (%d==%d)" % [lvl, nm, lg.route_count, goals.size()])
		# 2. Gates + spacing + vertical variety.
		var gates := _gate_areas(lg)
		_expect(gates.size() == goals.size(),
			"L%d %s GoalArea gates == goals (%d==%d)" % [lvl, nm, gates.size(), goals.size()])
		var ymin := INF
		var ymax := -INF
		for gp in goals:
			ymin = minf(ymin, (gp as Vector3).y)
			ymax = maxf(ymax, (gp as Vector3).y)
		_expect(ymax > ymin + 1.0,
			"L%d %s has up+down goals (y %.1f .. %.1f)" % [lvl, nm, ymin, ymax])
		var min_sep := INF
		for i in range(goals.size()):
			for j in range(i + 1, goals.size()):
				min_sep = minf(min_sep, (goals[i] as Vector3).distance_to(goals[j] as Vector3))
		_expect(min_sep >= 4.0, "L%d %s goals spaced apart (min %.1f m)" % [lvl, nm, min_sep])
		# Every goal sits on a nav waypoint of kind "goal".
		var nav_ok := true
		for gp in goals:
			var near := false
			for n in lg.nav:
				if String(n.get("kind", "")) == "goal" and (n["pos"] as Vector3).distance_to(gp as Vector3) < 1.5:
					near = true
					break
			if not near:
				nav_ok = false
		_expect(nav_ok, "L%d %s every goal has a goal nav waypoint" % [lvl, nm])
		# 3. Cross-route pad overlap (XZ). Shared prefix (-1) vs main (0) is
		# the normal L-corner and exempt; everything else must be disjoint.
		var boxes: Array = lg._boxes
		var worst := 0.0
		var worst_desc := ""
		for i in range(boxes.size()):
			var ra: int = int(boxes[i].get("route", -1))
			for j in range(i + 1, boxes.size()):
				var rb: int = int(boxes[j].get("route", -1))
				if ra == rb:
					continue
				if (ra == -1 and rb == 0) or (ra == 0 and rb == -1):
					continue
				var area := _xz_overlap(boxes[i], boxes[j])
				if area > worst:
					worst = area
					worst_desc = "routes %d/%d at %s / %s" % [ra, rb, boxes[i]["min"], boxes[j]["min"]]
		_expect(worst <= 0.01, "L%d %s no cross-route pad overlap (worst %.2f %s)" % [
			lvl, nm, worst, worst_desc])
		# 3b. Cross-route HAZARD overlap. Kill zones (group "lava": spikes,
		# lava, blade/gas/flood/scythe volumes) are 10 m wide, far bigger than
		# their pad: a branch pad passing beside another route's kill strip
		# kills the player standing on it (found on L0 lower branch). Solid
		# dynamic bodies (crumble/sand/mover/door/pillar/...) must not cut
		# through another route's pad either.
		var haz_bad := ""
		for c in lg.get_children():
			if not c.has_meta("route"):
				continue
			var rc: int = int(c.get_meta("route"))
			var ab := _node_aabb(c)
			if ab.is_empty():
				continue
			var is_kill := _has_kill_area(c)
			if not is_kill and c is Area3D:
				continue  # pickup/trigger volumes (coin, relic, goal, lever)
			var hmn: Vector3 = ab[0]
			var hmx: Vector3 = ab[1]
			for j in range(boxes.size()):
				var rb: int = int(boxes[j].get("route", -1))
				if rb == rc:
					continue
				if (rc == -1 and rb == 0) or (rc == 0 and rb == -1):
					continue
				var bmn: Vector3 = boxes[j]["min"]
				var bsz: Vector3 = boxes[j]["size"]
				var ox := minf(hmx.x, bmn.x + bsz.x) - maxf(hmn.x, bmn.x)
				var oz := minf(hmx.z, bmn.z + bsz.z) - maxf(hmn.z, bmn.z)
				if ox <= 0.01 or oz <= 0.01:
					continue
				var pad_top: float = bmn.y + bsz.y
				if is_kill:
					# a player standing on the pad occupies [pad_top, pad_top+1.8]
					if hmx.y > pad_top - 0.2 and hmn.y < pad_top + 1.8:
						haz_bad = "kill r%d '%s' vol y[%.1f,%.1f] vs pad r%d top %.1f at %s" % [
							rc, c.name, hmn.y, hmx.y, rb, pad_top, bmn]
				else:
					if hmx.y > bmn.y + 0.05 and hmn.y < pad_top - 0.05:
						haz_bad = "solid r%d '%s' y[%.1f,%.1f] vs pad r%d top %.1f at %s" % [
							rc, c.name, hmn.y, hmx.y, rb, pad_top, bmn]
		_expect(haz_bad == "", "L%d %s no cross-route hazard overlap (%s)" % [lvl, nm, haz_bad])
		# 4. Entering ANY gate finishes with that gate's own route coins.
		_emitted.clear()
		lg.finished.connect(_on_finished_cb)
		var ok_all := true
		for i in range(gates.size()):
			lg._finish_emitted = false
			lg.active_route_coins = -1
			var before := _emitted.size()
			lg._on_goal_entered(dummy, gates[i])
			var coins_ok := int(lg.active_route_coins) == int(lg.goal_route_coins[i])
			var helper_ok := int(lg.coins_for_route_at(lg.goal_positions[i])) == int(lg.goal_route_coins[i])
			if _emitted.size() != before + 1 or not coins_ok or not helper_ok:
				ok_all = false
				print("MGOAL_DETAIL: L%d gate %d emitted=%d active=%d want=%d helper=%d" % [
					lvl, i, _emitted.size() - before, lg.active_route_coins,
					lg.goal_route_coins[i], lg.coins_for_route_at(lg.goal_positions[i])])
		_expect(ok_all, "L%d %s every gate finishes once with its own route coins" % [lvl, nm])
		lg.queue_free()
		await get_tree().process_frame
	if _fails == 0:
		print("MULTIGOAL_PASS")
	else:
		print("MULTIGOAL_FAIL count=", _fails)
	get_tree().quit(0 if _fails == 0 else 1)
