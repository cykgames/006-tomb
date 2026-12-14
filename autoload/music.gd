extends Node
## Procedural music for 006-tomb: seven tracks (menu + 5 wings + treasure
## finale) synthesised in real time with AudioStreamGenerator. No music
## assets ship with the game; every track is a tempo + scale + timbre
## recipe that the sequencer below turns into samples on the fly.
##
## Track selection is automatic: a 0.25s poller watches the current scene
## path and Game.level_index (Game.gd has no signals and is not edited),
## so the menu tune plays on LevelSelect and each wing's theme crossfades
## in when its chambers load. The treasure finale chamber (LevelGen
## "treasure": true, index 29) gets its own triumphant track. SFX duck the
## music through the `sfx_played` signal emitted by Audio.gd. The music
## volume setting is persisted in user://tomb_music.cfg (Game.gd untouched).
##
## Headless safety: when DisplayServer is headless no AudioStreamPlayer is
## created and nothing is pushed to a device; the mapping logic still runs
## so tools/test_music_map can verify track resolution.
##
## Wing moods (LevelGen wings + chamber names):
##  - menu_theme:       calm D-dorian 84bpm, triangle lead, soft sine bass.
##  - tomb_theme:       wing 0 THE TOMB (ENTRANCE, SUNKEN COURT): mysterious
##                      A-minor 96bpm, square lead, low saw drone bass.
##  - crypt_theme:      wing 1 THE CRYPT (OSSUARY, BONE GALLERY, SILENT
##                      NAVE): eerie E-phrygian 70bpm, long saw pads, sparse.
##  - oasis_theme:      wing 2 THE OASIS (PALM SHORE, LOTUS MARSH, OASIS
##                      CROWN): bright adventurous G-major 120bpm, bouncy
##                      square arp.
##  - sky_theme:        wing 3 THE SKY VAULT (CLOUD STAIR, HANGING GARDENS,
##                      VAULT APEX): airy C-lydian 88bpm, high sine voices.
##  - abyss_theme:      wing 4 THE ABYSS (DESCENT, VOID BRIDGE, MAGMA WEB,
##                      LAST GAUNTLET): driving dark F-harmonic-minor
##                      142bpm, 16th saw arp pulse, full drums.
##  - treasure_finale:  chamber 29 TREASURE SANCTUM: triumphant Bb-major
##                      126bpm, bright lead an octave up, fanfare arp.
##
## Pattern fields are generated from the recipe at load time (see
## _gen_lead/_gen_bass/_gen_arp/_parse_drums); `drums` is a 16-char string
## per bar ('k' kick, 's' snare, 'h' hat, 'g' kick+hat, '.' rest),
## repeated for 2 bars (32 steps of 8th notes).

const SAMPLE_RATE := 22050.0
const BUFFER_SECONDS := 0.15
const CROSSFADE_SECONDS := 0.7
const FADE_FLOOR_DB := -40.0
const DUCK_GAIN := 0.5
const DUCK_RECOVER := 1.5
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

## Drum step bit flags.
const DRUM_KICK := 1
const DRUM_SNARE := 2
const DRUM_HAT := 4
## Steps per generated pattern (4 bars of 8th notes).
const PATTERN_STEPS := 32

## Scale interval tables (semitones from the track root).
static var SCALES: Dictionary = {
	"major": PackedInt32Array([0, 2, 4, 5, 7, 9, 11]),
	"minor": PackedInt32Array([0, 2, 3, 5, 7, 8, 10]),
	"dorian": PackedInt32Array([0, 2, 3, 5, 7, 9, 10]),
	"phrygian": PackedInt32Array([0, 1, 3, 5, 7, 8, 10]),
	"lydian": PackedInt32Array([0, 2, 4, 6, 7, 9, 11]),
	"harmonic_minor": PackedInt32Array([0, 2, 3, 5, 7, 8, 11]),
}

