extends Node
## W10 verification harness (headless): items 1, 2, 4, 5, 6.
##   1) two-layer: Z levels have a lower deck the bot can run + climb back
##   2) corner squares: 6x6 pads widen turns (count across all levels)
##   4) weapons: cycle knife/gun/cannon + attack damages/kills enemies
##   5) health packs: >=3 per level, pickup heals
##   6) puzzle levels: enemy-free and bot-clearable
## Item 3 (auto HEAD cam) needs a real display -> verify_w10_cam.gd.
## Run: Godot --headless --path . res://tools/verify_w10.tscn

const Weapons = preload("res://Weapons.gd")

var _fails := 0


func _check(ok: bool, msg: String) -> void:
	if ok:
		print("PASS  ", msg)
	else:
		_fails += 1
		print("FAIL  ", msg)


func _ready() -> void:
	AudioServer.set_bus_mute(0, true)
	Game.test_no_save = true
	await _item1_two_layer()
	await _item2_corners()
	await _item4_weapons()
	await _item5_healthpacks()
	await _item6_puzzle()
	print("VERIFY_W10 ", "PASS" if _fails == 0 else "FAIL count=%d" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)


func _load_level(lvl: int) -> Node3D:
	Game.level_index = lvl
	var lg := Node3D.new()
	lg.set_script(load("res://LevelGen.gd"))
	add_child(lg)
	await get_tree().process_frame
	return lg


func _item1_two_layer() -> void:
	# Structural: every Z level exposes deck points + a deck nav waypoint.
	var z_levels: Array = []
	for lvl in range(Game.LEVEL_COUNT):
		var lg := await _load_level(lvl)
		var dps: Array = lg.get("deck_points")
		if not dps.is_empty():
			z_levels.append(lvl)
			# Deck slab top must match the deck waypoint height (deck_pt.y-0.6).
			var deck_top := (dps[0] as Vector3).y - 0.6
			var deck_ok := false
			for b in lg.get("_boxes"):
				var top: float = (b["min"] as Vector3).y + (b["size"] as Vector3).y
				if absf(top - deck_top) < 0.2:
					deck_ok = true
					break
			_check(deck_ok, "L%d %s: deck slab at y=%.1f (6m drop)" % [lvl, lg.cfg["name"], deck_top])
		lg.queue_free()
		await get_tree().process_frame
	_check(z_levels.size() >= 5, "Z levels with lower deck: %d (%s)" % [
		z_levels.size(), str(z_levels)])
	# Behavioural run A: the autopilot bot on L0 (ENTRANCE) clears the level
	# with no corner deaths. (The bot may legitimately JUMP the drop hole --
	# that is the upper route; the deck route is proven separately in run B.)
	Game.level_index = 0
	var harness: Node3D = load("res://tools/level_harness.tscn").instantiate()
	add_child(harness)
	await get_tree().process_frame
	var level: Node3D = harness.get_node("LevelGen")
	var player: CharacterBody3D = harness.get_node("Player")
	var hud: CanvasLayer = harness.get_node("HUD")
	var finished := {"v": false}
	level.finished.connect(func(_t): finished.v = true)
	var spawn_y: float = level.spawn_point.y
	var sim_t := 0.0
	var cap := float(level.cfg["par"]) + 60.0
	var delta := get_physics_process_delta_time()
	while not finished.v and sim_t < cap:
		await get_tree().physics_frame
		sim_t += delta
	_check(finished.v, "L0 bot clears (sim_t=%.1f)" % sim_t)
	_check(player.position.y >= spawn_y - 3.0,
		"L0 bot ends on upper layer (final_y=%.1f spawn=%.1f)" % [player.position.y, spawn_y])
	_check(hud.falls == 0, "L0 bot falls=%d (no corner deaths)" % hud.falls)
	harness.queue_free()
	await get_tree().process_frame
	# Behavioural run B: deck route. Drop the player onto the lower deck and
	# let the autopilot run it -- it must travel along the deck and mantle
	# back up to the upper layer (proves both layers are playable).
	Game.level_index = 0
	var harness2: Node3D = load("res://tools/level_harness.tscn").instantiate()
	add_child(harness2)
	await get_tree().process_frame
	var level2: Node3D = harness2.get_node("LevelGen")
	var player2: CharacterBody3D = harness2.get_node("Player")
	var dps: Array = level2.get("deck_points")
	_check(not dps.is_empty(), "L0 deck points exist (%d)" % dps.size())
	if dps.is_empty():
		harness2.queue_free()
		return
	var deck_top: float = (dps[0] as Vector3).y - 0.6
	player2.position = dps[0] + Vector3(0, 0.6, 0)
	player2.velocity = Vector3.ZERO
	# Point the autopilot at the deck waypoint so it runs the deck route
	# (deck waypoints are route -1 = always followed).
	var nav2: Array = level2.get("nav")
	var deck_idx := -1
	for i in range(nav2.size()):
		if (nav2[i]["pos"] as Vector3).distance_to(dps[0]) < 0.5:
			deck_idx = i
			break
	_check(deck_idx >= 0, "deck waypoint found in nav (idx=%d)" % deck_idx)
	if deck_idx >= 0:
		player2.set("_nav_idx", deck_idx)
	var start_xz := Vector2(player2.position.x, player2.position.z)
	var max_y := player2.position.y
	var sim_t2 := 0.0
	var cap2 := 40.0
	while sim_t2 < cap2 and player2.position.y < deck_top + 4.0:
		await get_tree().physics_frame
		sim_t2 += delta
		max_y = maxf(max_y, player2.position.y)
	var climbed := max_y - deck_top
	var moved := Vector2(player2.position.x, player2.position.z).distance_to(start_xz)
	_check(climbed >= 4.0, "deck route climbs back up (rise=%.1fm, t=%.1fs)" % [climbed, sim_t2])
	_check(moved >= 3.0, "deck route runs along deck (moved=%.1fm)" % moved)
	harness2.queue_free()
	await get_tree().process_frame


