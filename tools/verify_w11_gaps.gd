extends Node
## W11 gap verification (headless): the three items the user asked about
## after the W10 report.
##   A) dinosaurs: worlds 1-4 levels really spawn raptor / trex; boss levels
##      L5/L11/L17 = trex boss, L23/L29 = mummy_lord boss.
##   B) boss killable: mummy_lord (hp 8) takes knife / gun / cannon damage
##      and dies; trex boss (hp 5) dies to knife. (The W10 "unkillable
##      enemy" bug fix must cover bosses too.)
##   C) puzzle levels: inventory -- which are enemy-free and what mechanics
##      they use (lever W / plate A / key J / lockdoor O / door D).
## Run: Godot --headless --path . res://tools/verify_w11_gaps.tscn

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
	await _item_a_dino_pools()
	await _item_b_boss_killable()
	await _item_c_puzzle_inventory()
	print("VERIFY_W11_GAPS ", "PASS" if _fails == 0 else "FAIL count=%d" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)


func _load_level(lvl: int) -> Node3D:
	Game.level_index = lvl
	var lg := Node3D.new()
	lg.set_script(load("res://LevelGen.gd"))
	add_child(lg)
	await get_tree().process_frame
	return lg


## ---------------------------------------------------------------- item A
func _item_a_dino_pools() -> void:
	# Full composition table for all 30 levels.
	var comp := {}          # lvl -> {"kinds": [...], "boss": kind or ""}
	for lvl in range(Game.LEVEL_COUNT):
		var lg := await _load_level(lvl)
		var kinds: Array = []
		var boss_kind := ""
		for e in lg.get("enemies"):
			if not is_instance_valid(e):
				continue
			if bool(e.get("is_boss")):
				boss_kind = String(e.get("kind"))
			else:
				kinds.append(String(e.get("kind")))
		comp[lvl] = {"kinds": kinds, "boss": boss_kind,
			"world": int(lg.cfg.get("world", 0)), "name": String(lg.cfg["name"])}
		lg.queue_free()
		await get_tree().process_frame

	print("---- enemy composition (30 levels) ----")
	for lvl in range(Game.LEVEL_COUNT):
		var c: Dictionary = comp[lvl]
		var boss_txt: String = ("  BOSS=" + c["boss"]) if c["boss"] != "" else ""
		print("  L%-2d w%d %-16s %s%s" % [lvl, c["world"], c["name"], str(c["kinds"]), boss_txt])

	# World pools: raptor must appear in worlds 1-2, trex in worlds 3-4.
	var w12_kinds: Array = []
	var w34_kinds: Array = []
	for lvl in range(Game.LEVEL_COUNT):
		var c: Dictionary = comp[lvl]
		if int(c["world"]) in [1, 2]:
			w12_kinds.append_array(c["kinds"])
		if int(c["world"]) in [3, 4]:
			w34_kinds.append_array(c["kinds"])
	_check(w12_kinds.count("raptor") >= 3,
		"worlds 1-2 spawn raptors (%d raptors across L6-L17)" % w12_kinds.count("raptor"))
	_check(w34_kinds.count("trex") >= 3,
		"worlds 3-4 spawn trex (%d trex across L18-L29)" % w34_kinds.count("trex"))
	# Specific levels the user named.
	_check(comp[9]["kinds"].has("raptor") or comp[9]["boss"] == "trex",
		"L9 %s has a dinosaur (kinds=%s boss=%s)" % [comp[9]["name"], str(comp[9]["kinds"]), comp[9]["boss"]])
	# Boss levels: index % 6 == 5.
	for lvl in [5, 11, 17]:
		_check(comp[lvl]["boss"] == "trex",
			"L%d %s boss = trex (got '%s')" % [lvl, comp[lvl]["name"], comp[lvl]["boss"]])
	for lvl in [23, 29]:
		_check(comp[lvl]["boss"] == "mummy_lord",
			"L%d %s boss = mummy_lord (got '%s')" % [lvl, comp[lvl]["name"], comp[lvl]["boss"]])
	# Every non-puzzle level has enemies; puzzle levels have none.
	var empty_nonpuzzle := 0
	for lvl in range(Game.LEVEL_COUNT):
		var c: Dictionary = comp[lvl]
		if not bool(LevelGen.LEVELS[lvl].get("puzzle", false)):
			if c["kinds"].is_empty() and c["boss"] == "":
				empty_nonpuzzle += 1
	_check(empty_nonpuzzle == 0, "every non-puzzle level has enemies (%d empty)" % empty_nonpuzzle)


## ---------------------------------------------------------------- item B
func _find_boss(level: Node3D) -> Node3D:
	for e in level.get("enemies"):
		if is_instance_valid(e) and bool(e.get("is_boss")):
			return e
	return null


func _knife_hit(player: CharacterBody3D, e: Node3D) -> void:
	# Stand 1.6 m in front of the enemy, face it, reset cooldown, swing.
	player.weapon_idx = 0
	player.position = e.global_position + Vector3(0, 0.2, 1.6)
	player.velocity = Vector3.ZERO
	player.set("_facing", atan2(0.0, 1.6))
	player.set("_atk_cd", 0.0)
	player.attack()