## Track recipes. Wave codes: 0 square, 1 triangle, 2 saw, 3 sine.
## tau = per-voice decay constant in seconds; amp = voice mix level.
static var TRACKS: Dictionary = {
	&"menu_theme": {
		"tempo": 84.0, "scale": "dorian", "root": 62,
		"progression": [0, 5, 3, 4],
		"lead_wave": 1, "lead_tau": 0.9, "lead_amp": 0.12,
		"lead_oct": 0, "lead_seed": 31, "lead_density": 0.4,
		"bass_wave": 3, "bass_tau": 0.8, "bass_amp": 0.15, "bass_oct": -1,
		"arp_wave": 1, "arp_tau": 0.3, "arp_amp": 0.0, "arp_oct": 1, "arp_rate": 0,
		"drums": "....h.......h...",
	},
	&"tomb_theme": {
		"tempo": 96.0, "scale": "minor", "root": 57,
		"progression": [0, 0, 5, 4],
		"lead_wave": 0, "lead_tau": 0.35, "lead_amp": 0.13,
		"lead_oct": 0, "lead_seed": 47, "lead_density": 0.5,
		"bass_wave": 2, "bass_tau": 0.7, "bass_amp": 0.16, "bass_oct": -1,
		"arp_wave": 1, "arp_tau": 0.5, "arp_amp": 0.04, "arp_oct": 1, "arp_rate": 4,
		"drums": "k...h...k..h....",
	},
	&"crypt_theme": {
		"tempo": 70.0, "scale": "phrygian", "root": 52,
		"progression": [0, 0, 1, 0],
		"lead_wave": 2, "lead_tau": 1.4, "lead_amp": 0.10,
		"lead_oct": 0, "lead_seed": 59, "lead_density": 0.3,
		"bass_wave": 3, "bass_tau": 1.2, "bass_amp": 0.17, "bass_oct": -2,
		"arp_wave": 1, "arp_tau": 0.6, "arp_amp": 0.0, "arp_oct": 1, "arp_rate": 0,
		"drums": "k.......s.......",
	},
	&"oasis_theme": {
		"tempo": 120.0, "scale": "major", "root": 55,
		"progression": [0, 4, 5, 3],
		"lead_wave": 0, "lead_tau": 0.28, "lead_amp": 0.14,
		"lead_oct": 0, "lead_seed": 71, "lead_density": 0.7,
		"bass_wave": 0, "bass_tau": 0.22, "bass_amp": 0.17, "bass_oct": -1,
		"arp_wave": 0, "arp_tau": 0.12, "arp_amp": 0.06, "arp_oct": 1, "arp_rate": 2,
		"drums": "k.h.s.h.k.h.s.h.",
	},
	&"sky_theme": {
		"tempo": 88.0, "scale": "lydian", "root": 60,
		"progression": [0, 4, 5, 3],
		"lead_wave": 3, "lead_tau": 1.0, "lead_amp": 0.12,
		"lead_oct": 1, "lead_seed": 83, "lead_density": 0.45,
		"bass_wave": 3, "bass_tau": 0.9, "bass_amp": 0.14, "bass_oct": -1,
		"arp_wave": 3, "arp_tau": 0.4, "arp_amp": 0.05, "arp_oct": 2, "arp_rate": 2,
		"drums": "....h...h...h...",
	},
	&"abyss_theme": {
		"tempo": 142.0, "scale": "harmonic_minor", "root": 53,
		"progression": [0, 0, 3, 4],
		"lead_wave": 2, "lead_tau": 0.3, "lead_amp": 0.13,
		"lead_oct": 0, "lead_seed": 97, "lead_density": 0.65,
		"bass_wave": 2, "bass_tau": 0.3, "bass_amp": 0.18, "bass_oct": -1,
		"arp_wave": 0, "arp_tau": 0.1, "arp_amp": 0.05, "arp_oct": 1, "arp_rate": 1,
		"drums": "k.h.s.h.k.k.s.h.",
	},
	&"treasure_finale": {
		"tempo": 126.0, "scale": "major", "root": 70,
		"progression": [0, 3, 4, 0],
		"lead_wave": 0, "lead_tau": 0.4, "lead_amp": 0.15,
		"lead_oct": 1, "lead_seed": 101, "lead_density": 0.75,
		"bass_wave": 1, "bass_tau": 0.35, "bass_amp": 0.17, "bass_oct": 0,
		"arp_wave": 1, "arp_tau": 0.25, "arp_amp": 0.07, "arp_oct": 2, "arp_rate": 2,
		"drums": "k.h.s.h.k.h.s.hh",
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
	},
	&"snow_theme": {
		"tempo": 72.0, "scale": "minor", "root": 58,
		"progression": [0, 5, 3, 4],
		"lead_wave": 1, "lead_tau": 1.3, "lead_amp": 0.11,
		"lead_oct": 1, "lead_seed": 127, "lead_density": 0.35,
		"bass_wave": 3, "bass_tau": 1.1, "bass_amp": 0.15, "bass_oct": -1,
		"arp_wave": 3, "arp_tau": 0.5, "arp_amp": 0.04, "arp_oct": 2, "arp_rate": 4,
		"drums": "k.......h.......",
	},
	&"desert_theme": {
		"tempo": 112.0, "scale": "phrygian", "root": 55,
		"progression": [0, 1, 0, 6],
		"lead_wave": 0, "lead_tau": 0.3, "lead_amp": 0.13,
		"lead_oct": 0, "lead_seed": 131, "lead_density": 0.6,
		"bass_wave": 2, "bass_tau": 0.25, "bass_amp": 0.16, "bass_oct": -1,
		"arp_wave": 0, "arp_tau": 0.15, "arp_amp": 0.05, "arp_oct": 1, "arp_rate": 2,
		"drums": "k.h.k.h.k.h.s.h.",
	},
	&"space_theme": {
		"tempo": 90.0, "scale": "dorian", "root": 48,
		"progression": [0, 3, 4, 3],
		"lead_wave": 3, "lead_tau": 1.5, "lead_amp": 0.10,
		"lead_oct": 0, "lead_seed": 137, "lead_density": 0.3,
		"bass_wave": 2, "bass_tau": 1.0, "bass_amp": 0.16, "bass_oct": -2,
		"arp_wave": 1, "arp_tau": 0.6, "arp_amp": 0.04, "arp_oct": 1, "arp_rate": 4,
		"drums": "k......h......h.",
	},
	&"cyber_theme": {
		"tempo": 138.0, "scale": "harmonic_minor", "root": 51,
		"progression": [0, 0, 5, 4],
		"lead_wave": 2, "lead_tau": 0.25, "lead_amp": 0.13,
		"lead_oct": 1, "lead_seed": 139, "lead_density": 0.7,
		"bass_wave": 0, "bass_tau": 0.2, "bass_amp": 0.17, "bass_oct": -1,
		"arp_wave": 0, "arp_tau": 0.08, "arp_amp": 0.06, "arp_oct": 1, "arp_rate": 1,
		"drums": "k.h.s.h.k.h.s.kh",
	},
	&"alpine_theme": {
		"tempo": 96.0, "scale": "major", "root": 63,
		"progression": [0, 4, 3, 5],
		"lead_wave": 1, "lead_tau": 0.9, "lead_amp": 0.12,
		"lead_oct": 1, "lead_seed": 149, "lead_density": 0.45,
		"bass_wave": 1, "bass_tau": 0.8, "bass_amp": 0.14, "bass_oct": -1,
		"arp_wave": 3, "arp_tau": 0.35, "arp_amp": 0.05, "arp_oct": 2, "arp_rate": 2,
		"drums": "k...h...s...h...",
	},
	&"jungle_theme": {
		"tempo": 118.0, "scale": "major", "root": 60,
		"progression": [0, 3, 4, 5],
		"lead_wave": 0, "lead_tau": 0.3, "lead_amp": 0.13,
		"lead_oct": 0, "lead_seed": 151, "lead_density": 0.65,
		"bass_wave": 1, "bass_tau": 0.3, "bass_amp": 0.16, "bass_oct": -1,
		"arp_wave": 1, "arp_tau": 0.12, "arp_amp": 0.05, "arp_oct": 1, "arp_rate": 2,
		"drums": "k.h.h.k.h.h.s.h.",
	},
	&"grandhall_theme": {
		"tempo": 84.0, "scale": "major", "root": 65,
		"progression": [0, 5, 3, 4],
		"lead_wave": 2, "lead_tau": 1.1, "lead_amp": 0.11,
		"lead_oct": 1, "lead_seed": 157, "lead_density": 0.4,
		"bass_wave": 3, "bass_tau": 0.9, "bass_amp": 0.15, "bass_oct": -1,
		"arp_wave": 1, "arp_tau": 0.4, "arp_amp": 0.05, "arp_oct": 2, "arp_rate": 4,
		"drums": "k.......s.......",
	},
}

