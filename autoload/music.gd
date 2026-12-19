extends Node
## Asset music for 006-tomb: fifteen looping tracks (CC0 / OGA-BY 3.0), one
## per wing / theme / finale. Replaces the old procedural AudioStreamGenerator
## chiptune synthesiser with real OGG assets (see CREDITS.md for sources).
##
## TRACKS keeps the full recipe for every track (tools/test_music_map.gd
## asserts the tempo/scale/waveform params stay distinct) plus an "ogg" field
## naming the streamed asset. The synth no longer reads the recipe; it is kept
## as musical metadata and as the distinctness contract the test pins.
##
## Track selection is automatic via a poller: Main.tscn resolves the current
## chamber through track_for_chamber(Game.level_index); other scenes get the
## menu tune. SFX duck the music through the Audio node's `sfx_played` signal.
## The music volume setting is persisted in user://tomb_music.cfg.
##
## Headless safety: when DisplayServer is headless no AudioStreamPlayer is
## created and nothing is pushed to a device; the mapping logic still runs so
## tools/test_music_map can verify track resolution.
##
## Wing moods (LevelGen wings + chamber names):
##  - menu_theme:       calm, welcoming (menus / level select).
##  - tomb_theme:       wing 0 THE TOMB — mysterious.
##  - crypt_theme:      wing 1 THE CRYPT — eerie, sparse.
##  - oasis_theme:      wing 2 THE OASIS — bright, adventurous.
##  - sky_theme:        wing 3 THE SKY VAULT — airy.
##  - abyss_theme:      wing 4 THE ABYSS — driving, dark.
##  - treasure_finale:  chamber 29 TREASURE SANCTUM — triumphant fanfare.
##  - skycity/snow/desert/space/cyber/alpine/jungle/grandhall: W1 theme tracks.

const CROSSFADE_SECONDS := 0.7
const FADE_FLOOR_DB := -40.0
## Master music volume floor for fades; the audible level is music_volume_db.
const FADE_SPEED_DB := 45.7
## How far the music dips (dB) while a sound effect plays. The old synth
## ducked by a linear gain of 0.5 (~-6 dB); same audible effect here.
const DUCK_DIP_DB := -6.0
## Duck recovery speed, dB per second (old: linear 0.5 -> 1.0 in ~0.33 s).
const DUCK_RECOVER_DB := 18.0
const POLL_INTERVAL := 0.25
const SAVE_PATH := "user://tomb_music.cfg"
const SAVE_SECTION := "audio"
const SAVE_KEY_VOLUME := "music_volume_db"
const DEFAULT_VOLUME_DB := -8.0

const MENU_TRACK := &"menu_theme"
const TREASURE_TRACK := &"treasure_finale"
## Wing order matches LevelGen wings: 0 THE TOMB, 1 THE CRYPT,
## 2 THE OASIS, 3 THE SKY VAULT, 4 THE ABYSS.
const WING_TRACKS: Array[StringName] = [
	&"tomb_theme", &"crypt_theme", &"oasis_theme", &"sky_theme",
	&"abyss_theme",
]

## W1 theme expansion: chambers whose LevelGen theme has a dedicated track
## play that track instead of their wing track (treasure still wins).
const THEME_TRACKS: Dictionary = {
	&"SKYCITY": &"skycity_theme",
	&"SNOW": &"snow_theme",
	&"DESERT": &"desert_theme",
	&"SPACE": &"space_theme",
	&"CYBER": &"cyber_theme",
	&"ALPINE": &"alpine_theme",
	&"JUNGLE": &"jungle_theme",
	&"GRANDHALL": &"grandhall_theme",
}

