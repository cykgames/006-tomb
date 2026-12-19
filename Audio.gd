extends Node
## SFX pool + BGM hookup. SFX streams are CC0 assets (Kenney, see CREDITS.md)
## in res://audio/sfx/. W4C: the old looping bgm.wav is gone; music is
## streamed by the Music autoload (autoload/music.gd), which polls the
## scene + Game.level_index and crossfades menu/wing/theme/treasure tracks.
## start_bgm()/stop_bgm() keep their old signatures for Main.gd
## compatibility: start_bgm nudges the Music poller, stop_bgm is a no-op
## (the poller owns track selection now).

signal sfx_played(sound_name: String)

var _players := {}
var _enabled := true


func _ready() -> void:
	_enabled = DisplayServer.get_name() != "headless"
	for key in ["jump", "land", "coin", "fall", "finish", "bounce", "checkpoint"]:
		var p := AudioStreamPlayer.new()
		p.stream = load("res://audio/sfx/%s.ogg" % key)
		p.volume_db = -15.0  # user 2026-11-20: too loud; -10dB ~= half loudness
		add_child(p)
		_players[key] = p


func play(key: String) -> void:
	if not _enabled:
		return
	var p: AudioStreamPlayer = _players.get(key)
	if p:
		p.play()
	# Ducking hook: the Music autoload lowers music gain while SFX fire.
	sfx_played.emit(key)


func start_bgm() -> void:
	# Music is autoload-driven (poller); just force an immediate refresh so
	# the right track is up as soon as a run starts.
	var music := get_node_or_null("/root/Music")
	if music != null and music.has_method("refresh"):
		music.call("refresh")


func stop_bgm() -> void:
	# No-op: track selection belongs to the Music autoload poller. Kept for
	# signature compatibility with older callers.
	pass