## Master music volume in dB, persisted in user://tomb_music.cfg.
var music_volume_db: float = DEFAULT_VOLUME_DB:
	set(value):
		music_volume_db = clampf(value, FADE_FLOOR_DB, 6.0)
		if _active != null and _active.active:
			_active.player.volume_db = music_volume_db
		if not _loading_volume:
			_save_volume()

var _channels: Array[Channel] = []
var _active: Channel = null
var _fading: Channel = null
var _current: StringName = &""
var _duck_gain: float = 1.0
var _fade_gen: int = 0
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
			var ch := Channel.new()
			ch.player = AudioStreamPlayer.new()
			ch.player.volume_db = FADE_FLOOR_DB
			ch.generator = AudioStreamGenerator.new()
			ch.generator.mix_rate = SAMPLE_RATE
			ch.generator.buffer_length = BUFFER_SECONDS
			ch.player.stream = ch.generator
			add_child(ch.player)
			ch.buffer.resize(int(BUFFER_SECONDS * SAMPLE_RATE))
			_channels.append(ch)


func _process(delta: float) -> void:
	# Scene/level poller: Game.gd has no signals and is not edited, so the
	# current track is derived from the scene path + Game.level_index.
	_poll_t += delta
	if _poll_t >= POLL_INTERVAL:
		_poll_t = 0.0
		_update_target()
	_ensure_audio_hook()
	if _duck_gain < 1.0:
		_duck_gain = minf(1.0, _duck_gain + delta * DUCK_RECOVER)
	if _headless:
		return
	for ch: Channel in _channels:
		if not ch.active or ch.playback == null:
			continue
		while ch.playback.get_frames_available() >= ch.buffer.size():
			ch.render(ch.buffer.size(), _duck_gain)
			ch.playback.push_buffer(ch.buffer)