## Track recipes. Each keeps its original synth recipe (tempo/scale/waveform/
## tau — pinned distinct by tools/test_music_map.gd) plus an "ogg" field naming
## the streamed asset. Wave codes: 0 square, 1 triangle, 2 saw, 3 sine.
static var TRACKS: Dictionary = {
	&"menu_theme": {
		"tempo": 84.0, "scale": "dorian", "root": 62,
		"progression": [0, 5, 3, 4],
		"lead_wave": 1, "lead_tau": 0.9, "lead_amp": 0.12,
		"lead_oct": 0, "lead_seed": 31, "lead_density": 0.4,
		"bass_wave": 3, "bass_tau": 0.8, "bass_amp": 0.15, "bass_oct": -1,
		"arp_wave": 1, "arp_tau": 0.3, "arp_amp": 0.0, "arp_oct": 1, "arp_rate": 0,
		"drums": "....h.......h...",
		"ogg": "res://audio/bgm/menu_theme.ogg",
	},
	&"tomb_theme": {
		"tempo": 96.0, "scale": "minor", "root": 57,
		"progression": [0, 0, 5, 4],
		"lead_wave": 0, "lead_tau": 0.35, "lead_amp": 0.13,
		"lead_oct": 0, "lead_seed": 47, "lead_density": 0.5,
		"bass_wave": 2, "bass_tau": 0.7, "bass_amp": 0.16, "bass_oct": -1,
		"arp_wave": 1, "arp_tau": 0.5, "arp_amp": 0.04, "arp_oct": 1, "arp_rate": 4,
		"drums": "k...h...k..h....",
		"ogg": "res://audio/bgm/tomb_theme.ogg",
	},
	&"crypt_theme": {
		"tempo": 70.0, "scale": "phrygian", "root": 52,
		"progression": [0, 0, 1, 0],
		"lead_wave": 2, "lead_tau": 1.4, "lead_amp": 0.10,
		"lead_oct": 0, "lead_seed": 59, "lead_density": 0.3,
		"bass_wave": 3, "bass_tau": 1.2, "bass_amp": 0.17, "bass_oct": -2,
		"arp_wave": 1, "arp_tau": 0.6, "arp_amp": 0.0, "arp_oct": 1, "arp_rate": 0,
		"drums": "k.......s.......",
		"ogg": "res://audio/bgm/crypt_theme.ogg",
	},
	&"oasis_theme": {
		"tempo": 120.0, "scale": "major", "root": 55,
		"progression": [0, 4, 5, 3],
		"lead_wave": 0, "lead_tau": 0.28, "lead_amp": 0.14,
		"lead_oct": 0, "lead_seed": 71, "lead_density": 0.7,
		"bass_wave": 0, "bass_tau": 0.22, "bass_amp": 0.17, "bass_oct": -1,
		"arp_wave": 0, "arp_tau": 0.12, "arp_amp": 0.06, "arp_oct": 1, "arp_rate": 2,
		"drums": "k.h.s.h.k.h.s.h.",
		"ogg": "res://audio/bgm/oasis_theme.ogg",
	},
	&"sky_theme": {
		"tempo": 88.0, "scale": "lydian", "root": 60,
		"progression": [0, 4, 5, 3],
		"lead_wave": 3, "lead_tau": 1.0, "lead_amp": 0.12,
		"lead_oct": 1, "lead_seed": 83, "lead_density": 0.45,
		"bass_wave": 3, "bass_tau": 0.9, "bass_amp": 0.14, "bass_oct": -1,
		"arp_wave": 3, "arp_tau": 0.4, "arp_amp": 0.05, "arp_oct": 2, "arp_rate": 2,
		"drums": "....h...h...h...",
		"ogg": "res://audio/bgm/sky_theme.ogg",
	},
	&"abyss_theme": {
		"tempo": 142.0, "scale": "harmonic_minor", "root": 53,
		"progression": [0, 0, 3, 4],
		"lead_wave": 2, "lead_tau": 0.3, "lead_amp": 0.13,
		"lead_oct": 0, "lead_seed": 97, "lead_density": 0.65,
		"bass_wave": 2, "bass_tau": 0.3, "bass_amp": 0.18, "bass_oct": -1,
		"arp_wave": 0, "arp_tau": 0.1, "arp_amp": 0.05, "arp_oct": 1, "arp_rate": 1,
		"drums": "k.h.s.h.k.k.s.h.",
		"ogg": "res://audio/bgm/abyss_theme.ogg",
	},
	&"treasure_finale": {
		"tempo": 126.0, "scale": "major", "root": 70,
		"progression": [0, 3, 4, 0],
		"lead_wave": 0, "lead_tau": 0.4, "lead_amp": 0.15,
		"lead_oct": 1, "lead_seed": 101, "lead_density": 0.75,
		"bass_wave": 1, "bass_tau": 0.35, "bass_amp": 0.17, "bass_oct": 0,
		"arp_wave": 1, "arp_tau": 0.25, "arp_amp": 0.07, "arp_oct": 2, "arp_rate": 2,
		"drums": "k.h.s.h.k.h.s.hh",
		"ogg": "res://audio/bgm/treasure_finale.ogg",
	},
	# --- W1 theme expansion tracks (one per new theme) ---
	&"skycity_theme": {
		"tempo": 104.0, "scale": "lydian", "root": 67,
		"progression": [0, 4, 5, 3],
		"lead_wave": 3, "lead_tau": 0.8, "lead_amp": 0.12,
		"lead_oct": 1, "lead_seed": 113, "lead_density": 0.5,
		"bass_wave": 3, "bass_tau": 0.7, "bass_amp": 0.14, "bass_oct": -1,
		"arp_wave": 1, "arp_tau": 0.25, "arp_amp": 0.05, "arp_oct": 2, "arp_rate": 2,
		"drums": "....h...h.k.h...",
		"ogg": "res://audio/bgm/skycity_theme.ogg",
	},
	&"snow_theme": {
		"tempo": 72.0, "scale": "minor", "root": 58,
		"progression": [0, 5, 3, 4],
		"lead_wave": 1, "lead_tau": 1.3, "lead_amp": 0.11,
		"lead_oct": 1, "lead_seed": 127, "lead_density": 0.35,
		"bass_wave": 3, "bass_tau": 1.1, "bass_amp": 0.15, "bass_oct": -1,
		"arp_wave": 3, "arp_tau": 0.5, "arp_amp": 0.04, "arp_oct": 2, "arp_rate": 4,
		"drums": "k.......h.......",
		"ogg": "res://audio/bgm/snow_theme.ogg",
	},
	&"desert_theme": {
		"tempo": 112.0, "scale": "phrygian", "root": 55,
		"progression": [0, 1, 0, 6],
		"lead_wave": 0, "lead_tau": 0.3, "lead_amp": 0.13,
		"lead_oct": 0, "lead_seed": 131, "lead_density": 0.6,
		"bass_wave": 2, "bass_tau": 0.25, "bass_amp": 0.16, "bass_oct": -1,
		"arp_wave": 0, "arp_tau": 0.15, "arp_amp": 0.05, "arp_oct": 1, "arp_rate": 2,
		"drums": "k.h.k.h.k.h.s.h.",
		"ogg": "res://audio/bgm/desert_theme.ogg",
	},
	&"space_theme": {
		"tempo": 90.0, "scale": "dorian", "root": 48,
		"progression": [0, 3, 4, 3],
		"lead_wave": 3, "lead_tau": 1.5, "lead_amp": 0.10,
		"lead_oct": 0, "lead_seed": 137, "lead_density": 0.3,
		"bass_wave": 2, "bass_tau": 1.0, "bass_amp": 0.16, "bass_oct": -2,
		"arp_wave": 1, "arp_tau": 0.6, "arp_amp": 0.04, "arp_oct": 1, "arp_rate": 4,
		"drums": "k......h......h.",
		"ogg": "res://audio/bgm/space_theme.ogg",
	},
	&"cyber_theme": {
		"tempo": 138.0, "scale": "harmonic_minor", "root": 51,
		"progression": [0, 0, 5, 4],
		"lead_wave": 2, "lead_tau": 0.25, "lead_amp": 0.13,
		"lead_oct": 1, "lead_seed": 139, "lead_density": 0.7,
		"bass_wave": 0, "bass_tau": 0.2, "bass_amp": 0.17, "bass_oct": -1,
		"arp_wave": 0, "arp_tau": 0.08, "arp_amp": 0.06, "arp_oct": 1, "arp_rate": 1,
		"drums": "k.h.s.h.k.h.s.kh",
		"ogg": "res://audio/bgm/cyber_theme.ogg",
	},
	&"alpine_theme": {
		"tempo": 96.0, "scale": "major", "root": 63,
		"progression": [0, 4, 3, 5],
		"lead_wave": 1, "lead_tau": 0.9, "lead_amp": 0.12,
		"lead_oct": 1, "lead_seed": 149, "lead_density": 0.45,
		"bass_wave": 1, "bass_tau": 0.8, "bass_amp": 0.14, "bass_oct": -1,
		"arp_wave": 3, "arp_tau": 0.35, "arp_amp": 0.05, "arp_oct": 2, "arp_rate": 2,
		"drums": "k...h...s...h...",
		"ogg": "res://audio/bgm/alpine_theme.ogg",
	},
	&"jungle_theme": {
		"tempo": 118.0, "scale": "major", "root": 60,
		"progression": [0, 3, 4, 5],
		"lead_wave": 0, "lead_tau": 0.3, "lead_amp": 0.13,
		"lead_oct": 0, "lead_seed": 151, "lead_density": 0.65,
		"bass_wave": 1, "bass_tau": 0.3, "bass_amp": 0.16, "bass_oct": -1,
		"arp_wave": 1, "arp_tau": 0.12, "arp_amp": 0.05, "arp_oct": 1, "arp_rate": 2,
		"drums": "k.h.h.k.h.h.s.h.",
		"ogg": "res://audio/bgm/jungle_theme.ogg",
	},
	&"grandhall_theme": {
		"tempo": 84.0, "scale": "major", "root": 65,
		"progression": [0, 5, 3, 4],
		"lead_wave": 2, "lead_tau": 1.1, "lead_amp": 0.11,
		"lead_oct": 1, "lead_seed": 157, "lead_density": 0.4,
		"bass_wave": 3, "bass_tau": 0.9, "bass_amp": 0.15, "bass_oct": -1,
		"arp_wave": 1, "arp_tau": 0.4, "arp_amp": 0.05, "arp_oct": 2, "arp_rate": 4,
		"drums": "k.......s.......",
		"ogg": "res://audio/bgm/grandhall_theme.ogg",
	},
}