func _item2_corners() -> void:
	# Count 6x6 corner-square pads across all 30 levels.
	var total := 0
	var per_level: Array = []
	for lvl in range(Game.LEVEL_COUNT):
		var lg := await _load_level(lvl)
		var n := 0
		for b in lg.get("_boxes"):
			var s: Vector3 = b["size"]
			if absf(s.x - 6.0) < 0.01 and absf(s.z - 6.0) < 0.01:
				n += 1
		total += n
		per_level.append(n)
		lg.queue_free()
		await get_tree().process_frame
	_check(total >= 30, "6x6 corner squares across 30 levels: %d (min/level=%d)" % [
		total, per_level.min()])


func _item4_weapons() -> void:
	Game.level_index = 0
	var harness: Node3D = load("res://tools/level_harness.tscn").instantiate()
	add_child(harness)
	await get_tree().process_frame
	var level: Node3D = harness.get_node("LevelGen")
	var player: CharacterBody3D = harness.get_node("Player")
	# Freeze the autopilot so the player stays put for the combat checks.
	player.autopilot = false
	player.started = true
	# Cycle: knife -> gun -> cannon -> knife.
	var ids: Array = []
	for i in range(4):
		ids.append(String(Weapons.WEAPONS[player.weapon_idx]["id"]))
		player.cycle_weapon()
	_check(ids == ["knife", "gun", "cannon", "knife"], "weapon cycle: %s" % str(ids))
	# Knife melee: stand 1.6 m in front of an enemy, face it, attack.
	player.weapon_idx = 0
	var enemies: Array = level.get("enemies")
	_check(not enemies.is_empty(), "L0 has enemies (%d)" % enemies.size())
	if enemies.is_empty():
		harness.queue_free()
		return
	var e: Node3D = enemies[0]
	player.position = e.global_position + Vector3(0, 0.2, 1.6)
	player.velocity = Vector3.ZERO
	player.set("_facing", atan2(0.0, 1.6))  # face -Z toward the enemy
	player.set("_atk_cd", 0.0)
	var hp0: int = e.get("hp")
	player.attack()
	await get_tree().physics_frame
	var hp1: int = e.get("hp")
	_check(hp1 < hp0, "knife melee damages enemy (hp %d -> %d)" % [hp0, hp1])
	# Gun: projectile spawns and travels.
	player.weapon_idx = 1
	player.set("_atk_cd", 0.0)
	var n0 := _count_projectiles(level)
	player.attack()
	await get_tree().physics_frame
	var n1 := _count_projectiles(level)
	_check(n1 > n0, "gun spawns projectile (%d -> %d)" % [n0, n1])
	# Cannon: projectile with blast.
	player.weapon_idx = 2
	player.set("_atk_cd", 0.0)
	player.attack()
	await get_tree().physics_frame
	var cannon_ok := false
	for p in _projectile_nodes(level):
		if float(p.get("_blast")) > 1.0:
			cannon_ok = true
	_check(cannon_ok, "cannon spawns blast projectile")
	harness.queue_free()
	await get_tree().process_frame