func exit_tree() -> void:
	for ch: Channel in _channels:
		ch.playback = null
		if ch.player.playing:
			ch.player.stop()


## Starts [param track_name], crossfading from whatever is playing. In
## headless mode only the mapping state is updated (no device playback).
func play_track(track_name: StringName) -> void:
	if not TRACKS.has(track_name):
		push_warning("Music: unknown track '%s'." % String(track_name))
		return
	if track_name == _current and _active != null and _active.active:
		return
	_current = track_name
	if _headless:
		return
	var target: Channel = null
	for ch: Channel in _channels:
		if ch != _active and ch != _fading:
			target = ch
			break
	if target == null:
		target = _fading if _fading != null else _active
		if target != null and target.player.playing:
			target.player.stop()
	if _active != null and _active.active:
		_fading = _active
		_fade_gen += 1
		var gen := _fade_gen
		var tw := create_tween()
		tw.tween_property(_fading.player, ^"volume_db", FADE_FLOOR_DB,
			CROSSFADE_SECONDS)
		tw.tween_callback(_end_fade.bind(_fading, gen))
	_active = target
	var recipe: Dictionary = TRACKS[track_name]
	target.load_track(recipe, build_patterns(recipe))
	target.active = true
	target.player.stream = target.generator
	target.player.play(0)
	target.playback = target.player.get_stream_playback() as AudioStreamGeneratorPlayback
	target.player.volume_db = FADE_FLOOR_DB
	var fin := create_tween()
	fin.tween_property(target.player, ^"volume_db", music_volume_db,
		CROSSFADE_SECONDS)