func _item_b_boss_killable() -> void:
	# --- L29 mummy_lord (hp 8): knife / gun / cannon all damage, then dies.
	Game.level_index = 29
	var harness: Node3D = load("res://tools/level_harness.tscn").instantiate()
	add_child(harness)
	await get_tree().process_frame
	var level: Node3D = harness.get_node("LevelGen")
	var player: CharacterBody3D = harness.get_node("Player")
	player.autopilot = false
	player.started = true
	var boss: Node3D = _find_boss(level)
	_check(boss != null, "L29 spawns a boss")
	if boss == null:
		harness.queue_free()
		await get_tree().process_frame
		return
	_check(String(boss.get("kind")) == "mummy_lord", "L29 boss kind = mummy_lord")
	# Bosses get hp x1.5 in Enemies._ready: mummy_lord 8 -> 12.
	_check(int(boss.get("hp")) == 12, "mummy_lord hp = 12 (8 x1.5 boss bonus; got %d)" % int(boss.get("hp")))
	# Freeze the boss so the fight is deterministic (no chase / contact).
	boss.set("speed", 0.0)
	# Knife: 8 -> 7.
	var hp0: int = boss.get("hp")
	_knife_hit(player, boss)
	await get_tree().physics_frame
	var hp1: int = boss.get("hp")
	_check(hp1 == hp0 - 1, "knife damages boss (hp %d -> %d)" % [hp0, hp1])
	# Gun: projectile flies and hits (aim assist snaps to the boss).
	player.weapon_idx = 1
	player.position = boss.global_position + Vector3(0, 0.2, 6.0)
	player.velocity = Vector3.ZERO
	player.set("_facing", atan2(0.0, 6.0))
	player.set("_atk_cd", 0.0)
	player.attack()
	var hp_before_gun: int = boss.get("hp")
	for i in range(40):
		await get_tree().physics_frame
		if boss.get("hp") < hp_before_gun:
			break
	_check(boss.get("hp") < hp_before_gun,
		"gun projectile hits boss (hp %d -> %d)" % [hp_before_gun, boss.get("hp")])
	# Cannon: blast, dmg 3.
	player.weapon_idx = 2
	player.position = boss.global_position + Vector3(0, 0.2, 6.0)
	player.velocity = Vector3.ZERO
	player.set("_facing", atan2(0.0, 6.0))
	player.set("_atk_cd", 0.0)
	var hp_before_cannon: int = boss.get("hp")
	player.attack()
	for i in range(60):
		await get_tree().physics_frame
		if boss.get("hp") < hp_before_cannon:
			break
	_check(boss.get("hp") <= hp_before_cannon - 3,
		"cannon blast hits boss for 3 (hp %d -> %d)" % [hp_before_cannon, boss.get("hp")])
	# Finish it with knife hits -> boss must die and leave the enemies array.
	var guard := 0
	while is_instance_valid(boss) and not bool(boss.get("_dead")) and guard < 20:
		_knife_hit(player, boss)
		await get_tree().physics_frame
		guard += 1
	_check(bool(boss.get("_dead")), "mummy_lord dies after enough hits (guard=%d)" % guard)
	_check(not level.get("enemies").has(boss), "dead boss removed from level.enemies")
	harness.queue_free()
	await get_tree().process_frame

	# --- L5 trex boss (hp 5): knife x5 kills it.
	Game.level_index = 5
	var harness2: Node3D = load("res://tools/level_harness.tscn").instantiate()
	add_child(harness2)
	await get_tree().process_frame
	var level2: Node3D = harness2.get_node("LevelGen")
	var player2: CharacterBody3D = harness2.get_node("Player")
	player2.autopilot = false
	player2.started = true
	var boss2: Node3D = _find_boss(level2)
	_check(boss2 != null and String(boss2.get("kind")) == "trex",
		"L5 boss = trex (hp %d, 5 x1.5 boss bonus)" % (int(boss2.get("hp")) if boss2 != null else -1))
	if boss2 != null:
		boss2.set("speed", 0.0)
		var guard2 := 0
		while is_instance_valid(boss2) and not bool(boss2.get("_dead")) and guard2 < 20:
			_knife_hit(player2, boss2)
			await get_tree().physics_frame
			guard2 += 1
		_check(bool(boss2.get("_dead")), "trex boss dies to knife (guard=%d)" % guard2)
	harness2.queue_free()


## ---------------------------------------------------------------- item C
func _item_c_puzzle_inventory() -> void:
	var puzzle_levels: Array = []
	for lvl in range(Game.LEVEL_COUNT):
		if bool(LevelGen.LEVELS[lvl].get("puzzle", false)):
			puzzle_levels.append(lvl)
	print("---- puzzle level inventory ----")
	for lvl in puzzle_levels:
		var cfg: Dictionary = LevelGen.LEVELS[lvl]
		# Which mechanic step codes does this level use?
		var mech: Array = []
		for s in cfg["steps"]:
			var code := _step_codes(s)
			for c in code:
				if c in ["W", "A", "J", "O", "D"]:
					mech.append(c)
		print("  L%-2d %-16s mechanics=%s" % [lvl, cfg["name"], str(mech)])
		var lg := await _load_level(lvl)
		_check(lg.get("enemies").is_empty(),
			"L%d %s: enemy-free" % [lvl, cfg["name"]])
		lg.queue_free()
		await get_tree().process_frame
	_check(puzzle_levels.size() == 5, "5 puzzle levels: %s" % str(puzzle_levels))


## Recursively collect step codes from one step entry (H = fork of branches).
func _step_codes(s) -> Array:
	if s is Array and s.size() >= 1:
		if s[0] == "H":
			var out: Array = []
			for branch in s[1]:
				for step in branch:
					out.append_array(_step_codes(step))
			return out
		if s[0] is String:
			return [String(s[0])]
	return []