## Master music volume in dB, persisted in user://tomb_music.cfg.
var music_volume_db: float = DEFAULT_VOLUME_DB:
	set(value):
		music_volume_db = clampf(value, FADE_FLOOR_DB, 6.0)
		if not _headless and not _players.is_empty() and _players[_active_idx].playing:
			_players[_active_idx].volume_db = music_volume_db
		if not _loading_volume:
			_save_volume()

var _players: Array[AudioStreamPlayer] = []
## Index of the audible (or fading-in) player.
var _active_idx := 0
## Name of the track currently loaded, for the "already playing" check.
var _current: StringName = &""
## Current duck offset in dB (0 = no duck); recovers toward 0 in _process.
var _duck_db := 0.0
## Set while stop_music() fades the active player out.
var _stopping := false
var _loading_volume: bool = false
var _headless: bool = false
var _poll_t: float = 0.0
var _audio: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_headless = DisplayServer.get_name() == "headless"
	_load_volume()
	if not _headless:
		for i in 2:
			var p := AudioStreamPlayer.new()
			p.volume_db = FADE_FLOOR_DB
			add_child(p)
			_players.append(p)


func _process(delta: float) -> void:
	# Scene/level poller: Game.gd has no signals and is not edited, so the
	# current track is derived from the scene path + Game.level_index.
	_poll_t += delta
	if _poll_t >= POLL_INTERVAL:
		_poll_t = 0.0
		_update_target()
	_ensure_audio_hook()
	# Duck recovery.
	if _duck_db < 0.0:
		_duck_db = minf(0.0, _duck_db + delta * DUCK_RECOVER_DB)
	if _headless or _players.is_empty():
		return
	if _stopping:
		var sp := _players[_active_idx]
		if sp.playing:
			sp.volume_db = maxf(FADE_FLOOR_DB, sp.volume_db - delta * FADE_SPEED_DB)
			if sp.volume_db <= FADE_FLOOR_DB:
				sp.stop()
				_stopping = false
		else:
			_stopping = false
		return
	var p := _players[_active_idx]
	var target := music_volume_db + _duck_db
	if p.playing and p.volume_db < target:
		p.volume_db = minf(target, p.volume_db + delta * FADE_SPEED_DB)
	var other := _players[1 - _active_idx]
	if other.playing:
		other.volume_db = maxf(FADE_FLOOR_DB, other.volume_db - delta * FADE_SPEED_DB)
		if other.volume_db <= FADE_FLOOR_DB:
			other.stop()