func stop_music(fade: bool = true) -> void:
	_current = &""
	if _headless:
		return
	if _active == null or not _active.active:
		return
	var ch := _active
	_active = null
	if not fade:
		ch.active = false
		ch.player.stop()
		return
	_fade_gen += 1
	var gen := _fade_gen
	var tw := create_tween()
	tw.tween_property(ch.player, ^"volume_db", FADE_FLOOR_DB, CROSSFADE_SECONDS)
	tw.tween_callback(_end_fade.bind(ch, gen))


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


func current_track() -> StringName:
	return _current


## Force an immediate re-evaluation of the target track (used by the
## Audio.gd start_bgm() compatibility hook).
func refresh() -> void:
	_update_target()


func set_music_volume_db(db: float) -> void:
	music_volume_db = db


func _end_fade(ch: Channel, gen: int = -1) -> void:
	if ch == null:
		return
	if gen >= 0 and gen != _fade_gen:
		return
	ch.active = false
	ch.player.stop()
	ch.playback = null
	if _fading == ch:
		_fading = null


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
	_duck_gain = DUCK_GAIN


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


## One playback channel: an AudioStreamPlayer + generator plus the
## sequencer state. Patterns are generated from the track recipe once, at
## load time; render() only walks pre-computed data (no per-frame alloc).
class Channel:
	extends RefCounted

	const SR := 22050.0
	const TAU := 6.283185307179586

	var player: AudioStreamPlayer
	var generator: AudioStreamGenerator
	var playback: AudioStreamGeneratorPlayback
	var buffer: PackedVector2Array

	var active: bool = false
	var lead_pat := PackedInt32Array()
	var bass_pat := PackedInt32Array()
	var arp_pat := PackedInt32Array()
	var drums_pat := PackedInt32Array()
	var samples_per_step: float = 1.0

	var step: int = 0
	var step_pos: float = 0.0

	# Voice state: phase/inc for the oscillator, env for the decay.
	var lead_wave: int = 0
	var lead_note: int = -1
	var lead_phase: float = 0.0
	var lead_inc: float = 0.0
	var lead_env: float = 0.0
	var lead_env_mul: float = 1.0
	var lead_amp: float = 0.0

	var bass_wave: int = 0
	var bass_note: int = -1
	var bass_phase: float = 0.0
	var bass_inc: float = 0.0
	var bass_env: float = 0.0
	var bass_env_mul: float = 1.0
	var bass_amp: float = 0.0

	var arp_wave: int = 0
	var arp_note: int = -1
	var arp_phase: float = 0.0
	var arp_inc: float = 0.0
	var arp_env: float = 0.0
	var arp_env_mul: float = 1.0
	var arp_amp: float = 0.0

	var kick_t: float = -1.0
	var snare_t: float = -1.0
	var hat_t: float = -1.0
	var kick_len: float = 1.0
	var snare_len: float = 1.0
	var hat_len: float = 1.0
	var kick_phase: float = 0.0
	var noise: int = 12345
	var hat_prev: float = 0.0

	func load_track(t: Dictionary, pats: Dictionary) -> void:
		var tempo := float(t.get("tempo", 100.0))
		# Steps are 8th notes: 60/tempo seconds per beat, half per step.
		samples_per_step = (60.0 / tempo) * 0.5 * SR
		lead_pat = pats["lead"]
		bass_pat = pats["bass"]
		arp_pat = pats["arp"]
		drums_pat = pats["drums"]
		lead_wave = int(t.get("lead_wave", 0))
		lead_amp = float(t.get("lead_amp", 0.13))
		lead_env_mul = exp(-1.0 / (float(t.get("lead_tau", 0.4)) * SR))
		bass_wave = int(t.get("bass_wave", 0))
		bass_amp = float(t.get("bass_amp", 0.17))
		bass_env_mul = exp(-1.0 / (float(t.get("bass_tau", 0.4)) * SR))
		arp_wave = int(t.get("arp_wave", 0))
		arp_amp = float(t.get("arp_amp", 0.0))
		arp_env_mul = exp(-1.0 / (float(t.get("arp_tau", 0.2)) * SR))
		kick_len = 0.09 * SR
		snare_len = 0.12 * SR
		hat_len = 0.04 * SR
		_reset()

	func _reset() -> void:
		# -1 so the first _advance() lands on step 0.
		step = PATTERN_STEPS - 1
		step_pos = 0.0
		lead_note = -1
		lead_env = 0.0
		bass_note = -1
		bass_env = 0.0
		arp_note = -1
		arp_env = 0.0
		kick_t = -1.0
		snare_t = -1.0
		hat_t = -1.0
		_advance()

	func _advance() -> void:
		step = (step + 1) % PATTERN_STEPS
		lead_note = _note_at(lead_pat, step)
		if lead_note >= 0:
			lead_phase = 0.0
			lead_inc = 440.0 * pow(2.0, (lead_note - 69) / 48.0) / SR
			lead_env = 1.0
		bass_note = _note_at(bass_pat, step)
		if bass_note >= 0:
			bass_phase = 0.0
			bass_inc = 440.0 * pow(2.0, (bass_note - 69) / 48.0) / SR
			bass_env = 1.0
		arp_note = _note_at(arp_pat, step)
		if arp_note >= 0:
			arp_phase = 0.0
			arp_inc = 440.0 * pow(2.0, (arp_note - 69) / 48.0) / SR
			arp_env = 1.0
		var d: int = drums_pat[step] if step < drums_pat.size() else 0
		if d & DRUM_KICK:
			kick_t = 0.0
			kick_phase = 0.0
		if d & DRUM_SNARE:
			snare_t = 0.0
		if d & DRUM_HAT:
			hat_t = 0.0

	static func _note_at(pat: PackedInt32Array, i: int) -> int:
		return pat[i] if i < pat.size() else -1

	## Renders [param count] mono samples into [member buffer], scaled by
	## [param duck] (the SFX ducking gain).
	func render(count: int, duck: float) -> void:
		var step_inc := 1.0 / samples_per_step
		for i in count:
			step_pos += 1.0
			if step_pos >= samples_per_step:
				step_pos = 0.0
				_advance()
			var s := 0.0
			if lead_note >= 0 and lead_env > 0.004:
				lead_phase += lead_inc
				if lead_phase >= 1.0:
					lead_phase -= 1.0
				s += _osc(lead_wave, lead_phase) * lead_env * lead_amp
				lead_env *= lead_env_mul
			if bass_note >= 0 and bass_env > 0.004:
				bass_phase += bass_inc
				if bass_phase >= 1.0:
					bass_phase -= 1.0
				s += _osc(bass_wave, bass_phase) * bass_env * bass_amp
				bass_env *= bass_env_mul
			if arp_note >= 0 and arp_env > 0.004:
				arp_phase += arp_inc
				if arp_phase >= 1.0:
					arp_phase -= 1.0
				s += _osc(arp_wave, arp_phase) * arp_env * arp_amp
				arp_env *= arp_env_mul
			if kick_t >= 0.0:
				kick_t += 1.0
				var ke := 1.0 - kick_t / kick_len
				if ke <= 0.0:
					kick_t = -1.0
				else:
					kick_phase += (44.0 + 105.0 * exp(-kick_t * 0.024)) / SR
					if kick_phase >= 1.0:
						kick_phase -= 1.0
					s += sin(TAU * kick_phase) * ke * 0.5
			if snare_t >= 0.0:
				snare_t += 1.0
				var se := 1.0 - snare_t / snare_len
				if se <= 0.0:
					snare_t = -1.0
				else:
					var n := _lcg()
					s += (n * 0.7 + sin(TAU * 185.0 * snare_t / SR) * 0.3) \
							* se * 0.25
			if hat_t >= 0.0:
				hat_t += 1.0
				var he := 1.0 - hat_t / hat_len
				if he <= 0.0:
					hat_t = -1.0
				else:
					var n := _lcg()
					s += (n - hat_prev) * he * 0.12
					hat_prev = n
			s *= duck
			# Soft saturation keeps stacked voices from clipping harshly.
			s = s / (1.0 + absf(s) * 0.2)
			buffer[i] = Vector2(s, s)

	func _lcg() -> float:
		noise = (noise * 1103515245 + 12345) & 0x7FFFFFFF
		return noise * 9.313225746154785e-10 - 1.0

	## 0 square, 1 triangle, 2 saw, 3 sine.
	static func _osc(wave: int, phase: float) -> float:
		match wave:
			1:
				return 4.0 * absf(phase - 0.5) - 1.0
			2:
				return 2.0 * phase - 1.0
			3:
				return sin(TAU * phase)
			_:
				return 1.0 if phase < 0.5 else -1.0


