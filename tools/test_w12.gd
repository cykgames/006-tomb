extends Node
## W12 entertainment + scene-richness test.
## 1. Every chamber builds >=4 landmarks and the weather kind matches its
##    theme family (snow / sand / fireflies / ember_rain / star_motes / "").
## 2. HUD coin streak chains within the window, falls break it, KO counts.
## 3. Enemies patrol before activation, activate on approach, and
##    predators lunge faster than base speed at close range.
## Run: godot --headless --path . res://tools/test_w12.tscn

var _fails := 0


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("W12_OK: ", what)
	else:
		_fails += 1
		print("W12_FAIL: ", what)


func _expected_weather(tname: String) -> String:
	match tname:
		"SNOW", "FROST", "ALPINE":
			return "snow"
		"DESERT", "CANYON":
			return "sand"
		"JUNGLE", "OASIS":
			return "fireflies"
		"VOLCANO":
			return "ember_rain"
		"SPACE", "CYBER":
			return "star_motes"
	return ""


func _ready() -> void:
	Game.test_no_save = true
	# 1. Landmarks + weather across all 30 chambers.
	for lvl in range(Game.LEVEL_COUNT):
		Game.level_index = lvl
		var lg := Node3D.new()
		lg.set_script(load("res://LevelGen.gd"))
		add_child(lg)
		await get_tree().process_frame
		var tname := String(lg.theme["name"])
		_expect(int(lg.landmark_count) >= 4,
			"L%d %s landmark_count=%d (>=4)" % [lvl, lg.cfg["name"], int(lg.landmark_count)])
		_expect(String(lg.weather_kind) == _expected_weather(tname),
			"L%d %s weather=%s (expected %s)" % [lvl, lg.cfg["name"],
				String(lg.weather_kind), _expected_weather(tname)])
		lg.queue_free()
		await get_tree().process_frame
	# 2. HUD streak / KO via the real harness (Player + HUD wired).
	var harness: Node = load("res://tools/level_harness.tscn").instantiate()
	add_child(harness)
	await get_tree().process_frame
	await get_tree().process_frame
	var hud: CanvasLayer = harness.get_node("HUD")
	hud.add_coin()
	hud.add_coin()
	hud.add_coin()
	_expect(int(hud.coins) == 3 and int(hud.streak) == 3,
		"HUD streak chains: coins=%d streak=%d" % [int(hud.coins), int(hud.streak)])
	hud.add_kill()
	_expect(int(hud.kills) == 1, "HUD KO counter: kills=%d" % int(hud.kills))
	hud.add_fall()
	_expect(int(hud.streak) == 0, "HUD fall breaks streak: streak=%d" % int(hud.streak))
	# 3. Enemy patrol / activation / lunge.
	var player: CharacterBody3D = harness.get_node("Player")
	var E = load("res://Enemies.gd")
	player.global_position = Vector3(0, 1.5, -3)
	var wolf: Node3D = E.spawn(harness, "wolf", Vector3(0, 1.0, 20.0), false)
	await get_tree().create_timer(1.0).timeout
	_expect(not bool(wolf.get("active")), "wolf stays inactive at 23 m")
	_expect(Vector2(wolf.global_position.x, wolf.global_position.z).distance_to(Vector2(0, 20)) < 2.5
			and Vector2(wolf.global_position.x, wolf.global_position.z).distance_to(Vector2(0, 20)) > 0.2,
		"wolf patrols around spawn: pos=%s" % str(wolf.global_position))
	player.global_position = wolf.global_position + Vector3(8, 0, 0)
	await get_tree().create_timer(0.4).timeout
	_expect(bool(wolf.get("active")), "wolf activates within 20 m")
	var raptor: Node3D = E.spawn(harness, "raptor", player.global_position + Vector3(4, 0, 0), false)
	var p0: Vector3 = raptor.global_position
	await get_tree().create_timer(0.5).timeout
	var moved := Vector2(raptor.global_position.x - p0.x, raptor.global_position.z - p0.z).length()
	_expect(moved > 3.3, "raptor lunge displacement=%.2f in 0.5 s (>3.3, base would be ~2.9)" % moved)
	if _fails == 0:
		print("W12_PASS")
	else:
		print("W12_FAIL count=", _fails)
	get_tree().quit(0 if _fails == 0 else 1)