func exit_tree() -> void:
	for p in _players:
		if p.playing:
			p.stop()


## Starts [param track_name], crossfading from whatever is playing. In
## headless mode only the mapping state is updated (no device playback).
func play_track(track_name: StringName) -> void:
	if not TRACKS.has(track_name):
		push_warning("Music: unknown track '%s'." % String(track_name))
		return
	if track_name == _current and not _headless \
			and not _players.is_empty() and _players[_active_idx].playing:
		return
	_current = track_name
	if _headless:
		return
	var ogg := String(TRACKS[track_name].get("ogg", ""))
	if ogg.is_empty() or not ResourceLoader.exists(ogg):
		push_warning("Music: missing track file '%s'." % ogg)
		return
	var stream := load(ogg) as AudioStreamOggVorbis
	if stream == null:
		push_warning("Music: '%s' is not an OggVorbis stream." % ogg)
		return
	_stopping = false
	var next := 1 - _active_idx
	var new_p := _players[next]
	new_p.stream = stream
	new_p.volume_db = FADE_FLOOR_DB
	new_p.play()
	_active_idx = next
	_duck_db = 0.0


## Stops the music with a short fade.
func stop_music(fade: bool = true) -> void:
	_current = &""
	if _headless or _players.is_empty():
		return
	var p := _players[_active_idx]
	if not p.playing:
		return
	if not fade:
		p.stop()
		return
	_stopping = true