## ---- pattern generators (recipe -> 32-step PackedInt32Arrays) ----

## Builds all four patterns for a track recipe. Called once per play_track;
## inner classes cannot call outer functions, so the Channel receives the
## finished patterns instead of generating them itself.
static func build_patterns(t: Dictionary) -> Dictionary:
	return {
		"lead": _gen_lead(t),
		"bass": _gen_bass(t),
		"arp": _gen_arp(t),
		"drums": _parse_drums(String(t.get("drums", ""))),
	}


static func _gen_lead(t: Dictionary) -> PackedInt32Array:
	var scale: PackedInt32Array = SCALES[t.get("scale", "major")]
	var root := int(t.get("root", 60))
	var oct := int(t.get("lead_oct", 0))
	var density := float(t.get("lead_density", 0.5))
	var rng := int(t.get("lead_seed", 1)) & 0x7FFFFFFF
	var out := PackedInt32Array()
	out.resize(PATTERN_STEPS)
	var deg := 0
	for i in PATTERN_STEPS:
		rng = (rng * 1103515245 + 12345) & 0x7FFFFFFF
		var r := rng * 9.313225746154785e-10
		if r > density:
			out[i] = -1
			continue
		rng = (rng * 1103515245 + 12345) & 0x7FFFFFFF
		deg = clampi(deg + (rng % 5) - 2, 0, scale.size() * 2 - 1)
		var oct_off := deg / scale.size()
		out[i] = root + 12 * (oct + oct_off) + scale[deg % scale.size()]
	return out