func _projectile_nodes(level: Node3D) -> Array:
	var out: Array = []
	var PScript := load("res://Projectile.gd")
	for c in level.get_children():
		if c.get_script() == PScript:
			out.append(c)
	return out


func _count_projectiles(level: Node3D) -> int:
	return _projectile_nodes(level).size()


func _item5_healthpacks() -> void:
	# Count packs per level (>=3 everywhere; Z levels get a deck pack too).
	var min_packs := 99
	for lvl in range(Game.LEVEL_COUNT):
		var lg := await _load_level(lvl)
		var packs := get_tree().get_nodes_in_group("healthpack").size()
		min_packs = mini(min_packs, packs)
		lg.queue_free()
		await get_tree().process_frame
	_check(min_packs >= 3, "health packs per level: min=%d (need >=3)" % min_packs)
	# Pickup heals: damage the player, drop a pack on them.
	Game.level_index = 0
	var harness: Node3D = load("res://tools/level_harness.tscn").instantiate()
	add_child(harness)
	await get_tree().process_frame
	var level: Node3D = harness.get_node("LevelGen")
	var player: CharacterBody3D = harness.get_node("Player")
	player.autopilot = false
	player.started = true
	player.set("hp", 2)
	var packs := get_tree().get_nodes_in_group("healthpack")
	_check(not packs.is_empty(), "L0 packs present (%d)" % packs.size())
	if packs.is_empty():
		harness.queue_free()
		return
	var pack: Area3D = packs[0]
	player.position = pack.global_position
	player.velocity = Vector3.ZERO
	for i in range(30):
		await get_tree().physics_frame
		if not is_instance_valid(pack) or pack.get("_taken"):
			break
	_check(player.get("hp") == 3, "pickup heals 2 -> %d" % player.get("hp"))
	_check(not is_instance_valid(pack) or pack.get("_taken"), "pack consumed after pickup")
	harness.queue_free()
	await get_tree().process_frame


func _item6_puzzle() -> void:
	var puzzle_levels: Array = []
	for lvl in range(Game.LEVEL_COUNT):
		if bool(LevelGen.LEVELS[lvl].get("puzzle", false)):
			puzzle_levels.append(lvl)
	_check(puzzle_levels.size() >= 4, "puzzle levels: %d (%s)" % [
		puzzle_levels.size(), str(puzzle_levels)])
	for lvl in puzzle_levels:
		var lg := await _load_level(lvl)
		_check(lg.get("enemies").is_empty(),
			"L%d %s: enemy-free (%d enemies)" % [lvl, lg.cfg["name"], lg.get("enemies").size()])
		lg.queue_free()
		await get_tree().process_frame
	# Bot clears the first puzzle level.
	Game.level_index = puzzle_levels[0]
	var harness: Node3D = load("res://tools/level_harness.tscn").instantiate()
	add_child(harness)
	await get_tree().process_frame
	var level: Node3D = harness.get_node("LevelGen")
	var finished := {"v": false}
	level.finished.connect(func(_t): finished.v = true)
	var sim_t := 0.0
	var cap := float(level.cfg["par"]) + 60.0
	var delta := get_physics_process_delta_time()
	while not finished.v and sim_t < cap:
		await get_tree().physics_frame
		sim_t += delta
	_check(finished.v, "L%d %s puzzle bot-clears (sim_t=%.1f)" % [
		puzzle_levels[0], level.cfg["name"], sim_t])
	harness.queue_free()