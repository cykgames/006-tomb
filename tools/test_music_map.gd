extends Node
## W4C music map test (headless, no gameplay).
## Asserts:
##   1. /root/Music autoload exists.
##   2. TRACKS has >= 7 entries; menu track and treasure finale track exist.
##   3. track_for_wing(w) for w in 0..4 resolves to a known track, all
##      distinct from each other, from the menu track, and from the
##      treasure track.
##   4. track_for_chamber(i) for all 30 chambers resolves to a known
##      track; the treasure chamber (LevelGen treasure flag) maps to the
##      treasure track; chambers whose theme has a dedicated W1 expansion
##      track (THEME_TRACKS) map to that track; all others map to their
##      wing track.
##   5. No two tracks share identical tempo/scale/waveform params.
## Sweep mode (args after `--`): resolve + play_track menu, every wing and
## the treasure track headless-safely, printing the mapping.
## Run:
##   godot --headless --path . res://tools/test_music_map.tscn
##   godot --headless --path . res://tools/test_music_map.tscn -- sweep
## Prints MUSIC_MAP_TEST_PASS / MUSIC_MAP_TEST_FAIL, exits 0/1.

const WING_COUNT := 5

var _fails := 0


func _fail(msg: String) -> void:
	_fails += 1
	print("FAIL: ", msg)


func _ready() -> void:
	var sweep := "sweep" in OS.get_cmdline_user_args()
	var music := get_node_or_null("/root/Music")
	if music == null:
		_fail("/root/Music autoload missing")
		_finish()
		return
	var tracks: Dictionary = music.TRACKS
	if tracks.size() < 7:
		_fail("track count %d < 7" % tracks.size())
	if not tracks.has(music.MENU_TRACK):
		_fail("menu track '%s' missing" % String(music.MENU_TRACK))
	if not tracks.has(music.TREASURE_TRACK):
		_fail("treasure track '%s' missing" % String(music.TREASURE_TRACK))
	# Wing mapping: distinct, known tracks; no collision with menu/treasure.
	var seen := {}
	for w in WING_COUNT:
		var t: StringName = music.track_for_wing(w)
		if not tracks.has(t):
			_fail("wing %d -> unknown track '%s'" % [w, String(t)])
			continue
		if seen.has(t):
			_fail("wing %d shares track '%s' with wing %d" % [w, String(t), seen[t]])
		seen[t] = w
	if tracks.has(music.MENU_TRACK) and seen.has(music.MENU_TRACK):
		_fail("menu track collides with a wing track")
	if tracks.has(music.TREASURE_TRACK) and seen.has(music.TREASURE_TRACK):
		_fail("treasure track collides with a wing track")
	# Chamber-level resolution across all 30 chambers.
	for i in Game.LEVEL_COUNT:
		var t: StringName = music.track_for_chamber(i)
		if not tracks.has(t):
			_fail("chamber %d -> unknown track '%s'" % [i, String(t)])
			continue
		var cfg: Dictionary = LevelGen.LEVELS[i]
		if bool(cfg.get("treasure", false)):
			if t != music.TREASURE_TRACK:
				_fail("chamber %d is treasure but maps to '%s'" % [i, String(t)])
		else:
			# W1: themes with a dedicated track (THEME_TRACKS) play it;
			# everything else follows the wing track.
			var theme_name := "?"
			var theme_id := int(cfg.get("theme", 0))
			if theme_id >= 0 and theme_id < LevelGen.THEMES.size():
				theme_name = String(LevelGen.THEMES[theme_id].get("name", ""))
			var want: StringName
			if music.THEME_TRACKS.has(theme_name):
				want = music.THEME_TRACKS[theme_name]
			else:
				want = music.track_for_wing(int(cfg.get("world", 0)))
			if t != want:
				_fail("chamber %d maps to '%s', theme %s / wing %d wants '%s'" % [
					i, String(t), theme_name, int(cfg.get("world", 0)), String(want)])
	# Param distinctness: no two tracks identical in tempo/scale/waveforms.
	var sigs := {}
	for tname in tracks:
		var t: Dictionary = tracks[tname]
		var sig := "%s|%s|%s|%s|%s|%s|%s|%s" % [
			t.get("tempo"), t.get("scale"),
			t.get("lead_wave"), t.get("bass_wave"), t.get("arp_wave"),
			t.get("lead_tau"), t.get("bass_tau"), t.get("arp_tau"),
		]
		if sigs.has(sig):
			_fail("tracks '%s' and '%s' have identical params" % [String(tname), String(sigs[sig])])
		sigs[sig] = tname
	if sweep:
		_run_sweep(music)
	_finish()


func _run_sweep(music: Node) -> void:
	print("SWEEP menu -> ", String(music.MENU_TRACK))
	music.play_track(music.MENU_TRACK)
	for w in WING_COUNT:
		var t: StringName = music.track_for_wing(w)
		# Wing label from the first chamber whose world == w (chambers are
		# interleaved across wings in LEVELS, so scan, don't index).
		var wing_name := "?"
		for cfg in LevelGen.LEVELS:
			if int(cfg.get("world", -1)) == w:
				wing_name = String(cfg.get("name", "?"))
				var theme_id := int(cfg.get("theme", 0))
				if theme_id < LevelGen.THEMES.size():
					wing_name += "/" + String(LevelGen.THEMES[theme_id]["name"])
				break
		print("SWEEP wing=", w, " (", wing_name, ") -> ", String(t))
		music.play_track(t)
	print("SWEEP treasure chamber=", Game.LEVEL_COUNT - 1, " -> ", String(music.TREASURE_TRACK))
	music.play_track(music.TREASURE_TRACK)
	print("SWEEP_OK")


func _finish() -> void:
	if _fails == 0:
		print("MUSIC_MAP_TEST_PASS")
		get_tree().quit(0)
	else:
		print("MUSIC_MAP_TEST_FAIL count=", _fails)
		get_tree().quit(1)