## Track for wing [param w] (clamped to the known wings).
func track_for_wing(w: int) -> StringName:
	return WING_TRACKS[clampi(w, 0, WING_TRACKS.size() - 1)]


## Track for chamber [param idx]: the treasure finale chamber (LevelGen
## "treasure" flag) gets the dedicated finale track; chambers whose theme
## has a dedicated W1 expansion track (THEME_TRACKS) play that track;
## everything else follows its wing.
func track_for_chamber(idx: int) -> StringName:
	var i := clampi(idx, 0, LevelGen.LEVELS.size() - 1)
	var cfg: Dictionary = LevelGen.LEVELS[i]
	if bool(cfg.get("treasure", false)):
		return TREASURE_TRACK
	var theme_id := int(cfg.get("theme", 0))
	if theme_id >= 0 and theme_id < LevelGen.THEMES.size():
		var theme_name := String(LevelGen.THEMES[theme_id].get("name", ""))
		if THEME_TRACKS.has(theme_name):
			var t: StringName = THEME_TRACKS[theme_name]
			if TRACKS.has(t):
				return t
	return track_for_wing(int(cfg.get("world", 0)))


## The name of the track that is currently loaded, or empty if none.
func current_track() -> StringName:
	return _current


## Force an immediate re-evaluation of the target track (used by the
## Audio.gd start_bgm() compatibility hook).
func refresh() -> void:
	_update_target()


func set_music_volume_db(db: float) -> void:
	music_volume_db = db


func _update_target() -> void:
	var scene := get_tree().current_scene
	var path := scene.scene_file_path if scene != null else ""
	var target := MENU_TRACK
	if path == "res://Main.tscn":
		target = track_for_chamber(Game.level_index)
	if target != _current:
		play_track(target)


## Audio.gd lives inside Main.tscn (not an autoload), so the ducking hook
## is attached lazily whenever the current scene exposes an Audio node
## with the sfx_played signal.
func _ensure_audio_hook() -> void:
	if _audio != null and is_instance_valid(_audio):
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var a := scene.get_node_or_null("Audio")
	if a == null or not a.has_signal("sfx_played"):
		return
	if _audio != null and is_instance_valid(_audio) \
			and _audio.has_signal("sfx_played"):
		_audio.sfx_played.disconnect(_on_sfx_played)
	_audio = a
	a.sfx_played.connect(_on_sfx_played)


func _on_sfx_played(_sound_name: String) -> void:
	_duck_db = DUCK_DIP_DB


func _load_volume() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	_loading_volume = true
	music_volume_db = float(cfg.get_value(SAVE_SECTION, SAVE_KEY_VOLUME,
		DEFAULT_VOLUME_DB))
	_loading_volume = false


func _save_volume() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value(SAVE_SECTION, SAVE_KEY_VOLUME, music_volume_db)
	cfg.save(SAVE_PATH)