static func _gen_bass(t: Dictionary) -> PackedInt32Array:
	var scale: PackedInt32Array = SCALES[t.get("scale", "major")]
	var root := int(t.get("root", 60))
	var oct := int(t.get("bass_oct", -1))
	var prog: Array = t.get("progression", [0, 4, 5, 3])
	var out := PackedInt32Array()
	out.resize(PATTERN_STEPS)
	for i in PATTERN_STEPS:
		var bar := i / 8
		var deg: int = prog[bar % prog.size()]
		var beat := i % 8
		# Root pulse on the beats, octave hop on the last 8th of each bar.
		if beat % 2 != 0 and beat != 6:
			out[i] = -1
			continue
		var hop := 12 if beat == 6 else 0
		out[i] = root + 12 * oct + scale[deg % scale.size()] + hop
	return out


static func _gen_arp(t: Dictionary) -> PackedInt32Array:
	var rate := int(t.get("arp_rate", 0))
	var out := PackedInt32Array()
	out.resize(PATTERN_STEPS)
	if rate <= 0 or float(t.get("arp_amp", 0.0)) <= 0.0:
		return out
	var scale: PackedInt32Array = SCALES[t.get("scale", "major")]
	var root := int(t.get("root", 60))
	var oct := int(t.get("arp_oct", 1))
	var prog: Array = t.get("progression", [0, 4, 5, 3])
	# Cycle chord tones (degree, +2, +4) at `rate` steps per note.
	var tones := [0, 2, 4]
	var idx := 0
	for i in PATTERN_STEPS:
		if i % rate != 0:
			out[i] = -1
			continue
		var bar := i / 8
		var deg: int = prog[bar % prog.size()] + tones[idx % tones.size()]
		idx += 1
		var oct_off := deg / scale.size()
		out[i] = root + 12 * (oct + oct_off) + scale[deg % scale.size()]
	return out


static func _parse_drums(s: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(PATTERN_STEPS)
	for i in PATTERN_STEPS:
		var c := s[i % s.length()] if s.length() > 0 else "."
		var flags := 0
		match c:
			"k":
				flags = DRUM_KICK
			"s":
				flags = DRUM_SNARE
			"h":
				flags = DRUM_HAT
			"g":
				flags = DRUM_KICK | DRUM_HAT
		out[i] = flags
	return out