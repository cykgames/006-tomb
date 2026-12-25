extends Node3D
class_name LevelGen
## Data-driven tomb course builder: 30 chambers in 5 wings, 17 themes — see
## LEVELS (authoritative). A cursor walks a 4-direction path; step codes
## place pads/hazards/mechanisms. Static terrain: one StaticBody3D + chunked
## ArrayMesh (vertex colors).
## Tomb mechanics: climb ledges (auto-mantle), spike pits (Area3D kill),
## sliding blades, crumbling floors, lever/pressure-plate -> latched gates,
## relics, treasure gate. W4A mechanics: swinging scythes, timed spike traps,
## sinking sand, rising flood water, key + locked gate, pillar elevators.
## Inherited obby codes (P/G/L/M/B/V/S/I/T) still parse.
## Checkpoints: proximity + grounded only (never skip forward).
## The headless nav bot (Player.gd) follows level.nav built here.

const VOXEL := 1.0
const CHUNK := 16.0
const THICK := 1.0
const MOVER_SIZE := 3.0
const DIRS: Array[Vector3] = [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0)]
const InteriorShell = preload("res://InteriorShell.gd")
const GlowFx = preload("res://fx/glow_fx.gd")

## W4 PERF: hard cap on concurrent ambient particles per chamber (dust +
## torch embers + sand + treasure sparkle). _make_fx clamps to
## the remaining allowance so the per-chamber total never exceeds this; the
## W4 test asserts spawned total <= budget.
const PARTICLE_BUDGET := 96

const THEMES := [
	{
		"name": "TOMB",
		"grass": Color(0.78, 0.66, 0.42), "dirt": Color(0.48, 0.38, 0.24),
		"stone": Color(0.62, 0.52, 0.36), "mover_col": Color(0.55, 0.42, 0.26),
		"sky_top": Color(0.05, 0.04, 0.08), "sky_horizon": Color(0.28, 0.20, 0.12),
		"sun": Color(1.0, 0.78, 0.45), "sun_rot": Vector3(-55, -25, 0),
		"accent": Color(1.0, 0.72, 0.32), "sun_energy": 1.0,
	},
	{
		"name": "CANYON",
		"grass": Color(0.85, 0.62, 0.32), "dirt": Color(0.60, 0.38, 0.18),
		"stone": Color(0.70, 0.45, 0.28), "mover_col": Color(0.45, 0.30, 0.55),
		"sky_top": Color(0.85, 0.45, 0.25), "sky_horizon": Color(0.95, 0.72, 0.45),
		"sun": Color(1.0, 0.80, 0.55), "sun_rot": Vector3(-35, -45, 0),
		"accent": Color(1.0, 0.58, 0.28), "sun_energy": 1.15,
	},
	{
		"name": "FROST",
		"grass": Color(0.78, 0.88, 0.98), "dirt": Color(0.45, 0.55, 0.70),
		"stone": Color(0.60, 0.70, 0.82), "mover_col": Color(0.30, 0.65, 0.80),
		"sky_top": Color(0.10, 0.14, 0.30), "sky_horizon": Color(0.35, 0.45, 0.65),
		"sun": Color(0.75, 0.85, 1.0), "sun_rot": Vector3(-60, 20, 0),
		"accent": Color(0.55, 0.82, 1.0), "sun_energy": 1.1,
	},
	{
		"name": "VOLCANO",
		"grass": Color(0.30, 0.22, 0.24), "dirt": Color(0.16, 0.12, 0.14),
		"stone": Color(0.40, 0.28, 0.28), "mover_col": Color(0.95, 0.45, 0.10),
		"sky_top": Color(0.12, 0.04, 0.07), "sky_horizon": Color(0.65, 0.22, 0.10),
		"sun": Color(1.0, 0.60, 0.30), "sun_rot": Vector3(-40, -20, 0),
		"accent": Color(1.0, 0.42, 0.12), "sun_energy": 1.05,
	},
	{
		"name": "CRYPT",
		"grass": Color(0.42, 0.46, 0.40), "dirt": Color(0.22, 0.25, 0.20),
		"stone": Color(0.48, 0.50, 0.44), "mover_col": Color(0.40, 0.55, 0.45),
		"sky_top": Color(0.02, 0.04, 0.03), "sky_horizon": Color(0.10, 0.16, 0.12),
		"sun": Color(0.65, 0.85, 0.70), "sun_rot": Vector3(-50, 15, 0),
		"ambient": 0.55, "fog": 0.012,
		"accent": Color(0.45, 0.92, 0.55), "sun_energy": 0.85,
	},
	{
		"name": "OASIS",
		"grass": Color(0.87, 0.79, 0.52), "dirt": Color(0.55, 0.44, 0.26),
		"stone": Color(0.76, 0.68, 0.50), "mover_col": Color(0.20, 0.62, 0.62),
		"sky_top": Color(0.30, 0.62, 0.88), "sky_horizon": Color(0.68, 0.86, 0.90),
		"sun": Color(1.0, 0.95, 0.80), "sun_rot": Vector3(-45, -30, 0),
		"ambient": 0.7, "fog": 0.004,
		"accent": Color(0.30, 0.88, 0.80), "sun_energy": 1.2,
	},
	{
		"name": "SKY",
		"grass": Color(0.90, 0.92, 0.96), "dirt": Color(0.58, 0.64, 0.76),
		"stone": Color(0.80, 0.83, 0.90), "mover_col": Color(0.50, 0.62, 0.88),
		"sky_top": Color(0.36, 0.56, 0.92), "sky_horizon": Color(0.78, 0.87, 0.98),
		"sun": Color(1.0, 1.0, 0.95), "sun_rot": Vector3(-70, 10, 0),
		"ambient": 0.75, "fog": 0.003,
		"accent": Color(0.85, 0.90, 1.0), "sun_energy": 1.25,
	},
	{
		"name": "ABYSS",
		"grass": Color(0.20, 0.16, 0.30), "dirt": Color(0.10, 0.08, 0.16),
		"stone": Color(0.28, 0.22, 0.40), "mover_col": Color(0.55, 0.22, 0.72),
		"sky_top": Color(0.01, 0.01, 0.04), "sky_horizon": Color(0.09, 0.04, 0.16),
		"sun": Color(0.60, 0.40, 0.90), "sun_rot": Vector3(-65, -10, 0),
		"ambient": 0.5, "fog": 0.014,
		"accent": Color(0.72, 0.42, 1.0), "sun_energy": 0.8,
	},
	{
		"name": "TREASURE",
		"grass": Color(0.82, 0.66, 0.34), "dirt": Color(0.50, 0.38, 0.18),
		"stone": Color(0.72, 0.58, 0.30), "mover_col": Color(0.95, 0.75, 0.20),
		"sky_top": Color(0.16, 0.10, 0.04), "sky_horizon": Color(0.85, 0.62, 0.25),
		"sun": Color(1.0, 0.88, 0.55), "sun_rot": Vector3(-50, -30, 0),
		"ambient": 0.8, "fog": 0.006,
		"accent": Color(1.0, 0.80, 0.30), "sun_energy": 1.3,
	},
	# --- W1 theme expansion (indices 9-16): each gets a distinct
	# environmental-geometry shell variant in InteriorShell.gd ---
	{
		"name": "SKYCITY",
		"grass": Color(0.92, 0.90, 0.84), "dirt": Color(0.72, 0.68, 0.60),
		"stone": Color(0.88, 0.86, 0.80), "mover_col": Color(0.95, 0.88, 0.65),
		"sky_top": Color(0.35, 0.62, 0.95), "sky_horizon": Color(0.85, 0.92, 1.0),
		"sun": Color(1.0, 0.97, 0.85), "sun_rot": Vector3(-65, 15, 0),
		"ambient": 0.9, "fog": 0.002,
		"accent": Color(1.0, 0.88, 0.55), "sun_energy": 1.3,
	},
	{
		"name": "SNOW",
		"grass": Color(0.93, 0.96, 1.0), "dirt": Color(0.62, 0.70, 0.82),
		"stone": Color(0.75, 0.82, 0.92), "mover_col": Color(0.45, 0.72, 0.90),
		"sky_top": Color(0.45, 0.58, 0.80), "sky_horizon": Color(0.82, 0.88, 0.96),
		"sun": Color(0.90, 0.95, 1.0), "sun_rot": Vector3(-58, 30, 0),
		"ambient": 0.85, "fog": 0.008,
		"accent": Color(0.60, 0.85, 1.0), "sun_energy": 1.1,
	},
	{
		"name": "DESERT",
		"grass": Color(0.90, 0.78, 0.50), "dirt": Color(0.76, 0.58, 0.34),
		"stone": Color(0.82, 0.66, 0.42), "mover_col": Color(0.70, 0.45, 0.25),
		"sky_top": Color(0.40, 0.60, 0.90), "sky_horizon": Color(0.95, 0.85, 0.62),
		"sun": Color(1.0, 0.92, 0.70), "sun_rot": Vector3(-70, -15, 0),
		"ambient": 0.85, "fog": 0.003,
		"accent": Color(1.0, 0.75, 0.35), "sun_energy": 1.35,
	},
	{
		"name": "SPACE",
		"grass": Color(0.35, 0.38, 0.45), "dirt": Color(0.20, 0.22, 0.28),
		"stone": Color(0.45, 0.48, 0.55), "mover_col": Color(0.30, 0.75, 0.85),
		"sky_top": Color(0.0, 0.0, 0.02), "sky_horizon": Color(0.03, 0.03, 0.08),
		"sun": Color(0.80, 0.85, 1.0), "sun_rot": Vector3(-45, 40, 0),
		"ambient": 0.35, "fog": 0.0,
		"accent": Color(0.35, 0.85, 1.0), "sun_energy": 0.7,
	},
	{
		"name": "CYBER",
		"grass": Color(0.12, 0.12, 0.18), "dirt": Color(0.07, 0.07, 0.11),
		"stone": Color(0.16, 0.16, 0.24), "mover_col": Color(0.90, 0.20, 0.65),
		"sky_top": Color(0.02, 0.01, 0.06), "sky_horizon": Color(0.10, 0.03, 0.16),
		"sun": Color(0.55, 0.45, 0.95), "sun_rot": Vector3(-60, -35, 0),
		"ambient": 0.4, "fog": 0.010,
		"accent": Color(0.20, 0.95, 0.95), "sun_energy": 0.75,
	},
	{
		"name": "ALPINE",
		"grass": Color(0.55, 0.62, 0.50), "dirt": Color(0.42, 0.40, 0.38),
		"stone": Color(0.58, 0.58, 0.62), "mover_col": Color(0.85, 0.90, 0.98),
		"sky_top": Color(0.25, 0.45, 0.85), "sky_horizon": Color(0.75, 0.85, 0.98),
		"sun": Color(1.0, 0.98, 0.90), "sun_rot": Vector3(-62, 25, 0),
		"ambient": 0.8, "fog": 0.004,
		"accent": Color(0.70, 0.88, 1.0), "sun_energy": 1.25,
	},
	{
		"name": "JUNGLE",
		"grass": Color(0.30, 0.55, 0.25), "dirt": Color(0.30, 0.24, 0.14),
		"stone": Color(0.42, 0.40, 0.30), "mover_col": Color(0.85, 0.65, 0.20),
		"sky_top": Color(0.35, 0.60, 0.85), "sky_horizon": Color(0.70, 0.85, 0.70),
		"sun": Color(1.0, 0.95, 0.75), "sun_rot": Vector3(-68, 5, 0),
		"ambient": 0.7, "fog": 0.007,
		"accent": Color(0.55, 0.95, 0.40), "sun_energy": 1.15,
	},
	{
		"name": "GRANDHALL",
		"grass": Color(0.70, 0.62, 0.50), "dirt": Color(0.45, 0.38, 0.30),
		"stone": Color(0.78, 0.72, 0.62), "mover_col": Color(0.85, 0.70, 0.35),
		"sky_top": Color(0.10, 0.08, 0.12), "sky_horizon": Color(0.55, 0.45, 0.35),
		"sun": Color(1.0, 0.90, 0.70), "sun_rot": Vector3(-50, -20, 0),
		"ambient": 0.75, "fog": 0.005,
		"accent": Color(1.0, 0.82, 0.45), "sun_energy": 1.1,
	},
]

## Steps: P=pad(w,l,dy) G=gap(d) L=lava(d) M=mover(d) B=bounce V=vanish(n)
##        S=spinner(w) I=ice(w,l) T=turn(+1 right / -1 left)
## Tomb:  C=climb ledge(h) K=spikes(d) X=sliding blade(w) F=crumble(n)
##        W=lever(door_id) A=pressure plate(door_id) D=door(id,w) R=relic(id)
## W4A:   Y=scythe(w) E=spike trap(d) N=sand(w,l) U=flood(d) J=key
##        O=locked door(id,w) Q=pillar elevator(d)
## W8:    H=multi-route fork: ["H", [[steps...], [steps...], ...]]. Each
##        branch is built from the fork cursor (it opens with its own T turn)
##        and closes with its OWN goal pad + gate; the parent route then
##        resumes from the fork point and keeps going to its own goal.
##        Reaching ANY goal gate clears the level (multi-target route).
##        Every goal gate carries its own route coin total (prefix + route).
## Start pad (6x6) and goal pad (6x6) are added automatically.
## Wings: 0 THE TOMB (0-5), 1 THE CRYPT (6-11), 2 THE OASIS (12-17),
## 3 THE SKY VAULT (18-23), 4 THE ABYSS (24-29). Relics 1-6 gate the
## treasure finale at index 29. Original chambers 0-4 keep their indices;
## the original TREASURE SANCTUM (old index 5) moved to 29 (save v2).
## W9 long course (2026-12-23, user: "太快抵達終點了吧，規模大點，路徑至少要
## 現在的 6 倍"). Every chamber is preceded by a shared serpentine prefix:
## 7 lanes SNAKE_PITCH apart, staggered north ends (all north-bound lanes
## finish on the same line, south ends step back lane by lane), then an exit
## runway into the chamber's own steps. Every route (main + both W8 fork
## branches) grows from 40-66 m to ~450-480 m (>= 6x, see tools/test_scale.gd).
## Built while _route_id == -1, i.e. INSIDE the shared prefix: the W8 fork
## geometry, goals, hazards and branch timing are completely untouched.
const SNAKE_LANE_LENS: Array[float] = [44.0, 44.0, 48.0, 52.0]  # lane0 N, then S/N pairs
const SNAKE_PITCH := 12.0
const SNAKE_LATERAL_GAP := 3.0
const SNAKE_RUNWAY := 24.0
const SNAKE_PAR_EXTRA := 300.0
## Per-wing hazard palette used to fill the snake lanes (same codes the wing's
## own chambers already use, so nothing new can surprise the headless bot).
const SNAKE_HAZ := [
	[["K", 3.0], ["X", 6], ["F", 3]],
	[["Y", 5], ["E", 4], ["K", 3.0], ["X", 6], ["F", 3]],
	[["N", 4, 6], ["U", 5], ["N", 4, 6], ["U", 4]],
	[["K", 3.0], ["X", 6], ["E", 4], ["F", 3], ["Y", 5]],
	[["X", 6], ["Y", 5], ["E", 4], ["K", 3.0], ["F", 3], ["U", 5]],
]

const LEVELS := [
	{"name": "ENTRANCE", "world": 0, "theme": 0, "par": 45.0, "steps": [
		["G", 1.5], ["P", 6, 8], ["C", 3.5],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["P", 4, 12], ["Z", 16], ["K", 3.0], ["P", 4, 8]]},
	{"name": "BLADE HALL", "world": 0, "theme": 1, "par": 55.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["X", 6], ["P", 4, 6], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["X", 6], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["X", 6], ["G", 3.0], ["P", 4, 6], ["F", 3], ["P", 4, 8], ["X", 6], ["G", 2.5], ["P", 4, 8]]},
	{"name": "LEVER GATE", "world": 0, "theme": 2, "par": 55.0, "puzzle": true, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["W", 0], ["G", 2.5], ["P", 4, 4], ["D", 0, 6], ["G", 2.5], ["P", 4, 8], ["R", "relic1"], ["G", 3.0], ["P", 4, 8]]},
	{"name": "PRESSURE PATH", "world": 0, "theme": 3, "par": 60.0, "puzzle": true, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["K", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["A", 1], ["K", 3.0], ["P", 4, 6], ["D", 1, 6], ["G", 2.5], ["P", 4, 8], ["R", "relic2"], ["G", 3.0], ["P", 4, 8]]},
	{"name": "CRUMBLE DEPTHS", "world": 0, "theme": 2, "par": 65.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["X", 6], ["P", 4, 6], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["F", 3], ["X", 6], ["P", 4, 6], ["Z", 16], ["R", "relic3"], ["G", 3.0], ["P", 4, 6], ["C", 3.5], ["P", 4, 8]]},
	{"name": "SUNKEN COURT", "world": 0, "theme": 0, "par": 55.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["X", 6], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["N", 4, 6], ["Y", 5], ["P", 4, 6], ["K", 3.0], ["P", 4, 8]]},
	{"name": "OSSUARY", "world": 1, "theme": 4, "par": 50.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["Y", 5], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["Y", 5], ["P", 4, 6], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["Y", 5], ["P", 4, 6], ["T", -1], ["Y", 5], ["P", 4, 8]]},
	{"name": "SPIKE HOLLOW", "world": 1, "theme": 15, "par": 55.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["E", 4], ["P", 4, 6], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["E", 4], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["E", 4], ["P", 4, 6], ["T", 1], ["E", 4], ["P", 4, 8]]},
	{"name": "BONE GALLERY", "world": 1, "theme": 4, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["Y", 5], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["Y", 5], ["P", 4, 6], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["Y", 5], ["E", 4], ["P", 4, 6], ["Z", 16], ["R", "relic4"], ["G", 3.0], ["P", 4, 8], ["T", -1]]},
	{"name": "CRYPT RUN", "world": 1, "theme": 10, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["X", 6], ["P", 4, 6], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["E", 4], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["X", 6], ["P", 4, 4], ["Y", 5], ["F", 3], ["P", 4, 6], ["T", 1], ["E", 4], ["P", 4, 8]]},
	{"name": "SILENT NAVE", "world": 1, "theme": 4, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["E", 4], ["P", 4, 6], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["Y", 5], ["P", 4, 6], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["E", 3], ["P", 4, 4], ["E", 3], ["P", 4, 6], ["T", -1], ["Y", 5], ["P", 4, 8]]},
	{"name": "CATACOMB GAP", "world": 1, "theme": 14, "par": 55.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["G", 3.0], ["P", 4, 6], ["X", 6], ["G", 3.0], ["P", 4, 8], ["T", 1]]},
	{"name": "PALM SHORE", "world": 2, "theme": 5, "par": 55.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["U", 5], ["P", 4, 6], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["N", 4, 6], ["P", 4, 6], ["Z", 16], ["T", -1], ["N", 4, 6], ["P", 4, 8]]},
	{"name": "MIRAGE WELL", "world": 2, "theme": 11, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["U", 5], ["P", 4, 6], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["U", 5], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["U", 5], ["P", 4, 6], ["T", 1], ["N", 4, 6], ["P", 4, 8]]},
	{"name": "LOTUS MARSH", "world": 2, "theme": 5, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["U", 5], ["P", 4, 6], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["U", 5], ["P", 4, 6], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["U", 5], ["P", 4, 6], ["R", "relic5"], ["G", 3.0], ["P", 4, 8], ["T", -1]]},
	{"name": "SUNKEN BAZAAR", "world": 2, "theme": 11, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["U", 5], ["P", 4, 6], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["U", 5], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["N", 4, 6], ["U", 5], ["C", 3.0], ["P", 4, 8], ["T", 1]]},
	{"name": "DRY CANAL", "world": 2, "theme": 5, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["U", 5], ["P", 4, 6], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["U", 4], ["U", 4], ["P", 4, 6], ["Z", 16], ["T", -1], ["N", 4, 6], ["P", 4, 8]]},
	{"name": "OASIS CROWN", "world": 2, "theme": 5, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["Y", 5], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["U", 5], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["N", 4, 4], ["Y", 5], ["U", 5], ["P", 4, 8], ["T", 1]]},
	{"name": "CLOUD STAIR", "world": 3, "theme": 6, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 6], ["Q", 5], ["P", 4, 6, 2.0], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["Q", 5], ["P", 4, 6, 2.0], ["T", -1], ["Q", 5], ["P", 4, 6, 2.0], ["P", 4, 8]]},
	{"name": "WIND TERRACE", "world": 3, "theme": 9, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["X", 6], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["Q", 5], ["P", 4, 6, 2.0], ["C", 3.5], ["T", 1], ["P", 4, 8]]},
	{"name": "KEYED SANCTUM", "world": 3, "theme": 6, "par": 60.0, "puzzle": true, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 6], ["Q", 5], ["P", 4, 6, 2.0], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["J"], ["P", 4, 6], ["O", 0, 6], ["R", "relic6"], ["G", 3.0], ["P", 4, 8], ["T", -1]]},
	{"name": "HANGING GARDENS", "world": 3, "theme": 15, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["E", 4], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["Q", 5], ["P", 4, 6, 2.0], ["T", 1], ["V", 3], ["P", 4, 8]]},
	{"name": "STORM ARCHIVE", "world": 3, "theme": 6, "par": 60.0, "puzzle": true, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 6], ["Q", 5], ["P", 4, 6, 2.0], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["X", 6], ["P", 4, 6], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["J"], ["X", 6], ["O", 0, 6], ["P", 4, 8], ["T", -1]]},
	{"name": "VAULT APEX", "world": 3, "theme": 16, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 6], ["Q", 5], ["P", 4, 6, 2.0], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["Q", 5], ["P", 4, 6, 2.0], ["T", 1], ["Y", 5], ["P", 4, 6], ["C", 3.5], ["P", 4, 8]]},
	{"name": "DESCENT", "world": 4, "theme": 7, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["Y", 5], ["P", 4, 6], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["K", 3.0], ["Y", 5], ["P", 4, 6], ["Z", 16], ["T", -1], ["E", 4], ["P", 4, 8]]},
	{"name": "VOID BRIDGE", "world": 4, "theme": 12, "par": 60.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["U", 5], ["P", 4, 6], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["U", 5], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["G", 3.0], ["U", 5], ["P", 4, 6], ["T", 1], ["G", 2.5], ["P", 4, 8]]},
	{"name": "MAGMA WEB", "world": 4, "theme": 7, "par": 65.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["Y", 5], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["L", 3], ["P", 4, 6], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["L", 3], ["Y", 5], ["P", 4, 6], ["T", -1], ["L", 3], ["P", 4, 8]]},
	{"name": "LAST GAUNTLET", "world": 4, "theme": 13, "par": 65.0, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["X", 6], ["P", 4, 6], ["T", 1], ["P", 4, 8]],
			[["T", 1], ["G", 3.0], ["P", 4, 8, -2.0], ["E", 4], ["P", 4, 6], ["T", -1], ["P", 4, 6]],
		]],
		["T", -1], ["X", 6], ["E", 4], ["Y", 5], ["F", 3], ["P", 4, 8], ["Z", 16], ["T", 1]]},
	{"name": "ABYSS GATE", "world": 4, "theme": 7, "par": 65.0, "puzzle": true, "steps": [
		["G", 2.5], ["P", 4, 6],
		["H", [
			[["G", 3.0], ["P", 4, 6], ["Q", 5], ["P", 4, 6, 2.0], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 6]],
		]],
		["T", 1], ["J"], ["Q", 5], ["P", 4, 6, 2.0], ["T", -1], ["O", 0, 6], ["P", 4, 8]]},
	{"name": "TREASURE SANCTUM", "world": 4, "theme": 8, "par": 70.0, "treasure": true, "steps": [
		["G", 2.5], ["P", 4, 6], ["C", 3.5], ["T", -1], ["W", 2], ["G", 2.5], ["P", 4, 4],
		["H", [
			[["T", 1], ["G", 3.0], ["P", 4, 8], ["C", 3.0], ["P", 4, 8], ["T", -1], ["P", 4, 8]],
			[["T", -1], ["G", 3.0], ["P", 4, 8, -2.0], ["K", 3.0], ["P", 4, 8], ["T", 1], ["P", 4, 6]],
		]],
		["D", 2, 6], ["G", 2.5], ["P", 4, 10]]}
]

var cfg: Dictionary
var theme: Dictionary
var spawn_point := Vector3(0, 1.5, -3)
var goal_pos := Vector3.ZERO
## W8 multi-route: every goal gate of the chamber, in build order (branch
## goals first, then the main route's goal). Reaching ANY one clears the level.
var goal_positions: Array[Vector3] = []
## Coins attainable on the route that ends at goal_positions[i] (shared prefix
## + that route's own pads). The all-coins star is judged per completed route.
var goal_route_coins: Array[int] = []
## Set when a goal gate is entered: coins attainable on the cleared route.
## -1 = no gate entered yet (fall back to coin_total).
var active_route_coins := -1
## 1 (single route) or 1 + number of fork branches.
var route_count := 1
var kill_y := -12.0
var checkpoints: Array[Vector3] = []
var nav: Array = []          # {pos, kind, ref} waypoints for the headless bot
var movers: Array = []
var spinners: Array = []
var vanish_blocks: Array = []
var blades: Array = []       # sliding kill blades {body, center, axis, amp, period, phase}
var crumbles: Array = []     # {body, col, mat, state, t}
var doors: Dictionary = {}   # id -> {body, col, mat, open}
var scythes: Array = []      # W4A swinging scythes {pivot, axis, amp, period, phase}
var gases: Array = []        # W4A timed spike traps {area, col, rig, base_y, rig_y, period, active, phase, is_on}
var floods: Array = []       # W4A rising flood water {area, mesh, period, phase, pad_top, cx, cz}
var pillars: Array = []      # W4A pillar elevators {body, center_y, amp, period, phase}
var sands: Array = []        # W4A sinking sand bodies (group "sand")
var key_taken := false       # W4A chamber key (J step) collected
var flags: Array = []        # {pos, mat} checkpoint flag visuals
var coin_total := 0
var time := 0.0

var _cursor := Vector3.ZERO
var _dir := 0
var _min_top := 0.0
var _boxes: Array = []
# W8 multi-route build state: route id -1 = shared prefix (before any fork),
# 0 = main route after a fork, 1..N = fork branches (in list order).
var _route_id := -1
var _next_route_id := 1
var _prefix_coins := 0
var _route_coin_map := {}
var _pending_forks: Array = []
var _cp_anchor := Vector3.ZERO
var _has_cp_anchor := false
var _have_primary := false
var _finish_emitted := false
var _shell_stats: Dictionary = {}   # InteriorShell.build() result (stats contract)
var _terrain_body: StaticBody3D
var _last_pad_w := 6.0            # width of the last placed pad (stripe sizing)
var _pending_landing := false     # gap landing edge awaiting its pad top height
var _last_gap := 0.0              # W4A3: distance of the most recent G step (0 after a pad);
                                  # flood wait point backs up by this so it sits on solid
                                  # ground even when a gap precedes the flood (VOID BRIDGE).
var _last_step_code := ""         # W10: step code of the previous _do_step (corner-square gate)
var torch_lights: Array = []      # tomb torch OmniLights (flicker in _physics_process)
var enemies: Array = []           # W10: live chaser enemies (Enemies.gd instances)
var deck_points: Array = []       # W10: lower-deck centres (screenshot harness)
# W5A visual polish (visual-only; no gameplay/nav/save impact):
var flame_mat: StandardMaterial3D  # shared torch flame material (energy flicker)
var rune_mat: StandardMaterial3D   # shared rune/accent material (slow pulse)
var treasure_mats: Array = []      # treasure materials (gold shimmer)
var treasure_lights: Array = []    # treasure OmniLights (warm pulse)
var _fx_used := 0                 # W4: particles spawned so far (budget guard)
var _props_root: Node3D = null    # W4: ThemeProps MultiMesh batch parent
var _shell_root: Node3D = null    # W4: ShellDressing MultiMesh batch parent
## W12 scene richness: landmarks placed by _build_landmarks() (visual only)
## and the weather emitter kind chosen by _build_weather() ("" = none).
var landmark_count := 0
var weather_kind := ""

signal finished(final_time: float)
signal coin_taken(pos: Vector3)
signal relic_taken(pos: Vector3)


func _ready() -> void:
	# W9: mutable per-build copy (par is extended for the long-course prefix).
	cfg = (LEVELS[clampi(Game.level_index, 0, LEVELS.size() - 1)] as Dictionary).duplicate(true)
	cfg["par"] = float(cfg["par"]) + SNAKE_PAR_EXTRA
	theme = THEMES[int(cfg["theme"])]
	# W4 PERF: MultiMesh batch roots (visual-only decor; collision/nav untouched).
	_props_root = Node3D.new()
	_props_root.name = "ThemeProps"
	add_child(_props_root)
	_shell_root = Node3D.new()
	_shell_root.name = "ShellDressing"
	add_child(_shell_root)
	var nav_s0 := nav.size()
	var box_s0 := _boxes.size()
	var ch_s0 := get_child_count()
	_pad(6, 6, 0, "start")
	_tag_route(nav_s0, box_s0, ch_s0)
	var steps: Array = _snake_steps(int(cfg.get("world", 0)), Game.level_index)
	steps.append_array(cfg["steps"])
	for i in range(steps.size()):
		_do_step(steps[i], steps[i + 1] if i + 1 < steps.size() else null)
	var nav_g0 := nav.size()
	var box_g0 := _boxes.size()
	var ch_g0 := get_child_count()
	_pad(6, 6, 0, "goal")
	_tag_route(nav_g0, box_g0, ch_g0)
	_build_pending_forks()
	route_count = maxi(1, _next_route_id)
	if not _have_primary and not goal_positions.is_empty():
		goal_pos = goal_positions[0]
	_spawn_enemies_and_packs()
	_build_collision()
	_build_chunk_meshes()
	_build_decorations()
	_build_theme_props()
	_build_pad_dressing()
	_build_landmarks()
	kill_y = _min_top - 12.0
	_build_interior_shell()
	_build_background()
	_flush_geo_batch(_props_root)
	_flush_geo_batch(_shell_root)
	_build_light()
	_build_rim_light()
	_build_dust()
	_build_weather()


## Spacious indoor shell (user request 2026-12-14): wraps the whole route in
## a wide room -- pit floor, 4 collision walls, beam-lattice ceiling with
## skylight gaps, pilasters, wall torch sconces and CC0 GLB dressing. Built
## after kill_y is known (the pit floor sits below it) and before
## _build_background (which stands down when the shell is active).
func _build_interior_shell() -> void:
	_shell_stats = InteriorShell.build(self, {
		"nav": nav, "boxes": _boxes, "min_top": _min_top,
		"kill_y": kill_y, "theme": theme, "level_index": Game.level_index,
		"spawn": spawn_point, "goal": goal_pos,
	})


## W9: forward distance covered by one snake-lane step code (same arithmetic
## as the _step builders: P -> l, G -> d, hazards -> their pad length).
func _snake_step_len(s: Array) -> float:
	match String(s[0]):
		"G":
			return float(s[1])
		"P":
			return float(s[2])
		"K", "X", "Y", "E", "U":
			return float(s[1])
		"N":
			return float(s[2])
		"F":
			return 1.2 + 2.2 * (float(int(s[1])) - 1.0) + 1.2
	return 0.0


## W9: one straight lane of exactly `target` metres, built from repeated
## [gap, pad, hazard, pad] cells (fits the wing palette) plus a closing pad.
## Ends on solid ground so the lane connector turn has a valid corner.
func _snake_lane_steps(target: float, haz: Array, phase: int) -> Array:
	var out: Array = []
	var acc := 0.0
	var hi := phase
	while true:
		var hz: Array = haz[hi % haz.size()]
		var cell := 2.0 + 6.0 + _snake_step_len(hz) + 6.0
		if acc + cell > target - 4.0:
			break
		out.append(["G", 2.0])
		out.append(["P", 4, 6])
		out.append(hz.duplicate())
		out.append(["P", 4, 6])
		acc += cell
		hi += 1
	var rem := target - acc
	if rem > 8.0:
		out.append(["G", 2.0])
		out.append(["P", 4, rem - 2.0])
	else:
		out.append(["P", 4, maxf(rem, 2.0)])
	return out


## W9: full serpentine prefix. Lanes alternate N/S heading; connectors always
## turn east by SNAKE_PITCH (gap + bridge pad), so all north-bound lanes end
## on the same north line while south ends step back lane by lane (corridor
## stays clear of the chamber's own fork subtree, which begins after the
## SNAKE_RUNWAY exit leg). Returns relative step codes -- heading-agnostic.
func _snake_steps(world: int, lvl: int) -> Array:
	var out: Array = []
	var haz: Array = SNAKE_HAZ[clampi(world, 0, SNAKE_HAZ.size() - 1)]
	var lens: Array = [SNAKE_LANE_LENS[0]]
	for i in range(1, SNAKE_LANE_LENS.size()):
		lens.append(SNAKE_LANE_LENS[i])
		lens.append(SNAKE_LANE_LENS[i])   # south leg, then north leg back to the line
	var phase := lvl * 3 + world
	for li in range(lens.size()):
		out.append_array(_snake_lane_steps(float(lens[li]), haz, phase))
		phase += 2
		if li < lens.size() - 1:
			var t := 1 if li % 2 == 0 else -1
			out.append(["T", t])
			out.append(["G", SNAKE_LATERAL_GAP])
			out.append(["P", 4, SNAKE_PITCH - SNAKE_LATERAL_GAP])
			out.append(["T", t])
	out.append(["P", 4, SNAKE_RUNWAY])
	return out


func _do_step(s: Array, next_step = null) -> void:
	var code := String(s[0])
	_last_step_code = code
	# W8: nav / box entries created by this step are tagged with the route
	# that built them (bot route filter + cross-route overlap test).
	var nav0 := nav.size()
	var box0 := _boxes.size()
	var child0 := get_child_count()
	# A gap landing stripe only makes sense on the pad that follows the gap.
	if code != "P" and code != "I":
		_pending_landing = false
	match code:
		"P": _pad(float(s[1]), float(s[2]), float(s[3]) if s.size() > 3 else 0.0, "normal")
		"I": _pad(float(s[1]), float(s[2]), 0.0, "ice")
		"G": _gap(float(s[1]))
		"L": _lava(float(s[1]))
		"M": _mover(float(s[1]))
		"B": _pad(3, 3, 0, "bounce")
		"V": _vanish(int(s[1]))
		"S": _spinner(float(s[1]))
		"T":
			# Corner waypoint so the headless bot walks the corner instead of
			# cutting it (turns added 2026-12-20: routes were all straight).
			# Pulled 0.5 back toward the previous pad so it sits on solid
			# ground even when the turn follows a pad edge.
			# SKIP when the next step is a climb: the climb's grab zone
			# mantles the bot up while it is still targeting this low corner,
			# lifting it >2.5 above the waypoint so the advance gate
			# (abs(to.y)<2.5) never opens -- the bot oscillates on the ledge
			# top forever (L0/L19/L29 stuck, 2026-12-20 clear sweep).
			if not (next_step is Array and String(next_step[0]) == "C"):
				nav.append({"pos": _cursor - DIRS[_dir] * 0.5 + Vector3(0, 0.6, 0),
						"kind": "normal", "ref": null})
			# W10: bigger turns -- widen the corner with a 6x6 square pad so
			# turns are roomy and readable. Only from solid pad ground, and
			# never when a gap / lava / spikes / lower-deck / climb follows
			# (the square would bridge into the hole).
			var nxt_code := ""
			if next_step is Array:
				nxt_code = String(next_step[0])
			if _last_step_code == "P" and nxt_code != "G" and nxt_code != "L" \
					and nxt_code != "K" and nxt_code != "Z" and nxt_code != "C":
				_corner_square(6.0)
			_dir = (_dir + int(s[1]) + 4) % 4
		"C": _climb(float(s[1]))
		"K": _spikes(float(s[1]))
		"X": _blade(float(s[1]))
		"F": _crumble(int(s[1]))
		"W": _lever(int(s[1]))
		"A": _plate(int(s[1]))
		"D": _door(int(s[1]), float(s[2]))
		"R": _relic(String(s[1]))
		"Y": _scythe(float(s[1]))
		"E": _gas(float(s[1]))
		"N": _sand(float(s[1]), float(s[2]))
		"U": _flood(float(s[1]))
		"J": _key()
		"O": _lockdoor(int(s[1]), float(s[2]))
		"Q": _pillar_elevator(float(s[1]))
		"Z": _lower_deck(float(s[1]))
		"H": _fork(s[1])
	_tag_route(nav0, box0, child0)


## W8: stamp every nav / box entry and child node added since
## (nav0, box0, child0) with the current route id. Entries already stamped
## (nested fork build) are left alone. The child tag feeds the cross-route
## hazard-overlap test (kill zones / solid dynamic bodies vs other routes' pads).
func _tag_route(nav0: int, box0: int, child0: int = -1) -> void:
	for i in range(nav0, nav.size()):
		if not (nav[i] as Dictionary).has("route"):
			nav[i]["route"] = _route_id
	for i in range(box0, _boxes.size()):
		if not (_boxes[i] as Dictionary).has("route"):
			_boxes[i]["route"] = _route_id
	if child0 >= 0:
		for i in range(child0, get_child_count()):
			var c := get_child(i)
			if not c.has_meta("route"):
				c.set_meta("route", _route_id)


## W8 multi-route fork: ["H", [[steps...], [steps...], ...]].
## The fork only queues its branches (and hands the parent route over to
## route id 0); the branches are built in _build_pending_forks() AFTER the
## parent route and its goal pad are complete. This keeps the parent route's
## hazard creation order (blade/scythe/gas/flood phase = index * step)
## byte-identical to a single-route chamber, so its timing (and the bot's
## wait windows) is unchanged by adding branches.
## Each branch is built from the fork cursor with its own step list (the
## branch starts with its own "T" turn step, which also drops the corner
## waypoint the bot needs) and closes with its own goal pad + gate; the fork
## state is restored for the next branch. A level with 2 branches therefore
## has 3 goal targets (main route + 2 branches).
## Note: one nesting level of forks is supported for route coin accounting
## (a nested fork inside a branch would not fold its ancestor's coins in).
func _fork(branches: Array) -> void:
	var parent_route := _route_id if _route_id >= 0 else 0
	_pending_forks.append({
		"cursor": _cursor, "dir": _dir, "last_pad_w": _last_pad_w,
		"last_gap": _last_gap, "cp_anchor": _cp_anchor, "cp_has": _has_cp_anchor,
		"branches": branches, "parent_route": parent_route,
	})
	_route_id = parent_route


## W8: build every queued fork branch (called from _ready after the parent
## route reached its own goal pad).
func _build_pending_forks() -> void:
	var fi := 0
	while fi < _pending_forks.size():
		var f: Dictionary = _pending_forks[fi]
		fi += 1
		for spec in f["branches"]:
			var bsteps: Array = spec
			_cursor = f["cursor"]
			_dir = int(f["dir"])
			_last_pad_w = float(f["last_pad_w"])
			_pending_landing = false
			_last_gap = float(f["last_gap"])
			_cp_anchor = f["cp_anchor"]
			_has_cp_anchor = bool(f["cp_has"])
			_route_id = _next_route_id
			_next_route_id += 1
			for j in range(bsteps.size()):
				_do_step(bsteps[j], bsteps[j + 1] if j + 1 < bsteps.size() else null)
			var nav0 := nav.size()
			var box0 := _boxes.size()
			var ch0 := get_child_count()
			_pad(6, 6, 0, "goal")
			_tag_route(nav0, box0, ch0)
		_route_id = int(f["parent_route"])


## Gap: advance the cursor and telegraph the takeoff edge with hazard
## stripes. The landing edge is striped when the next pad is placed (its
## top height is not known yet). Visual only -- no collision added.
func _gap(d: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	_edge_stripes(_cursor - dir * 0.3 + Vector3(0, 0.05, 0), dir, right, _last_pad_w)
	_pending_landing = true
	_last_gap = d
	_cursor += dir * d


## High-contrast yellow/black hazard stripes lying flat on a pad edge so the
## player can read exactly where the floor ends (gap telegraph). Alternating
## segments, slightly emissive yellow, no collision and no shadow casting.
func _edge_stripes(center: Vector3, dir: Vector3, right: Vector3, w: float) -> void:
	var n := maxi(2, int(round(w / 0.5)))
	var seg := w / float(n)
	# W4 PERF: stripe segments -> MultiMesh batch (yellow emissive / black).
	for i in range(n):
		var off := (float(i) - (float(n) - 1.0) / 2.0) * seg
		var size := Vector3(
			absf(right.x) * seg + absf(dir.x) * 0.6, 0.08,
			absf(right.z) * seg + absf(dir.z) * 0.6)
		if i % 2 == 0:
			# VFX2: muted ochre warning stripe (was neon yellow) -- still the
			# highest-contrast edge cue, but it no longer blows out the frame.
			_batch_add(_shell_root, "box", center + right * off, size,
					Color(0.82, 0.62, 0.16), 0.6, true)
		else:
			_batch_add(_shell_root, "box", center + right * off, size,
					Color(0.09, 0.08, 0.07), 0.9)


func _pad(w: float, l: float, dy: float, kind: String) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var top := _cursor.y + dy
	_last_pad_w = w
	if _pending_landing:
		_edge_stripes(_cursor + dir * 0.3 + Vector3(0, dy + 0.05, 0), dir, right, w)
		_pending_landing = false
	var center := Vector3(_cursor.x, top - THICK / 2.0, _cursor.z) + dir * (l / 2.0)
	var size := Vector3(
		absf(right.x) * w + absf(dir.x) * l, THICK,
		absf(right.z) * w + absf(dir.z) * l)
	_min_top = minf(_min_top, top)
	if kind == "ice" or kind == "bounce":
		_build_special_pad(center, size, kind)
	else:
		_boxes.append({"min": center - size / 2.0, "size": size, "gold": kind == "goal"})
	if kind == "start":
		spawn_point = center + Vector3(0, THICK / 2.0 + 1.5, 0)
		checkpoints.append(spawn_point)
		_cp_anchor = spawn_point
		_has_cp_anchor = true
		_build_flag(spawn_point)
	elif kind == "goal":
		# W8 multi-route: every goal pad gets its own gate; reaching ANY gate
		# clears the level. The gate remembers the coins of its own route.
		var gpos := center + Vector3(0, THICK / 2.0 + 1.5, 0)
		goal_positions.append(gpos)
		var gcoins := _route_coins(_route_id)
		goal_route_coins.append(gcoins)
		if _route_id <= 0 and not _have_primary:
			goal_pos = gpos
			_have_primary = true
		_build_finish_gate(center + Vector3(0, THICK / 2.0, 0), gcoins)
	elif l >= 5.0:
		var cp := _cursor + dir * 1.5 + Vector3(0, dy + 1.5, 0)
		if not _has_cp_anchor or cp.distance_to(_cp_anchor) > 5.0:
			checkpoints.append(cp)
			_cp_anchor = cp
			_has_cp_anchor = true
			_build_flag(cp)
			# Nav waypoint AT the checkpoint so respawn resumes forward (nearest
			# nav search would otherwise pick a waypoint before the checkpoint).
			# "cp": true marks it as a checkpoint waypoint (y = pad-top + 1.5,
			# not + 0.6) so theme props skip it instead of floating above.
			nav.append({"pos": cp, "kind": "normal", "ref": null, "cp": true})
	nav.append({"pos": _cursor + dir * (l / 2.0) + Vector3(0, dy + 0.6, 0), "kind": kind, "ref": null})
	# Coins sit mid-pad (away from the jump takeoff zone at the far edge) so
	# they are collectible on foot; short/bounce pads get none.
	if kind != "start" and kind != "goal" and kind != "bounce":
		if l >= 8.0:
			_spawn_coin(self, _cursor + dir * (l * 0.3) + Vector3(0, dy + 0.9, 0))
			_spawn_coin(self, _cursor + dir * (l * 0.6) + Vector3(0, dy + 0.9, 0))
		elif l >= 6.0:
			_spawn_coin(self, _cursor + dir * (l * 0.6) + Vector3(0, dy + 0.9, 0))
	_cursor += dir * l
	_cursor.y = top
	_last_gap = 0.0   # W4A3: a pad is solid ground; reset the gap-backup for wait points.


func _lava(d: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * (d / 2.0) + Vector3(0, -1.0, 0)
	var size := Vector3(
		absf(right.x) * 10.0 + absf(dir.x) * d, 0.5,
		absf(right.z) * 10.0 + absf(dir.z) * d)
	var area := Area3D.new()
	area.name = "Lava"
	area.add_to_group("lava")
	area.position = center
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	col.shape = sh
	area.add_child(col)
	area.body_entered.connect(_on_lava_entered)
	add_child(area)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = center
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.30, 0.05)
	mat.emission_enabled = true
	mat.emission = Color(0.9, 0.25, 0.02)
	mat.emission_energy_multiplier = 1.4
	mat.roughness = 0.6
	mi.material_override = mat
	add_child(mi)
	_cursor += dir * d


func _on_lava_entered(body: Node3D) -> void:
	if body.is_in_group("player") and body.has_method("respawn"):
		if OS.get_cmdline_user_args().has("lava_debug=1"):
			var ar := get_parent() as Area3D
			print("LAVA_TOUCH body=%s area_global=%s" % [body.position, ar.global_position if ar != null else Vector3.ZERO])
		body.respawn()


func _mover(d: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * (d / 2.0)
	var body := AnimatableBody3D.new()
	body.name = "Mover_%d" % movers.size()
	body.sync_to_physics = true
	body.position = center + Vector3(0, -THICK / 2.0, 0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(MOVER_SIZE, THICK, MOVER_SIZE)
	col.shape = sh
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(MOVER_SIZE, THICK, MOVER_SIZE)
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = theme["mover_col"]
	mat.roughness = 0.7
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)
	movers.append({"body": body, "center": center, "axis": right,
		"amp": 2.5, "period": 3.5, "phase": float(movers.size()) * 1.3})
	nav.append({"pos": center + Vector3(0, 0.6, 0), "kind": "mover", "ref": body})
	_spawn_coin(body, Vector3(0, THICK / 2.0 + 1.0, 0))
	_cursor += dir * d


func _vanish(n: float) -> void:
	var dir := DIRS[_dir]
	for i in range(int(n)):
		var c := _cursor + dir * (1.2 + 2.2 * i)
		var body := StaticBody3D.new()
		body.name = "Vanish_%d" % vanish_blocks.size()
		body.position = c + Vector3(0, -0.25, 0)
		var col := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(2, 0.5, 2)
		col.shape = sh
		body.add_child(col)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(2, 0.5, 2)
		mi.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.85, 0.55, 0.95)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.5
		mi.material_override = mat
		body.add_child(mi)
		add_child(body)
		var v := {"body": body, "col": col, "mat": mat,
			"period": 3.2, "solid": 2.0, "phase": -float(i) * 0.35, "is_solid": true}
		vanish_blocks.append(v)
		nav.append({"pos": c + Vector3(0, 0.6, 0), "kind": "vanish", "ref": v})
	_cursor += dir * (1.2 + 2.2 * (n - 1) + 1.2)


func _spinner(w: float) -> void:
	var dir := DIRS[_dir]
	var center := _cursor + dir * (w / 2.0)
	_pad(w, w, 0, "normal")
	var body := AnimatableBody3D.new()
	body.name = "Spinner_%d" % spinners.size()
	body.sync_to_physics = true
	body.position = center + Vector3(0, 0.55, 0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(w - 1.5, 0.5, 0.5)
	col.shape = sh
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w - 1.5, 0.5, 0.5)
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.25, 0.25)
	mat.roughness = 0.6
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)
	spinners.append({"body": body, "speed": 1.3})
	# Visual-only center pole (no collision: it would block the path).
	var pole := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.15
	cm.bottom_radius = 0.15
	cm.height = 1.4
	pole.mesh = cm
	pole.position = center + Vector3(0, 0.7, 0)
	var pm := StandardMaterial3D.new()
	pm.albedo_color = theme["stone"]
	pole.material_override = pm
	add_child(pole)


## --- Tomb mechanics -------------------------------------------------------

## Climbable ledge: a tall wall with an auto-mantle grab zone at its face.
func _climb(h: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var depth := 2.0
	var w := 4.0
	var base_y := _cursor.y
	var center := _cursor + dir * (depth / 2.0)
	var size := Vector3(
		absf(right.x) * w + absf(dir.x) * depth, h,
		absf(right.z) * w + absf(dir.z) * depth)
	var box_center := Vector3(center.x, base_y + h / 2.0, center.z)
	_boxes.append({"min": box_center - size / 2.0, "size": size, "gold": false})
	var top_y := base_y + h
	var zone := Area3D.new()
	zone.name = "Ledge_%d" % _special_count()
	zone.position = _cursor + dir * (-0.6) + Vector3(0, base_y + h / 2.0, 0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(absf(right.x) * w + absf(dir.x) * 2.0, h + 1.5, absf(right.z) * w + absf(dir.z) * 2.0)
	col.shape = sh
	zone.add_child(col)
	var mantle_top := _cursor + dir * (depth * 0.6) + Vector3(0, top_y + 0.75, 0)
	zone.body_entered.connect(_on_ledge_entered.bind(mantle_top))
	add_child(zone)
	# Single nav target at the ledge TOP: the grab zone auto-mantles the player
	# as it approaches, so the bot must aim high (a base waypoint would sit far
	# below the landing and never advance, walking the bot back off the wall).
	nav.append({"pos": _cursor + dir * 1.0 + Vector3(0, top_y + 0.6, 0), "kind": "normal", "ref": null})
	_min_top = minf(_min_top, base_y)
	_cursor += dir * depth
	_cursor.y = top_y


func _on_ledge_entered(body: Node3D, mantle_top: Vector3) -> void:
	if body.is_in_group("player") and body.has_method("start_mantle"):
		body.start_mantle(mantle_top)


## W10: axis-aligned square pad centred on the cursor -- widens a turn
## corner (6x6 instead of the 4-wide pad meeting). Pure floor: no nav,
## coins or checkpoint. Used by the "T" step.
func _corner_square(w: float) -> void:
	var top := _cursor.y
	var center := Vector3(_cursor.x, top - THICK / 2.0, _cursor.z)
	var size := Vector3(w, THICK, w)
	_boxes.append({"min": center - size / 2.0, "size": size, "gold": false})


## W10 lower deck ("Z" step): a hole blown in the upper course with a
## runnable lower route 6 m underneath, plus a climb back up at the far
## end. Both layers are playable: the deck carries coins, the climb
## returns to the upper course. Layout along +dir from the cursor:
##   [0 .. d]        hole (no upper pad) -- walk off the edge to drop in
##   [d .. d+3]      upper landing pad (solid ground after the climb)
##   deck slab       width 4, top at upper_top-6, spans [0 .. d]
##   climb wall      at [d .. d+2], top flush under the landing pad
##   mantle zone     at the wall base -> pulls the player to the landing
## Nav: deck-centre waypoint (bot drops in and runs), then the landing
## top (the mantle zone carries the bot up; the high waypoint never
## advances on its own, same trick as _climb).
func _lower_deck(d: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var upper_top := _cursor.y
	var drop := 6.0
	var lower_top := upper_top - drop
	var w := 4.0
	# Telegraph the drop: warning stripes on the upper edge.
	_edge_stripes(_cursor + dir * 0.3 + Vector3(0, 0.05, 0), dir, right, w)
	# Lower deck slab (solid).
	var deck_center := _cursor + dir * (d / 2.0) + Vector3(0, lower_top - THICK / 2.0, 0)
	var deck_size := Vector3(
		absf(right.x) * w + absf(dir.x) * d, THICK,
		absf(right.z) * w + absf(dir.z) * d)
	_boxes.append({"min": deck_center - deck_size / 2.0, "size": deck_size, "gold": false})
	_min_top = minf(_min_top, lower_top)
	# Upper landing pad after the hole (the climb exit lands here).
	var land_center := _cursor + dir * (d + 1.5) + Vector3(0, upper_top - THICK / 2.0, 0)
	var land_size := Vector3(
		absf(right.x) * w + absf(dir.x) * 3.0, THICK,
		absf(right.z) * w + absf(dir.z) * 3.0)
	_boxes.append({"min": land_center - land_size / 2.0, "size": land_size, "gold": false})
	# Climb wall at the deck end: top 0.1 below the landing pad (no z-fight).
	var climb_h := drop - 0.1
	var wall_center := _cursor + dir * (d + 1.0) + Vector3(0, lower_top + climb_h / 2.0, 0)
	var wall_size := Vector3(
		absf(right.x) * w + absf(dir.x) * 2.0, climb_h,
		absf(right.z) * w + absf(dir.z) * 2.0)
	_boxes.append({"min": wall_center - wall_size / 2.0, "size": wall_size, "gold": false})
	# Mantle zone at the wall base -> landing pad top.
	var zone := Area3D.new()
	zone.name = "Ledge_%d" % _special_count()
	zone.position = _cursor + dir * (d - 0.6) + Vector3(0, lower_top + climb_h / 2.0, 0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(absf(right.x) * w + absf(dir.x) * 2.0, climb_h + 1.5, absf(right.z) * w + absf(dir.z) * 2.0)
	col.shape = sh
	zone.add_child(col)
	var mantle_top := _cursor + dir * (d + 0.8) + Vector3(0, upper_top + 0.75, 0)
	zone.body_entered.connect(_on_ledge_entered.bind(mantle_top))
	add_child(zone)
	# Nav: run the deck, then aim at the landing top (mantle carries you up).
	nav.append({"pos": _cursor + dir * (d * 0.5) + Vector3(0, lower_top + 0.6, 0), "kind": "normal", "ref": null})
	nav.append({"pos": _cursor + dir * (d + 1.5) + Vector3(0, upper_top + 0.6, 0), "kind": "normal", "ref": null})
	deck_points.append(_cursor + dir * (d * 0.5) + Vector3(0, lower_top + 0.6, 0))
	# Deck loot: coins mid-deck + one health pack.
	_spawn_coin(self, _cursor + dir * (d * 0.35) + Vector3(0, lower_top + 0.9, 0))
	_spawn_coin(self, _cursor + dir * (d * 0.7) + Vector3(0, lower_top + 0.9, 0))
	HealthPackSpawn(self, _cursor + dir * (d * 0.55) + Vector3(0, lower_top + 0.8, 0))
	# Advance the upper cursor across the hole + landing pad.
	_cursor += dir * (d + 3.0)


## W10: health pack spawn helper (keeps _lower_deck readable).
func HealthPackSpawn(parent: Node3D, pos: Vector3) -> void:
	var HP := load("res://HealthPack.gd")
	if HP != null:
		HP.spawn(parent, pos)


## W10: populate the chamber with health packs + chaser enemies.
## Puzzle levels (cfg "puzzle": true -- lever/plate/key/door mechanics)
## stay enemy-free; every other level gets a world-flavoured pack of
## animals / dinosaurs / villains, and the last level of each world
## (index % 6 == 5) adds a boss that hunts from the start.
const BOSS_EVERY := 6
const ENEMY_POOLS := [
	["wolf", "bandit"],
	["raptor", "bandit"],
	["boar", "raptor"],
	["wolf", "trex"],
	["mummy", "trex"],
]


func _spawn_enemies_and_packs() -> void:
	# Main-route waypoints only (route -1 = shared prefix, 0 = primary).
	var pts: Array = []
	for n in nav:
		var r: int = int(n.get("route", -1))
		if r <= 0:
			pts.append(n["pos"])
	if pts.size() < 10:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 5000 + Game.level_index * 131
	var last := pts.size() - 1
	# Health packs: three along the course (always, even on puzzle levels).
	for f in [0.3, 0.6, 0.85]:
		HealthPackSpawn(self, pts[int(f * float(last))] + Vector3(0, 0.2, 0))
	var puzzle := bool(cfg.get("puzzle", false))
	if puzzle:
		return
	var world := int(cfg.get("world", 0))
	var pool: Array = ENEMY_POOLS[clampi(world, 0, ENEMY_POOLS.size() - 1)]
	var is_boss := Game.level_index % BOSS_EVERY == BOSS_EVERY - 1
	if is_boss:
		var boss_kind := "mummy_lord" if world >= 3 else "trex"
		var bp: Vector3 = pts[int(0.06 * float(last))]
		var boss := EnemiesSpawn(self, boss_kind, bp - Vector3(0, 0.6, 0), true)
		if boss != null:
			enemies.append(boss)
	var n_enemies := 3 + world
	for i in range(n_enemies):
		var f := 0.25 + 0.5 * float(i) / maxf(1.0, float(n_enemies - 1))
		var p: Vector3 = pts[int(f * float(last))]
		var kind: String = pool[rng.randi_range(0, pool.size() - 1)]
		var e := EnemiesSpawn(self, kind, p - Vector3(0, 0.6, 0), false)
		if e != null:
			enemies.append(e)


## W10: enemy factory wrapper (Enemies.gd adds itself to the group; the
## level keeps the `enemies` array in sync on death).
func EnemiesSpawn(parent: Node3D, kind: String, pos: Vector3, boss: bool) -> Node3D:
	var E := load("res://Enemies.gd")
	if E == null:
		return null
	return E.spawn(parent, kind, pos, boss)


## Spike pit: kill zone (respawn) with metal spike cones. Jump over it.
func _spikes(d: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * (d / 2.0) + Vector3(0, -0.6, 0)
	var size := Vector3(
		absf(right.x) * 10.0 + absf(dir.x) * d, 0.6,
		absf(right.z) * 10.0 + absf(dir.z) * d)
	var area := Area3D.new()
	area.name = "Spikes"
	area.add_to_group("lava")
	area.position = center
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	col.shape = sh
	area.add_child(col)
	area.body_entered.connect(_on_lava_entered)
	add_child(area)
	var n := maxi(1, int(d / 0.8))
	# W4 PERF: spike cones -> MultiMesh batch (shared cone mesh + material).
	var spike_mat := smat(Color(0.7, 0.72, 0.75), 0.4, false, 1.0, 0.5)
	for i in range(n):
		for j in range(3):
			_batch_add(_shell_root, "cone",
					_cursor + dir * (0.4 + 0.8 * i) + right * ((float(j) - 1.0) * 1.2) + Vector3(0, -0.25, 0),
					Vector3(0.44, 0.7, 0.44), Color(0.7, 0.72, 0.75), 0.4, false, spike_mat)
	_cursor += dir * d


## Sliding blade: a kill wall sweeping side-to-side across a pad. The bot
## waits at the near edge until the blade is displaced (blade_safe).
func _blade(w: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * (w / 2.0)
	var psize := Vector3(
		absf(right.x) * w + absf(dir.x) * w, THICK,
		absf(right.z) * w + absf(dir.z) * w)
	_boxes.append({"min": center + Vector3(0, -THICK / 2.0, 0) - psize / 2.0, "size": psize, "gold": false})
	var body := AnimatableBody3D.new()
	body.name = "Blade_%d" % blades.size()
	body.sync_to_physics = true
	body.position = center + Vector3(0, 1.5, 0)
	var bsize := Vector3(
		absf(right.x) * 0.4 + absf(dir.x) * 1.6, 3.0,
		absf(right.z) * 0.4 + absf(dir.z) * 1.6)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = bsize
	col.shape = sh
	body.add_child(col)
	var mi := MeshInstance3D.new()
	mi.mesh = _cached_box(bsize)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75, 0.78, 0.82)
	mat.metallic = 0.7
	mat.roughness = 0.3
	mi.material_override = mat
	body.add_child(mi)
	var area := Area3D.new()
	area.add_to_group("lava")
	var acol := CollisionShape3D.new()
	var ash := BoxShape3D.new()
	ash.size = bsize + Vector3(0.3, 0, 0.3)
	acol.shape = ash
	area.add_child(acol)
	area.body_entered.connect(_on_lava_entered)
	body.add_child(area)
	add_child(body)
	var b := {"body": body, "center": center, "axis": right,
		"amp": w * 0.5, "period": 5.0, "phase": float(blades.size()) * 1.7}
	blades.append(b)
	nav.append({"pos": _cursor + dir * 0.6 + Vector3(0, 0.6, 0), "kind": "blade", "ref": b})
	_cursor += dir * w


func blade_safe(b: Dictionary) -> bool:
	var phi := TAU * time / float(b["period"]) + float(b["phase"])
	var s := sin(phi)
	# W8: direction-aware. Fork branches also spawn blades, which shifts the
	# phase of the main-route blade (phase = blades.size() * 1.7); the old
	# |sin| > 0.45-only gate could then start the crossing while the blade was
	# sweeping back toward the path. Require far AND moving further away
	# (d|sin|/dphi > 0), same idea as scythe_safe.
	return absf(s) > 0.45 and s * cos(phi) > 0.0


## Crumbling floor: collapses 0.7s after being stepped on, respawns after 3s.
func _crumble(n: int) -> void:
	var dir := DIRS[_dir]
	for i in range(n):
		var c := _cursor + dir * (1.2 + 2.2 * i)
		var body := StaticBody3D.new()
		body.name = "Crumble_%d" % crumbles.size()
		body.position = c + Vector3(0, -0.25, 0)
		var col := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(2, 0.5, 2)
		col.shape = sh
		body.add_child(col)
		var mi := MeshInstance3D.new()
		mi.mesh = _cached_box(Vector3(2, 0.5, 2))
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.6, 0.5, 0.35)
		mat.roughness = 0.9
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.material_override = mat
		body.add_child(mi)
		add_child(body)
		var area := Area3D.new()
		area.position = c + Vector3(0, 0.4, 0)
		var acol := CollisionShape3D.new()
		var ash := BoxShape3D.new()
		ash.size = Vector3(2, 1.0, 2)
		acol.shape = ash
		area.add_child(acol)
		var cr := {"body": body, "col": col, "mat": mat, "state": "solid", "t": 0.0}
		area.body_entered.connect(_on_crumble_entered.bind(cr))
		add_child(area)
		crumbles.append(cr)
		nav.append({"pos": c + Vector3(0, 0.6, 0), "kind": "crumble", "ref": cr})
	_cursor += dir * (1.2 + 2.2 * (n - 1) + 1.2)


func _on_crumble_entered(body: Node3D, cr: Dictionary) -> void:
	if body.is_in_group("player") and cr["state"] == "solid":
		cr["state"] = "warning"
		cr["t"] = 0.0


## Lever: proximity-activated switch that opens a linked gate (latched).
func _lever(id: int) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * 1.0
	var psize := Vector3(absf(right.x) * 4 + absf(dir.x) * 3, THICK, absf(right.z) * 4 + absf(dir.z) * 3)
	var pc := _cursor + dir * 1.5
	_boxes.append({"min": pc + Vector3(0, -THICK / 2.0, 0) - psize / 2.0, "size": psize, "gold": false})
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.6, 0.4, 0.6)
	base.mesh = bm
	base.position = center + Vector3(0, 0.2, 0)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = theme["stone"]
	base.material_override = bmat
	add_child(base)
	var stick := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.15, 1.0, 0.15)
	stick.mesh = sm
	stick.position = center + Vector3(0, 0.9, 0)
	stick.rotation_degrees = Vector3(0, 0, -30)
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.8, 0.3, 0.2)
	stick.material_override = smat
	add_child(stick)
	var area := Area3D.new()
	area.position = center + Vector3(0, 0.8, 0)
	var col := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 1.4
	col.shape = sh
	area.add_child(col)
	area.body_entered.connect(_on_lever_entered.bind(id, stick))
	add_child(area)
	nav.append({"pos": center + Vector3(0, 0.6, 0), "kind": "lever", "ref": null})
	_cursor += dir * 2.0


func _on_lever_entered(body: Node3D, id: int, stick: MeshInstance3D) -> void:
	if body.is_in_group("player"):
		stick.rotation_degrees.z = 30
		open_door(id)


## Pressure plate: stepping on it opens a linked gate (latched).
func _plate(id: int) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * 1.0
	var psize := Vector3(absf(right.x) * 4 + absf(dir.x) * 3, THICK, absf(right.z) * 4 + absf(dir.z) * 3)
	var pc := _cursor + dir * 1.5
	_boxes.append({"min": pc + Vector3(0, -THICK / 2.0, 0) - psize / 2.0, "size": psize, "gold": false})
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.0, 0.15, 2.0)
	mi.mesh = bm
	mi.position = center + Vector3(0, 0.08, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.6, 0.7)
	mat.metallic = 0.4
	mi.material_override = mat
	add_child(mi)
	var area := Area3D.new()
	area.position = center + Vector3(0, 0.5, 0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(2.0, 1.0, 2.0)
	col.shape = sh
	area.add_child(col)
	area.body_entered.connect(_on_plate_entered.bind(id, mat))
	add_child(area)
	nav.append({"pos": center + Vector3(0, 0.6, 0), "kind": "plate", "ref": null})
	_cursor += dir * 2.0


func _on_plate_entered(body: Node3D, id: int, mat: StandardMaterial3D) -> void:
	if body.is_in_group("player"):
		mat.albedo_color = Color(0.3, 0.8, 0.4)
		open_door(id)


## Gate: a blocking wall opened by a linked lever/plate.
func _door(id: int, w: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * (w / 2.0)
	var psize := Vector3(
		absf(right.x) * w + absf(dir.x) * w, THICK,
		absf(right.z) * w + absf(dir.z) * w)
	_boxes.append({"min": center + Vector3(0, -THICK / 2.0, 0) - psize / 2.0, "size": psize, "gold": false})
	var body := StaticBody3D.new()
	body.name = "Door_%d" % id
	body.position = center + Vector3(0, 1.5, 0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(absf(right.x) * w + absf(dir.x) * 0.5, 3.0, absf(right.z) * w + absf(dir.z) * 0.5)
	col.shape = sh
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sh.size
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.45, 0.3)
	mat.roughness = 0.8
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)
	doors[id] = {"body": body, "col": col, "mat": mat, "open": false}
	nav.append({"pos": center + Vector3(0, 0.6, 0), "kind": "door", "ref": null})
	_cursor += dir * w


func open_door(id: int) -> void:
	if not doors.has(id):
		return
	var d: Dictionary = doors[id]
	if d["open"]:
		return
	d["open"] = true
	d["col"].set_deferred("disabled", true)
	d["mat"].albedo_color.a = 0.25
	var hud := get_node_or_null("../HUD")
	if hud != null and hud.has_method("toast"):
		hud.toast("GATE OPENED!")


## Relic: a golden idol collectible; 3 across the tomb unlock the treasure.
func _relic(id: String) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * 1.0
	var psize := Vector3(absf(right.x) * 4 + absf(dir.x) * 3, THICK, absf(right.z) * 4 + absf(dir.z) * 3)
	var pc := _cursor + dir * 1.5
	_boxes.append({"min": pc + Vector3(0, -THICK / 2.0, 0) - psize / 2.0, "size": psize, "gold": false})
	var area := Area3D.new()
	area.name = "Relic_%s" % id
	area.position = center + Vector3(0, 1.0, 0)
	var col := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.9
	col.shape = sh
	area.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.5, 0.7, 0.5)
	mi.mesh = bm
	mi.rotation_degrees = Vector3(0, 45, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.3)
	mat.emission_enabled = true
	mat.emission = Color(0.6, 0.5, 0.1)
	mat.metallic = 0.7
	mat.roughness = 0.3
	mi.material_override = mat
	area.add_child(mi)
	area.body_entered.connect(_on_relic_entered.bind(id, area))
	add_child(area)
	nav.append({"pos": center + Vector3(0, 0.6, 0), "kind": "relic", "ref": null})
	_cursor += dir * 2.0


func _on_relic_entered(body: Node3D, id: String, area: Area3D) -> void:
	if body.is_in_group("player"):
		Game.add_relic(id)
		relic_taken.emit(area.global_position)
		area.queue_free()


## W4A swinging scythe: a pendulum blade sweeping side-to-side across the
## path. The blade only moves along the right axis, so standing before the
## sweep pad is always safe; the bot waits until scythe_safe() (blade near
## an extreme and moving away) then crosses the center.
func _scythe(w: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * (w / 2.0)
	var s := {"axis": dir, "amp": 1.0, "period": 5.5, "phase": float(scythes.size()) * 2.1}
	scythes.append(s)
	# Bot wait point BEFORE the sweep pad (added before _pad so it precedes
	# the pad-center waypoint in nav order).
	nav.append({"pos": _cursor - dir * 0.8 + Vector3(0, 0.6, 0), "kind": "scythe", "ref": s})
	_pad(w, w, 0, "normal")
	var pivot := AnimatableBody3D.new()
	pivot.name = "Scythe_%d" % scythes.size()
	pivot.sync_to_physics = true
	pivot.position = center + Vector3(0, 3.2, 0)
	var arm := MeshInstance3D.new()
	arm.mesh = _cached_box(Vector3(0.14, 2.4, 0.14))
	arm.position = Vector3(0, -1.2, 0)
	var amat := StandardMaterial3D.new()
	amat.albedo_color = Color(0.35, 0.3, 0.25)
	amat.roughness = 0.8
	arm.material_override = amat
	pivot.add_child(arm)
	var blade := MeshInstance3D.new()
	blade.mesh = _cached_box(Vector3(1.7, 0.55, 0.22))
	blade.position = Vector3(0, -2.45, 0)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.78, 0.8, 0.84)
	bmat.metallic = 0.75
	bmat.roughness = 0.25
	blade.material_override = bmat
	pivot.add_child(blade)
	var area := Area3D.new()
	area.add_to_group("lava")
	var acol := CollisionShape3D.new()
	var ash := BoxShape3D.new()
	ash.size = Vector3(1.9, 0.8, 0.5)
	acol.shape = ash
	area.add_child(acol)
	area.position = Vector3(0, -2.45, 0)
	area.body_entered.connect(_on_lava_entered)
	pivot.add_child(area)
	add_child(pivot)
	s["pivot"] = pivot
	_cursor += dir * w


## Bot timing helper: true when the scythe blade is near a swing extreme and
## moving away from the path center (center stays clear for the crossing).
func scythe_safe(s: Dictionary) -> bool:
	var phi := TAU * time / float(s["period"]) + float(s["phase"])
	var off := sin(sin(phi))  # normalized blade offset, -0.84..0.84
	return absf(off) > 0.62 and sin(phi) * cos(phi) >= 0.0


## W4A timed trap over the path pad (armed 1.6s / safe 3.0s). W6: the old
## translucent green "gas" box read as an abstract jelly block, so the visual
## is now a rising spike trap - metal cones retract flush with the pad while
## safe and rise when the trap arms. Timing, collision and bot logic
## (gas_safe) are unchanged; the bot still waits before the pad until safe.
func _gas(d: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * (d / 2.0)
	var g := {"period": 4.6, "active": 1.6, "phase": float(gases.size()) * 1.9, "is_on": false}
	gases.append(g)
	nav.append({"pos": _cursor - dir * 0.8 + Vector3(0, 0.6, 0), "kind": "gas", "ref": g})
	_pad(4.0, d, 0, "normal")
	var area := Area3D.new()
	area.name = "Gas_%d" % gases.size()
	area.add_to_group("lava")
	# W6-fix: kill zone must match the spike visuals exactly. The old box
	# (2.6 tall, 4.6 wide, floating at +1.3) was a leftover from the gas
	# cloud era - players died in mid-air 1.6 m above the visible spike tips
	# and at pad edges with no spikes. Now: 1.0 tall (spike height) sitting
	# on the pad surface, 3.8 wide (covers the 5 spike rows, pad is 4.0).
	area.position = center + Vector3(0, 0.5, 0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(
		absf(right.x) * 3.8 + absf(dir.x) * (d - 0.4), 1.0,
		absf(right.z) * 3.8 + absf(dir.z) * (d - 0.4))
	col.shape = sh
	area.add_child(col)
	area.body_entered.connect(_on_lava_entered)
	add_child(area)
	g["area"] = area
	g["col"] = col
	# Vent grates at both ends (visual telegraph).
	for e in [-1.0, 1.0]:
		var grate := MeshInstance3D.new()
		var gm := BoxMesh.new()
		gm.size = Vector3(1.2, 0.12, 1.2)
		grate.mesh = gm
		grate.position = _cursor + dir * (0.3 if e < 0.0 else d - 0.3) + Vector3(0, 0.06, 0)
		var gmat := StandardMaterial3D.new()
		gmat.albedo_color = Color(0.2, 0.25, 0.2)
		gmat.metallic = 0.5
		gmat.roughness = 0.5
		grate.material_override = gmat
		add_child(grate)
	# W6: rising spike trap. Cones share the spike-pit metal look; the rig
	# starts retracted (hidden inside the pad) and rises when the trap arms.
	var rig := Node3D.new()
	rig.name = "TrapSpikes_%d" % gases.size()
	rig.position = center
	var spike_h := 1.0
	var n := maxi(1, int(d / 0.8))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh_cone()
	mm.instance_count = n * 5
	var i := 0
	for a in range(n):
		for j in range(5):
			# W6-fix: 5 rows (-1.6..1.6) so the spike field covers the whole
			# kill zone (3.8 wide); the old 3 rows only covered +-1.45.
			var pos := dir * (0.4 + 0.8 * a) + right * ((float(j) - 2.0) * 0.8) + Vector3(0, spike_h / 2.0, 0)
			mm.set_instance_transform(i, _scale_basis(pos, Vector3(0.5, spike_h, 0.5)))
			i += 1
	var smi := MultiMeshInstance3D.new()
	smi.multimesh = mm
	smi.material_override = smat(Color(0.7, 0.72, 0.75), 0.4, false, 1.0, 0.5)
	smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.add_child(smi)
	add_child(rig)
	g["rig"] = rig
	g["base_y"] = center.y
	g["rig_y"] = -1.05
	rig.position.y = center.y - 1.05
	_cursor += dir * d


## Bot timing helper: true when the gas is off with enough margin to cross.
func gas_safe(g: Dictionary) -> bool:
	if g["is_on"]:
		return false
	var t := fmod(time + float(g["phase"]), float(g["period"]))
	return float(g["period"]) - t > 1.2


## W4A sinking sand: a slow pad that sinks the player who lingers on it.
## Keep moving! (Player.gd applies the slow + sink; sinking fully respawns.)
func _sand(w: float, l: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * (l / 2.0)
	var size := Vector3(
		absf(right.x) * w + absf(dir.x) * l, THICK,
		absf(right.z) * w + absf(dir.z) * l)
	var body := StaticBody3D.new()
	body.name = "Sand_%d" % sands.size()
	body.add_to_group("sand")
	body.position = center + Vector3(0, -THICK / 2.0, 0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	col.shape = sh
	body.add_child(col)
	var mi := MeshInstance3D.new()
	mi.mesh = _cached_box(size)
	mi.position = body.position
	var mat := StandardMaterial3D.new()
	# W4C-fix: sinking sand must be readable at a glance (visual critic blocker).
	# Fixed warm sand color (theme-independent) + a raised inner sand mound and
	# corner posts as telegraph, so players can see "this pad sinks" before
	# stepping on it. Orientation-independent (no dir-dependent rim math).
	mat.albedo_color = Color(0.87, 0.72, 0.42)
	mat.roughness = 1.0
	mi.material_override = mat
	body.add_child(mi)
	# Raised inner mound: smaller box on top, slightly darker - reads as a sand pile.
	var mound := MeshInstance3D.new()
	var mbm := BoxMesh.new()
	var mound_size := size
	mound_size.x = maxf(size.x - 0.5, 0.3)
	mound_size.z = maxf(size.z - 0.5, 0.3)
	mound_size.y = 0.12
	mbm.size = mound_size
	mound.mesh = mbm
	var mound_mat := StandardMaterial3D.new()
	mound_mat.albedo_color = Color(0.78, 0.62, 0.34)
	mound_mat.roughness = 1.0
	mound.material_override = mound_mat
	mound.position = body.position + Vector3(0, THICK / 2.0 + 0.06, 0)
	add_child(mound)
	# Corner posts: 4 small dark posts at the pad corners (visual telegraph).
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.45, 0.33, 0.16)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			var pbm := BoxMesh.new()
			pbm.size = Vector3(0.16, 0.3, 0.16)
			post.mesh = pbm
			post.material_override = post_mat
			post.position = body.position + Vector3(
				sx * (size.x / 2.0 - 0.12), THICK / 2.0 + 0.15,
				sz * (size.z / 2.0 - 0.12))
			add_child(post)
	# W5A: drifting sand grains over the pad (12 particles, always on --
	# the pad is always dangerous; visual only).
	var sand_fx := _make_fx(12, body.position + Vector3(0, THICK / 2.0 + 0.5, 0),
			Color(0.9, 0.76, 0.45, 0.85), 1.2, 0.1, 0.35, false, -0.6,
			Vector3(maxf(size.x / 2.0 - 0.3, 0.2), 0.05, maxf(size.z / 2.0 - 0.3, 0.2)),
			30.0)
	if sand_fx != null:
		add_child(sand_fx)
	add_child(body)
	sands.append(body)
	nav.append({"pos": center + Vector3(0, 0.6, 0), "kind": "sand", "ref": null})
	_cursor += dir * l


## W4A rising flood: a pad under a water level that rises and falls. Cross
## while the water recedes (flood_safe); standing in high water respawns.
func _flood(d: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * (d / 2.0)
	var pad_top := _cursor.y
	var f := {"period": 7.0, "phase": float(floods.size()) * 2.6, "pad_top": pad_top,
		"cx": center.x, "cz": center.z}
	floods.append(f)
	# W4A3: wait point sits 0.8 before the flood pad, backed up further by any
	# gap that precedes the flood (_last_gap) so it lands on solid ground. Without
	# this a gap-before-flood (VOID BRIDGE) put the wait point inside the gap, the
	# bot could never wait for the water, and it jumped in at a random phase.
	nav.append({"pos": _cursor - dir * (0.8 + _last_gap) + Vector3(0, 0.6, 0), "kind": "flood", "ref": f})
	_pad(4.0, d, 0, "normal")
	var wsize := Vector3(
		absf(right.x) * 10.0 + absf(dir.x) * d, 2.4,
		absf(right.z) * 10.0 + absf(dir.z) * d)
	var area := Area3D.new()
	area.name = "Flood_%d" % floods.size()
	area.add_to_group("lava")
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = wsize
	col.shape = sh
	area.add_child(col)
	area.body_entered.connect(_on_lava_entered)
	add_child(area)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = wsize
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.5, 0.85, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.2
	mi.material_override = mat
	add_child(mi)
	f["area"] = area
	f["mesh"] = mi
	_cursor += dir * d


## Water surface height for a flood (top of the kill volume).
func flood_water_top(f: Dictionary) -> float:
	var phi := TAU * time / float(f["period"]) + float(f["phase"])
	return float(f["pad_top"]) - 1.7 + 1.05 * (1.0 + sin(phi))


## Bot timing helper: true when the pad is dry and the water is receding
## (stays dry for the whole crossing).
func flood_safe(f: Dictionary) -> bool:
	var phi := TAU * time / float(f["period"]) + float(f["phase"])
	return flood_water_top(f) < float(f["pad_top"]) - 0.25 and cos(phi) < 0.15


## W4A golden key: collect it to open the locked gate (O) in this chamber.
func _key() -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * 1.0
	var psize := Vector3(absf(right.x) * 4 + absf(dir.x) * 3, THICK, absf(right.z) * 4 + absf(dir.z) * 3)
	var pc := _cursor + dir * 1.5
	_boxes.append({"min": pc + Vector3(0, -THICK / 2.0, 0) - psize / 2.0, "size": psize, "gold": false})
	var area := Area3D.new()
	area.name = "Key"
	area.position = center + Vector3(0, 1.1, 0)
	var col := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 1.3
	col.shape = sh
	area.add_child(col)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.25)
	mat.emission_enabled = true
	mat.emission = Color(0.7, 0.55, 0.1)
	mat.metallic = 0.8
	mat.roughness = 0.25
	var shaft := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.18, 0.55, 0.18)
	shaft.mesh = sm
	shaft.position = Vector3(0, -0.1, 0)
	shaft.material_override = mat
	area.add_child(shaft)
	var head := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.4, 0.4, 0.12)
	head.mesh = hm
	head.position = Vector3(0, 0.35, 0)
	head.material_override = mat
	area.add_child(head)
	area.body_entered.connect(_on_key_entered.bind(area))
	add_child(area)
	nav.append({"pos": center + Vector3(0, 0.6, 0), "kind": "key", "ref": null})
	_cursor += dir * 2.0


func _on_key_entered(body: Node3D, area: Area3D) -> void:
	if body.is_in_group("player") and not key_taken:
		key_taken = true
		var hud := get_node_or_null("../HUD")
		if hud != null and hud.has_method("toast"):
			hud.toast("KEY FOUND!")
		area.queue_free()


## W4A locked gate: like a door (D) but opened by the chamber key (J) on
## contact instead of a lever/plate. A trigger zone in front checks the key.
func _lockdoor(id: int, w: float) -> void:
	var dir := DIRS[_dir]
	var right := DIRS[(_dir + 1) % 4]
	var center := _cursor + dir * (w / 2.0)
	var psize := Vector3(
		absf(right.x) * w + absf(dir.x) * w, THICK,
		absf(right.z) * w + absf(dir.z) * w)
	_boxes.append({"min": center + Vector3(0, -THICK / 2.0, 0) - psize / 2.0, "size": psize, "gold": false})
	var body := StaticBody3D.new()
	body.name = "LockDoor_%d" % id
	body.position = center + Vector3(0, 1.5, 0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(absf(right.x) * w + absf(dir.x) * 0.5, 3.0, absf(right.z) * w + absf(dir.z) * 0.5)
	col.shape = sh
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sh.size
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.3, 0.38)
	mat.metallic = 0.6
	mat.roughness = 0.4
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	body.add_child(mi)
	# Keyhole emblem (visual).
	var hole := MeshInstance3D.new()
	var km := BoxMesh.new()
	km.size = Vector3(0.55, 0.5, 0.3)
	hole.mesh = km
	hole.position = Vector3(0, 0.2, 0)
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(1.0, 0.85, 0.25)
	hmat.emission_enabled = true
	hmat.emission = Color(0.6, 0.5, 0.1)
	hole.material_override = hmat
	body.add_child(hole)
	add_child(body)
	doors[id] = {"body": body, "col": col, "mat": mat, "open": false}
	# Trigger zone in front of the door: opens when the player carries the key.
	var trig := Area3D.new()
	trig.position = _cursor - dir * 1.0 + Vector3(0, 1.2, 0)
	var tcol := CollisionShape3D.new()
	var tsh := SphereShape3D.new()
	tsh.radius = 1.8
	tcol.shape = tsh
	trig.add_child(tcol)
	trig.body_entered.connect(_on_lockdoor_entered.bind(id))
	add_child(trig)
	nav.append({"pos": center + Vector3(0, 0.6, 0), "kind": "door", "ref": null})
	_cursor += dir * w


func _on_lockdoor_entered(body: Node3D, id: int) -> void:
	if not body.is_in_group("player"):
		return
	if key_taken:
		open_door(id)
	else:
		var hud := get_node_or_null("../HUD")
		if hud != null and hud.has_method("toast"):
			hud.toast("NEED THE KEY!")


## W4A stone pillar elevator: a vertical mover across a gap. Design rule:
## the pad after a Q step sits 2.0 higher (dy=2.0). The bot waits at the
## near edge, boards when the platform top is below its feet and descending,
## rides up, and steps off near the top.
func _pillar_elevator(d: float) -> void:
	var dir := DIRS[_dir]
	var center := _cursor + dir * (d / 2.0)
	var base_y := _cursor.y
	var body := AnimatableBody3D.new()
	body.name = "Pillar_%d" % pillars.size()
	body.sync_to_physics = true
	body.position = center + Vector3(0, base_y + 0.2, 0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(3.6, THICK, 3.6)
	col.shape = sh
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sh.size
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = theme["mover_col"]
	mat.roughness = 0.7
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)
	var p := {"body": body, "center_y": base_y + 0.2, "amp": 1.6,
		"period": 6.0, "phase": float(pillars.size()) * 1.7}
	pillars.append(p)
	nav.append({"pos": center + Vector3(0, 0.6, 0), "kind": "pillar", "ref": p})
	_cursor += dir * d


## Pillar platform top height (for the bot's board/ride gates).
func pillar_top(p: Dictionary) -> float:
	return (p["body"] as Node3D).position.y + THICK / 2.0


## True when the bot may board the pillar (top below feet, descending).
func pillar_boardable(p: Dictionary, feet_y: float) -> bool:
	var phi := TAU * time / float(p["period"]) + float(p["phase"])
	return pillar_top(p) <= feet_y - 0.35 and cos(phi) <= 0.2


func _build_special_pad(center: Vector3, size: Vector3, kind: String) -> void:
	var body := StaticBody3D.new()
	body.name = "%s_%d" % [kind.capitalize(), _special_count()]
	body.add_to_group(kind)
	body.position = center
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	col.shape = sh
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	if kind == "ice":
		mat.albedo_color = Color(0.65, 0.85, 0.98)
		mat.roughness = 0.12
		mat.metallic = 0.15
	else:
		mat.albedo_color = Color(1.0, 0.75, 0.1)
		mat.emission_enabled = true
		mat.emission = Color(0.5, 0.32, 0.02)
		mat.roughness = 0.5
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)


var _special_n := 0
func _special_count() -> int:
	_special_n += 1
	return _special_n


func _build_flag(cp: Vector3) -> void:
	# W9: long courses add 6x more checkpoints -- share the two flag meshes
	# (static cache) instead of a new BoxMesh per flag (unique-mesh diet).
	var pole := MeshInstance3D.new()
	pole.mesh = _cached_box(Vector3(0.12, 1.7, 0.12))
	pole.position = cp + Vector3(0, -0.65, 0)
	pole.material_override = smat(Color(0.85, 0.85, 0.9), 1.0)
	add_child(pole)
	var flag := MeshInstance3D.new()
	flag.mesh = _cached_box(Vector3(0.75, 0.45, 0.08))
	flag.position = cp + Vector3(0.42, 0.55, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.25, 0.25)
	flag.material_override = mat
	add_child(flag)
	flags.append({"pos": cp, "mat": mat})


func activate_flag(cp: Vector3) -> void:
	for f in flags:
		if f["pos"].distance_to(cp) < 0.1:
			f["mat"].albedo_color = Color(0.25, 0.9, 0.35)
			return


func _build_collision() -> void:
	_terrain_body = StaticBody3D.new()
	_terrain_body.name = "TerrainBody"
	add_child(_terrain_body)
	for b in _boxes:
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = b["size"]
		col.shape = shape
		col.position = b["min"] + b["size"] / 2.0
		_terrain_body.add_child(col)


func _build_chunk_meshes() -> void:
	var chunk_quads := {}
	for b in _boxes:
		var mn: Vector3 = b["min"]
		var sz: Vector3 = b["size"]
		var gold: bool = b["gold"]
		var nx := int(sz.x / VOXEL)
		var nz := int(sz.z / VOXEL)
		for ix in range(nx):
			for iz in range(nz):
				var x0 := mn.x + ix * VOXEL
				var z0 := mn.z + iz * VOXEL
				var key := _chunk_key(x0, z0)
				if not chunk_quads.has(key):
					chunk_quads[key] = []
				(chunk_quads[key] as Array).append({"x0": x0, "z0": z0, "gold": gold, "y": mn.y + sz.y})
		var key0 := _chunk_key(mn.x, mn.z)
		if not chunk_quads.has(key0):
			chunk_quads[key0] = []
		(chunk_quads[key0] as Array).append({"side": true, "box_min": mn, "box_size": sz, "gold": gold})
	for key in chunk_quads:
		_build_single_mesh(key, chunk_quads[key])


func _chunk_key(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor(x / CHUNK)), int(floor(z / CHUNK)))


func _build_single_mesh(key: Vector2i, quads: Array) -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for q in quads:
		if q.has("side"):
			_emit_sides(verts, normals, colors, q["box_min"], q["box_size"], q["gold"])
		else:
			_emit_top(verts, normals, colors, q["x0"], q["z0"], q["gold"], q["y"])
	if verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9
	# VFX2: world-triplanar stone/sand mottling + bump + faint rim so the
	# voxel terrain reads as weathered rock (no UVs needed; triplanar maps
	# from world position).
	GlowFx.decorate(mat, 0.45, 0.12, 0.5)
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = "Chunk_%d_%d" % [key.x, key.y]
	mi.mesh = mesh
	add_child(mi)


## VFX2: per-voxel colour jitter so large pad tops stop reading as one flat
## saturated slab. Deterministic (hash of world position) -- no RNG state.
static func _voxel_tint(x: float, z: float) -> float:
	var h := int(floor(x * 2.0)) * 73856093 ^ int(floor(z * 2.0)) * 19349663
	h = (h >> 8) ^ h
	return float(h % 100) / 100.0


func _emit_top(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, x0: float, z0: float, gold: bool, y: float) -> void:
	var c: Color = Color(1.0, 0.8, 0.2) if gold else theme["grass"]
	if not gold:
		# VFX2: desaturate + darken the raw theme colour, then jitter per
		# voxel -- weathered stone/sand instead of neon checker.
		c = c.darkened(0.18)
		c = Color(c.r * 0.82 + 0.09, c.g * 0.82 + 0.085, c.b * 0.82 + 0.08)
		var t := _voxel_tint(x0, z0)
		c = c.darkened(0.04 + 0.10 * t)
	var a := Vector3(x0, y, z0)
	var b := Vector3(x0 + VOXEL, y, z0)
	var cc := Vector3(x0 + VOXEL, y, z0 + VOXEL)
	var d := Vector3(x0, y, z0 + VOXEL)
	var n := Vector3.UP
	verts.append_array([a, b, cc, a, cc, d])
	for i in range(6):
		normals.append(n)
		colors.append(c)


func _emit_sides(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, mn: Vector3, sz: Vector3, gold: bool) -> void:
	var c: Color = Color(1.0, 0.8, 0.2) if gold else theme["dirt"]
	if not gold:
		# VFX2: same weathering treatment as the tops (darker strata sides).
		c = c.darkened(0.22)
		c = Color(c.r * 0.82 + 0.09, c.g * 0.82 + 0.085, c.b * 0.82 + 0.08)
	var y0 := mn.y
	var y1 := mn.y + sz.y
	var x0 := mn.x
	var x1 := mn.x + sz.x
	var z0 := mn.z
	var z1 := mn.z + sz.z
	_quads(verts, normals, colors, [Vector3(x0, y0, z1), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1)], Vector3.LEFT, c)
	_quads(verts, normals, colors, [Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0)], Vector3.RIGHT, c)
	_quads(verts, normals, colors, [Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x1, y1, z1)], Vector3.BACK, c)
	_quads(verts, normals, colors, [Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0)], Vector3.FORWARD, c)


func _quads(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, corners: Array, n: Vector3, c: Color) -> void:
	verts.append_array([corners[0], corners[1], corners[2], corners[0], corners[2], corners[3]])
	for i in range(6):
		normals.append(n)
		colors.append(c)


func _spawn_coin(parent: Node3D, lpos: Vector3) -> void:
	var coin := Area3D.new()
	coin.set_script(load("res://Coin.gd"))
	coin.position = lpos
	var col := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.55
	col.shape = sh
	coin.add_child(col)
	var mi := MeshInstance3D.new()
	# W4 PERF: share one cylinder mesh across all coins (unique-mesh diet).
	mi.mesh = _coin_mesh_get()
	mi.rotation_degrees = Vector3(90, 0, 0)
	# W9: coins are 6x more numerous on long courses -- share one material
	# (identical look, no per-coin mutation) so draw batching stays intact.
	mi.material_override = _coin_mat_get()
	coin.add_child(mi)
	coin.collected.connect(_on_coin_collected)
	parent.add_child(coin)
	coin_total += 1
	# W8: attribute the coin to the route being built (prefix = shared).
	if _route_id < 0:
		_prefix_coins += 1
	else:
		_route_coin_map[_route_id] = int(_route_coin_map.get(_route_id, 0)) + 1


## W8: coins attainable on the route that ends at a goal of route `rid`
## (shared prefix coins + that route's own coins).
func _route_coins(rid: int) -> int:
	return _prefix_coins + int(_route_coin_map.get(rid, 0))


## W8: goal gate nearest to a world position (HUD progress bar target).
func nearest_goal(pos: Vector3) -> Vector3:
	if goal_positions.is_empty():
		return goal_pos
	var best := 0
	var bd := INF
	for i in range(goal_positions.size()):
		var d := pos.distance_squared_to(goal_positions[i])
		if d < bd:
			bd = d
			best = i
	return goal_positions[best]


## W8: how many coins the route nearest to `pos` holds (HUD denominator).
func coins_for_route_at(pos: Vector3) -> int:
	if goal_positions.is_empty() or goal_route_coins.size() != goal_positions.size():
		return coin_total
	var best := 0
	var bd := INF
	for i in range(goal_positions.size()):
		var d := pos.distance_squared_to(goal_positions[i])
		if d < bd:
			bd = d
			best = i
	return int(goal_route_coins[best])


func _on_coin_collected(pos: Vector3) -> void:
	coin_taken.emit(pos)


func _build_finish_gate(pad_top_center: Vector3, route_coins: int = 0) -> void:
	var area := Area3D.new()
	area.name = "GoalArea"
	area.position = pad_top_center + Vector3(0, 1.5, 0)
	area.set_meta("route_coins", route_coins)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(6, 3, 6)
	col.shape = shape
	area.add_child(col)
	area.body_entered.connect(_on_goal_entered.bind(area))
	add_child(area)
	var is_treasure := bool(cfg.get("treasure", false))
	# W4 PERF: gate pillars -> MultiMesh batch (emissive trim, reads at goal).
	var pillar_mat := smat(Color(1.0, 0.85, 0.25) if is_treasure else Color(1.0, 0.8, 0.2),
			0.5, true, 1.6 if is_treasure else 1.0)
	for px in [-2.8, 2.8]:
		_batch_add(_props_root, "box", pad_top_center + Vector3(px, 2.0, 0),
				Vector3(0.6, 4.0, 0.6), Color(1.0, 0.85, 0.25), 0.5, true, pillar_mat)
	# W4C-fix: treasure finale gets gold dressing (visual critic blocker) -
	# a treasure pile + warm golden light so the 30-chamber payoff reads as
	# special, not a generic finish gate.
	if is_treasure:
		_build_treasure_decor(pad_top_center)


func _build_treasure_decor(pad_top_center: Vector3) -> void:
	# Treasure pile: stacked gold boxes + a few gem spheres around the goal.
	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(1.0, 0.78, 0.15)
	gold_mat.metallic = 0.8
	gold_mat.roughness = 0.25
	gold_mat.emission_enabled = true
	gold_mat.emission = Color(0.5, 0.35, 0.05)
	gold_mat.emission_energy_multiplier = 0.8
	var gem_mat := StandardMaterial3D.new()
	gem_mat.albedo_color = Color(0.9, 0.2, 0.3)
	gem_mat.emission_enabled = true
	gem_mat.emission = Color(0.6, 0.1, 0.15)
	gem_mat.emission_energy_multiplier = 1.0
	# Central pile: 3 stacked boxes shrinking upward (W4 PERF: batched).
	var pile_sizes := [Vector3(1.6, 0.5, 1.6), Vector3(1.1, 0.45, 1.1), Vector3(0.6, 0.4, 0.6)]
	var y := pad_top_center.y + 0.25
	for s in pile_sizes:
		_batch_add(_props_root, "box", pad_top_center + Vector3(0, y, 0), s,
				Color(1.0, 0.78, 0.15), 0.25, true, gold_mat)
		y += s.y
	# Scattered gems around the pile (W4 PERF: batched spheres).
	for i in range(5):
		var ang := TAU * float(i) / 5.0
		_batch_add(_props_root, "sphere", pad_top_center + Vector3(cos(ang) * 1.4, 0.35, sin(ang) * 1.4),
				Vector3(0.32, 0.32, 0.32), Color(0.9, 0.2, 0.3), 0.5, true, gem_mat)
	# Warm golden light over the treasure.
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.82, 0.4)
	light.omni_range = 9.0
	light.light_energy = 1.4
	light.shadow_enabled = false
	light.position = pad_top_center + Vector3(0, 3.0, 0)
	add_child(light)
	# W5A: register for the shimmer/pulse animations in _physics_process.
	treasure_mats.append(gold_mat)
	treasure_mats.append(gem_mat)
	treasure_lights.append(light)
	# W5A: rising gold sparkle accents over the pile (12 particles).
	var sparkle_fx := _make_fx(12, pad_top_center + Vector3(0, 1.2, 0),
			Color(1.0, 0.85, 0.4, 0.9), 1.8, 0.15, 0.45, true, 0.05,
			Vector3(0.9, 0.25, 0.9), 35.0)
	if sparkle_fx != null:
		add_child(sparkle_fx)


## Kenney Starter Kit decorations (CC0): grass tufts on pads, clouds above.
## Visual only -- no collision, physics stays on the proven voxel terrain.
func _build_decorations() -> void:
	var tname := String(theme["name"])
	if tname == "TOMB":
		# Indoor shell (2026-12-14) replaces the old narrow corridor chamber;
		# keep the procedural flickering torches flanking the route.
		_build_torches()
		return
	if tname == "CRYPT":
		# Sealed underground: green torches, no sky decor.
		_build_torches(Color(0.5, 0.9, 0.6), Color(0.5, 0.9, 0.65))
		_build_rune_stones()
		return
	if tname == "ABYSS":
		# Sealed underground: violet glow torches, no sky decor.
		_build_torches(Color(0.7, 0.4, 1.0), Color(0.65, 0.4, 0.95))
		_build_rune_stones()
		return
	var grass_scene: PackedScene = null
	if ResourceLoader.exists("res://assets/grass.glb"):
		grass_scene = load("res://assets/grass.glb")
	# W9: long courses have 6x more nav points -- keep the grass count ~constant
	# by striding the spawn index instead of spawning on every second waypoint.
	var gstep := maxi(2, int(ceil(float(nav.size()) / 36.0)))
	for i in range(nav.size()):
		var p: Vector3 = nav[i]["pos"]
		if grass_scene != null and i % gstep == 0:
			var g := grass_scene.instantiate()
			g.position = p + Vector3(1.6, -0.6, 0.0)
			g.rotation.y = float(i) * 1.7
			var gs := 0.8 + 0.3 * absf(sin(float(i)))
			g.scale = Vector3(gs, gs, gs)
			add_child(g)
		# Clouds removed 2026-12-14: every chamber now sits inside the
		# indoor shell, so sky decor would float under the ceiling.


## W5A: small ambient particle accent. Mobile budget: every emitter uses
## <=24 particles, one tiny BoxMesh draw pass, unshaded emissive material
## with an alpha color ramp (fade-out). Visual only -- no collision, no
## physics, no nav impact. Returns the emitter (caller parents it).
func _make_fx(count: int, pos: Vector3, col: Color, lifetime: float,
		vel_min: float, vel_max: float, up: bool, grav_y: float,
		box := Vector3.ZERO, spread_deg := 25.0) -> GPUParticles3D:
	# W4 PERF: hard particle budget — clamp to the remaining allowance so the
	# per-chamber total never exceeds PARTICLE_BUDGET (mobile perf cap).
	var room := PARTICLE_BUDGET - _fx_used
	if count > room:
		count = maxi(0, room)
	# Budget exhausted: return null and let callers skip add_child entirely.
	# Never parent a dead amount=0 emitter into the scene tree.
	if count <= 0:
		return null
	var gp := GPUParticles3D.new()
	_fx_used += count
	gp.amount = count
	gp.lifetime = lifetime
	gp.emitting = true
	gp.preprocess = 1.0   # pre-simulate so the accent is alive at first frame
	var ppm := ParticleProcessMaterial.new()
	ppm.direction = Vector3(0, 1.0 if up else -1.0, 0)
	ppm.spread = spread_deg
	ppm.initial_velocity_min = vel_min
	ppm.initial_velocity_max = vel_max
	ppm.gravity = Vector3(0, grav_y, 0)
	ppm.damping_min = 0.1
	ppm.damping_max = 0.4
	if box != Vector3.ZERO:
		ppm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		ppm.emission_box_extents = box
	gp.process_material = ppm
	# W4 PERF: share one particle mesh across all emitters.
	gp.draw_pass_1 = _particle_mesh()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 1.3
	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		Color(col.r, col.g, col.b, col.a), Color(col.r, col.g, col.b, 0.0)])
	grad.offsets = PackedFloat32Array([0.0, 1.0])
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	# The ramp lives on the process material (particle vertex color); with
	# vertex_color_use_as_albedo the ramp color+alpha becomes the fragment.
	ppm.color_ramp = gt
	gp.material_override = mat
	gp.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gp.position = pos
	return gp


## W5A: one low-count dust-mote emitter per chamber, drifting through the
## course volume (theme accent tint). 20 particles, gravity-free.
func _build_dust() -> void:
	if nav.is_empty():
		return
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for n in nav:
		var p: Vector3 = n["pos"]
		lo = lo.min(p)
		hi = hi.max(p)
	var center := (lo + hi) / 2.0
	var extents := (hi - lo) / 2.0 + Vector3(3.0, 2.0, 3.0)
	var col: Color = theme.get("accent", Color(0.8, 0.75, 0.6))
	col = Color(col.r * 0.6 + 0.4, col.g * 0.6 + 0.4, col.b * 0.6 + 0.4, 0.45)
	var dust := _make_fx(20, center, col, 7.0, 0.03, 0.12, true, 0.0, extents, 180.0)
	if dust != null:
		add_child(dust)


## W5A: small emissive rune stones standing on the pad edge (opposite side
## from the torches) for the sealed-feel wings CRYPT/ABYSS. Visual only,
## no collision; shares the pulsing rune material.
func _build_rune_stones() -> void:
	var accent: Color = theme.get("accent", Color(0.5, 0.9, 0.6))
	rune_mat = StandardMaterial3D.new()
	rune_mat.albedo_color = accent.darkened(0.2)
	rune_mat.roughness = 0.5
	rune_mat.emission_enabled = true
	rune_mat.emission = accent
	rune_mat.emission_energy_multiplier = 0.9
	for i in range(nav.size()):
		if i % 3 != 1:
			continue
		var p: Vector3 = nav[i]["pos"]
		# W4 PERF: rune slab -> MultiMesh batch (shares animated rune_mat).
		# nav y = pad-top + 0.6; stone half-height 0.275 -> sits on the pad.
		_batch_add(_shell_root, "box", p + Vector3(-1.7, -0.32, 0.9),
				Vector3(0.35, 0.55, 0.14), accent, 0.5, true, rune_mat)


## Tomb torches: emissive flame posts along the path (visual only).
## CRYPT/ABYSS pass cooler flame/light colors (green / violet).
func _build_torches(flame_col := Color(1.0, 0.6, 0.2), light_col := Color(1.0, 0.62, 0.28)) -> void:
	# W5A: one shared flame material so the flicker animation costs a single
	# material update per frame (instead of per-torch).
	flame_mat = StandardMaterial3D.new()
	flame_mat.albedo_color = flame_col
	flame_mat.emission_enabled = true
	flame_mat.emission = flame_col
	flame_mat.emission_energy_multiplier = 2.0
	var bowl_mat := smat(Color(0.25, 0.20, 0.16), 0.5, false, 1.0, 0.6)
	var pole_mat := smat(Color(0.3, 0.22, 0.15), 0.9)
	# W9: long courses have 6x more nav points -- keep the real OmniLight /
	# ember count ~unchanged (mobile light budget) by striding the torch index;
	# the batched flame geometry still decorates every torch.
	var lstride := maxi(1, int(ceil(float(nav.size()) / 48.0)))
	for i in range(nav.size()):
		if i % 2 != 0:
			continue
		var p: Vector3 = nav[i]["pos"]
		# W4 PERF: pole/bowl/flame -> MultiMesh batch (flame shares the
		# animated flame_mat; flicker stays one material write).
		_batch_add(_shell_root, "box", p + Vector3(1.8, 0.1, 0.0),
				Vector3(0.15, 1.4, 0.15), Color(0.3, 0.22, 0.15), 0.9, false, pole_mat)
		# W5A: brazier bowl accent under the flame (geometry detail).
		_batch_add(_shell_root, "box", p + Vector3(1.8, 0.80, 0.0),
				Vector3(0.44, 0.16, 0.44), Color(0.25, 0.20, 0.16), 0.5, false, bowl_mat)
		_batch_add(_shell_root, "box", p + Vector3(1.8, 0.95, 0.0),
				Vector3(0.3, 0.4, 0.3), flame_col, 0.5, true, flame_mat)
		if (i / 2) % lstride != 0:
			continue
		# W5A: rising ember accents (6 particles, budget-guarded).
		var ember := _make_fx(6, p + Vector3(1.8, 1.2, 0.0),
				Color(flame_col.r, flame_col.g, flame_col.b, 0.9),
				1.1, 0.35, 0.8, true, 0.15, Vector3.ZERO, 20.0)
		if ember != null:
			add_child(ember)
		# Real warm point light so torches pool light on the stone instead
		# of being a glowing cube only. Shadows off (mobile perf budget).
		var glow := OmniLight3D.new()
		glow.position = p + Vector3(1.8, 1.25, 0.0)
		glow.light_color = light_col
		glow.light_energy = 2.6
		glow.omni_range = 8.0
		glow.shadow_enabled = false
		add_child(glow)
		torch_lights.append(glow)


## Tomb chamber shell: pit floor far below the course, side/end walls,
## columns flanking the path and ceiling beams overhead. Everything is
## visual only (no collision) and kept outside the camera corridor, so the
## proven voxel path, jump feel and camera framing stay untouched.
func _build_tomb_chamber() -> void:
	var z_min := 0.0
	var z_max := 0.0
	var top_max := 0.0
	for n in nav:
		var p: Vector3 = n["pos"]
		z_min = minf(z_min, p.z)
		z_max = maxf(z_max, p.z)
		top_max = maxf(top_max, p.y)
	var floor_y := _min_top - 13.5   # below kill_y: falls respawn before landing
	var ceil_y := top_max + 14.0     # above the highest camera position
	var len_z := z_max - z_min + 26.0
	var mid_z := (z_max + z_min) / 2.0
	var wall_h := ceil_y - floor_y
	var wall_cy := floor_y + wall_h / 2.0
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.32, 0.26, 0.18)
	stone.roughness = 1.0
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.15, 0.12, 0.09)
	dark.roughness = 1.0
	# Pit floor + ceiling slab.
	_shell_box(Vector3(0, floor_y - 0.5, mid_z), Vector3(24, 1, len_z), dark)
	_shell_box(Vector3(0, ceil_y + 0.5, mid_z), Vector3(24, 1, len_z), dark)
	# Side walls (outside the camera's +/-6.5 x offset) and end walls.
	_shell_box(Vector3(-9.5, wall_cy, mid_z), Vector3(1, wall_h, len_z), stone)
	_shell_box(Vector3(9.5, wall_cy, mid_z), Vector3(1, wall_h, len_z), stone)
	_shell_box(Vector3(0, wall_cy, z_max + 12.0), Vector3(20, wall_h, 1), stone)
	_shell_box(Vector3(0, wall_cy, z_min - 12.0), Vector3(20, wall_h, 1), stone)
	# Column pairs + capitals + cross beams at every other waypoint. x=+/-3.9
	# clears the widest pad (6/2=3) and the camera corridor (min x ~4.5).
	for i in range(nav.size()):
		if i % 2 != 0:
			continue
		var p: Vector3 = nav[i]["pos"]
		for sx in [-3.9, 3.9]:
			_shell_box(Vector3(sx, wall_cy, p.z), Vector3(0.9, wall_h, 0.9), stone)
			_shell_box(Vector3(sx, ceil_y - 0.4, p.z), Vector3(1.4, 0.8, 1.4), stone)
		_shell_box(Vector3(0, ceil_y - 0.4, p.z), Vector3(8.7, 0.7, 0.9), stone)
	# W5A: theme trim -- accent band mid-wall, floor-edge trim strips, and
	# pulsing rune slabs on the inner column faces (shared rune material).
	var accent: Color = theme.get("accent", Color(1.0, 0.72, 0.32))
	var trim := StandardMaterial3D.new()
	trim.albedo_color = accent.darkened(0.45)
	trim.roughness = 0.8
	trim.emission_enabled = true
	trim.emission = accent.darkened(0.6)
	trim.emission_energy_multiplier = 0.25
	_shell_box(Vector3(-8.9, wall_cy, mid_z), Vector3(0.25, 0.5, len_z), trim)
	_shell_box(Vector3(8.9, wall_cy, mid_z), Vector3(0.25, 0.5, len_z), trim)
	_shell_box(Vector3(-8.5, floor_y + 0.1, mid_z), Vector3(0.5, 0.2, len_z), trim)
	_shell_box(Vector3(8.5, floor_y + 0.1, mid_z), Vector3(0.5, 0.2, len_z), trim)
	rune_mat = StandardMaterial3D.new()
	rune_mat.albedo_color = accent
	rune_mat.roughness = 0.5
	rune_mat.emission_enabled = true
	rune_mat.emission = accent
	rune_mat.emission_energy_multiplier = 0.9
	for i in range(nav.size()):
		if i % 4 != 0:
			continue
		var p: Vector3 = nav[i]["pos"]
		for sx in [-3.9, 3.9]:
			var slab := MeshInstance3D.new()
			var sbm := BoxMesh.new()
			sbm.size = Vector3(0.12, 0.8, 0.45)
			slab.mesh = sbm
			# Inner column face (columns at +/-3.9, half-width 0.45).
			slab.position = Vector3(sx - signf(sx) * 0.52, wall_cy + 1.5, p.z)
			slab.material_override = rune_mat
			slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(slab)


func _shell_box(pos: Vector3, size: Vector3, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Theme-specific props so each chamber world reads distinct (not just a
## colour swap): TOMB broken pillars+rubble, CANYON cacti+rocks, FROST ice,
## VOLCANO obsidian+lava rock, CRYPT bones+coffins+urns, OASIS palms+reeds,
## SKY cloud pillars+floating rocks, ABYSS glow crystals+dark spires.
## Non-collision MeshInstance3D, seeded, placed 6-10 units off the nav
## waypoints (outside the pads). Bot nav untouched.
func _build_theme_props() -> void:
	var world_name := String(theme["name"])
	if world_name == "TOMB":
		return  # Sealed chamber: _build_tomb_chamber already places pillars/torches.
	var rng := RandomNumberGenerator.new()
	rng.seed = 3000 + Game.level_index
	for i in range(nav.size()):
		if rng.randf() < 0.55:
			# Checkpoint waypoints sit at pad-top + 1.5 (flag height), not
			# + 0.6 -- the -0.6 drop below would float them 0.9 above the
			# ground. Skip them (review R1).
			if bool(nav[i].get("cp", false)):
				continue
			var p: Vector3 = nav[i]["pos"]
			var ang := rng.randf() * TAU
			var dist := rng.randf_range(6.0, 10.0)
			var px := p.x + cos(ang) * dist
			var pz := p.z + sin(ang) * dist
			# W9: with 6x more route (tight snake lanes 12 m apart) a prop 6-10 m
			# off one lane can land on another lane's pads -- skip if it is close
			# to ANY other nav waypoint (grid-free O(n^2) is fine: ~150 pts).
			var clear := true
			for j in range(nav.size()):
				if j == i:
					continue
				var q: Vector3 = nav[j]["pos"]
				if absf(q.y - p.y) < 3.0 and Vector2(q.x - px, q.z - pz).length() < 3.5:
					clear = false
					break
			if not clear:
				continue
			# -0.6: nav waypoint y is pad-top + 0.6 (eye height); drop props to the
			# pad surface so they sit on the ground instead of floating (matches grass).
			_spawn_theme_prop(world_name, px, p.y - 0.6, pz, rng)


func _spawn_theme_prop(world: String, x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	match world:
		"TOMB":
			if rng.randf() < 0.55:
				_pillar(x, y, z, rng)
			else:
				_rubble(x, y, z, rng)
		"CANYON":
			if rng.randf() < 0.5:
				_cactus(x, y, z, rng)
			else:
				_rock(x, y, z, rng, theme["stone"])
		"FROST":
			_ice(x, y, z, rng)
		"VOLCANO":
			if rng.randf() < 0.5:
				_obsidian(x, y, z, rng)
			else:
				_lavarock(x, y, z, rng)
		"CRYPT":
			var r := rng.randf()
			if r < 0.4:
				_bones(x, y, z, rng)
			elif r < 0.7:
				_coffin(x, y, z, rng)
			else:
				_urn(x, y, z, rng)
		"OASIS":
			var r := rng.randf()
			if r < 0.45:
				_palm(x, y, z, rng)
			elif r < 0.75:
				_reed(x, y, z, rng)
			else:
				_rock(x, y, z, rng, theme["stone"])
		"SKY":
			var r := rng.randf()
			if r < 0.5:
				_cloudpillar(x, y, z, rng)
			else:
				_floatingrock(x, y, z, rng)
		"ABYSS":
			var r := rng.randf()
			if r < 0.5:
				_crystal(x, y, z, rng)
			else:
				_spire(x, y, z, rng)
		# --- W1 expansion themes: reuse the procedural prop vocabulary ---
		"SKYCITY":
			_cloudpillar(x, y, z, rng)
		"SNOW":
			_ice(x, y, z, rng)
		"DESERT":
			_cactus(x, y, z, rng)
		"SPACE":
			_floatingrock(x, y, z, rng)
		"CYBER":
			_crystal(x, y, z, rng)
		"ALPINE":
			_spire(x, y, z, rng)
		"JUNGLE":
			if rng.randf() < 0.5:
				_palm(x, y, z, rng)
			else:
				_reed(x, y, z, rng)
		"GRANDHALL":
			_pillar(x, y, z, rng)
		_:
			_rock(x, y, z, rng, theme["stone"])


## ---------------------------------------------------------------------------
## W4 PERF: MultiMesh geometry batching (visual-only decor). Static decorative
## meshes are recorded per (parent, kind, material) and flushed into
## MultiMeshInstance3D, collapsing thousands of unique BoxMesh/CylinderMesh
## resources into a handful of shared meshes. Collision geometry, nav paths and
## animated/dynamic objects are NEVER batched (the headless bot depends on
## them). Mirrors 002-obby's _flush_geo_batch pattern.
## ---------------------------------------------------------------------------
static var _box_mesh: BoxMesh = null
static var _cone_mesh: CylinderMesh = null
static var _sphere_mesh: SphereMesh = null
static var _coin_mesh: CylinderMesh = null
static var _particle_mesh_cache: BoxMesh = null
static var _mat_cache := {}
static var _geo_batch := {}


static var _box_mesh_cache := {}


## W9: shared BoxMesh per exact size (flag poles/cloth, crumble slabs,
## blade/scythe bodies, sand pads). Long courses multiply these dynamic
## objects 6x; reusing the mesh keeps the unique-mesh budget flat.
static func _cached_box(size: Vector3) -> BoxMesh:
	var key := "%.3f|%.3f|%.3f" % [size.x, size.y, size.z]
	if not _box_mesh_cache.has(key):
		var bm := BoxMesh.new()
		bm.size = size
		_box_mesh_cache[key] = bm
	return _box_mesh_cache[key]


static func mesh_box() -> BoxMesh:
	if _box_mesh == null:
		_box_mesh = BoxMesh.new()
		_box_mesh.size = Vector3.ONE
	return _box_mesh


static func mesh_cone() -> CylinderMesh:
	if _cone_mesh == null:
		_cone_mesh = CylinderMesh.new()
		_cone_mesh.top_radius = 0.0
		_cone_mesh.bottom_radius = 0.5
		_cone_mesh.height = 1.0
		_cone_mesh.radial_segments = 8
	return _cone_mesh


static func mesh_sphere() -> SphereMesh:
	if _sphere_mesh == null:
		_sphere_mesh = SphereMesh.new()
		_sphere_mesh.radius = 0.5
		_sphere_mesh.height = 1.0
		_sphere_mesh.radial_segments = 8
		_sphere_mesh.rings = 6
	return _sphere_mesh


static var _coin_mat: StandardMaterial3D = null


static func _coin_mat_get() -> StandardMaterial3D:
	if _coin_mat == null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.82, 0.2)
		mat.emission_enabled = true
		mat.emission = Color(0.55, 0.42, 0.05)
		mat.metallic = 0.6
		mat.roughness = 0.3
		_coin_mat = mat
	return _coin_mat


static func _coin_mesh_get() -> CylinderMesh:
	if _coin_mesh == null:
		_coin_mesh = CylinderMesh.new()
		_coin_mesh.top_radius = 0.35
		_coin_mesh.bottom_radius = 0.35
		_coin_mesh.height = 0.08
		_coin_mesh.radial_segments = 16
	return _coin_mesh


static func _particle_mesh() -> BoxMesh:
	if _particle_mesh_cache == null:
		_particle_mesh_cache = BoxMesh.new()
		_particle_mesh_cache.size = Vector3(0.07, 0.07, 0.07)
	return _particle_mesh_cache


static func _scale_basis(pos: Vector3, size: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3(size.x, 0, 0), Vector3(0, size.y, 0), Vector3(0, 0, size.z)), pos)


static func smat(col: Color, rough := 0.9, emis := false, emis_mult := 1.0, metallic := 0.0) -> StandardMaterial3D:
	var key := "%s|%s|%s|%s|%s" % [col, rough, emis, emis_mult, metallic]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metallic
	if emis:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emis_mult
	else:
		# VFX: mottled surface detail + rim sheen so flat matte boxes read as
		# stone / metal instead of solid colour cards.
		GlowFx.decorate(m, 0.5, 0.15, 0.55)
	_mat_cache[key] = m
	return m


## Record one visual-only instance for batching. `parent` is the batch root
## (ThemeProps / ShellDressing). kind: "box" | "cone" | "sphere".
static func _batch_add(parent: Node3D, kind: String, pos: Vector3, size: Vector3,
		col: Color, rough := 0.9, emis := false,
		mat: StandardMaterial3D = null) -> void:
	if parent == null:
		return
	if not _geo_batch.has(parent):
		_geo_batch[parent] = []
	(_geo_batch[parent] as Array).append({
		"kind": kind, "pos": pos, "size": size, "col": col,
		"rough": rough, "emis": emis, "mat": mat})


## Flush recorded instances of `parent` into MultiMeshInstance3D children.
static func _flush_geo_batch(parent: Node3D) -> void:
	if parent == null or not _geo_batch.has(parent):
		return
	var items: Array = _geo_batch[parent]
	_geo_batch.erase(parent)
	if items.is_empty():
		return
	var groups := {}
	for it0 in items:
		var mat0: StandardMaterial3D = it0["mat"]
		if mat0 == null:
			mat0 = smat(it0["col"], float(it0["rough"]), bool(it0["emis"]))
		var gkey := String(it0["kind"]) + "|" + str(mat0.get_instance_id())
		if not groups.has(gkey):
			groups[gkey] = {"kind": String(it0["kind"]), "mat": mat0, "xf": []}
		(groups[gkey]["xf"] as Array).append(it0)
	for gk in groups:
		var g: Dictionary = groups[gk]
		var xf: Array = g["xf"]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		match String(g["kind"]):
			"cone":
				mm.mesh = mesh_cone()
			"sphere":
				mm.mesh = mesh_sphere()
			_:
				mm.mesh = mesh_box()
		mm.instance_count = xf.size()
		var i := 0
		for it0 in xf:
			mm.set_instance_transform(i, _scale_basis(it0["pos"], it0["size"]))
			i += 1
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = g["mat"]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mmi)


func _prop_box(x: float, y: float, z: float, size: Vector3, col: Color, rough := 0.9, emissive := false) -> void:
	# W4 PERF: decorative prop -> MultiMesh batch (no collision, no shadow).
	_batch_add(_props_root, "box", Vector3(x, y, z), size, col, rough, emissive)


func _pillar(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(1.8, 3.6)
	var c: Color = theme["stone"]
	_prop_box(x, y + 0.2, z, Vector3(1.1, 0.4, 1.1), c.darkened(0.1))
	_prop_box(x, y + 0.4 + h / 2.0, z, Vector3(0.7, h, 0.7), c)
	# W4 VISUAL: emissive trim band near the capital (reads at a glance).
	_prop_box(x, y + 0.4 + h - 0.15, z, Vector3(0.78, 0.12, 0.78),
			theme.get("accent", c), 0.5, true)
	if rng.randf() < 0.5:
		_prop_box(x + rng.randf_range(-1.2, 1.2), y + 0.25, z + rng.randf_range(-1.2, 1.2),
				Vector3(0.6, 0.5, 0.6), c.darkened(0.15))


func _rubble(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var c: Color = theme["stone"]
	for k in range(rng.randi_range(2, 4)):
		var s := rng.randf_range(0.4, 0.9)
		_prop_box(x + rng.randf_range(-0.8, 0.8), y + s * 0.3, z + rng.randf_range(-0.8, 0.8),
				Vector3(s, s * 0.6, s), c.darkened(rng.randf_range(0.0, 0.2)), 0.98)


func _cactus(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(1.6, 2.6)
	var g := Color(0.30, 0.55, 0.30)
	_prop_box(x, y + h / 2.0, z, Vector3(0.5, h, 0.5), g)
	_prop_box(x + 0.5, y + h * 0.6, z, Vector3(0.6, 0.35, 0.35), g)
	_prop_box(x + 0.75, y + h * 0.6 + 0.4, z, Vector3(0.35, 0.8, 0.35), g)


func _rock(x: float, y: float, z: float, rng: RandomNumberGenerator, col: Color) -> void:
	var s := rng.randf_range(0.8, 1.8)
	_prop_box(x, y + s * 0.35, z, Vector3(s, s * 0.7, s * 0.9), col.darkened(rng.randf_range(0.0, 0.15)), 0.98)


func _ice(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(1.4, 2.8)
	var c := Color(0.55, 0.80, 0.95)
	_prop_box(x, y + h / 2.0, z, Vector3(0.5, h, 0.5), c, 0.3)
	_prop_box(x + 0.4, y + h * 0.35, z + 0.3, Vector3(0.35, h * 0.6, 0.35), c, 0.3)
	# W4 VISUAL: exposed emissive crystal spine on the near face of the ice.
	# Offset it to the side/front so it protrudes beyond the opaque pillar and
	# remains visible from the camera instead of being fully enclosed.
	_prop_box(x + 0.28, y + h * 0.56, z + 0.34,
		Vector3(0.18, h * 0.42, 0.16), Color(0.68, 0.94, 1.0), 0.16, true)


func _obsidian(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(1.5, 3.0)
	_prop_box(x, y + h / 2.0, z, Vector3(0.6, h, 0.6), Color(0.12, 0.08, 0.12), 0.4)


func _lavarock(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var s := rng.randf_range(0.7, 1.4)
	_prop_box(x, y + s * 0.35, z, Vector3(s, s * 0.7, s), Color(0.2, 0.12, 0.1), 0.9)
	_prop_box(x, y + s * 0.72, z, Vector3(s * 0.6, 0.08, s * 0.6), Color(1.0, 0.45, 0.1), 0.5, true)


## CRYPT: a scatter of bone piles (white boxes + a skull block).
func _bones(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var bone := Color(0.85, 0.83, 0.74)
	for k in range(rng.randi_range(3, 5)):
		var s := rng.randf_range(0.15, 0.4)
		_prop_box(x + rng.randf_range(-0.7, 0.7), y + s * 0.4, z + rng.randf_range(-0.7, 0.7),
				Vector3(s * 1.6, s * 0.5, s * 0.5), bone.darkened(rng.randf_range(0.0, 0.12)), 0.95)
	_prop_box(x, y + 0.22, z, Vector3(0.34, 0.34, 0.34), bone, 0.9)


## CRYPT: a stone coffin slab with a lid.
func _coffin(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var c: Color = theme["stone"].darkened(0.1)
	_prop_box(x, y + 0.3, z, Vector3(0.9, 0.6, 2.0), c, 0.95)
	_prop_box(x, y + 0.65, z, Vector3(1.0, 0.12, 2.1), c.darkened(0.12), 0.9)
	if rng.randf() < 0.5:
		_prop_box(x, y + 0.75, z - 0.4, Vector3(0.3, 0.1, 0.7), Color(0.7, 0.68, 0.6), 0.9)


## CRYPT/OASIS: a clay urn (two stacked boxes).
func _urn(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var c := Color(0.62, 0.42, 0.28)
	var h := rng.randf_range(0.5, 0.8)
	_prop_box(x, y + h * 0.35, z, Vector3(0.5, h * 0.7, 0.5), c, 0.95)
	_prop_box(x, y + h * 0.8, z, Vector3(0.34, h * 0.25, 0.34), c.darkened(0.1), 0.95)


## OASIS: a palm (trunk + frond boxes).
func _palm(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(2.4, 3.6)
	var trunk := Color(0.45, 0.32, 0.2)
	var leaf := Color(0.25, 0.55, 0.3)
	_prop_box(x, y + h / 2.0, z, Vector3(0.35, h, 0.35), trunk, 0.95)
	for k in range(4):
		var a := TAU * float(k) / 4.0 + rng.randf() * 0.4
		_prop_box(x + cos(a) * 0.7, y + h + 0.1, z + sin(a) * 0.7,
				Vector3(1.3, 0.12, 0.4), leaf, 0.9)


## OASIS: a clump of reeds (thin green boxes).
func _reed(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var leaf := Color(0.3, 0.6, 0.35)
	for k in range(rng.randi_range(3, 6)):
		var h := rng.randf_range(0.8, 1.5)
		_prop_box(x + rng.randf_range(-0.4, 0.4), y + h / 2.0, z + rng.randf_range(-0.4, 0.4),
				Vector3(0.08, h, 0.08), leaf, 0.9)


## SKY: a soft cloud pillar (stacked white boxes).
func _cloudpillar(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var c := Color(0.95, 0.96, 1.0)
	for k in range(rng.randi_range(2, 4)):
		var s := rng.randf_range(1.2, 2.2)
		_prop_box(x + rng.randf_range(-0.5, 0.5), y + 0.4 + float(k) * 0.7, z + rng.randf_range(-0.5, 0.5),
				Vector3(s, 0.6, s), c, 1.0)


## SKY: a floating rock chunk.
func _floatingrock(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var s := rng.randf_range(0.8, 1.6)
	_prop_box(x, y + rng.randf_range(1.0, 2.5), z, Vector3(s, s * 0.7, s * 0.9),
			theme["stone"].darkened(0.05), 0.95)


## ABYSS: a glowing violet crystal cluster.
func _crystal(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var c := Color(0.6, 0.3, 0.95)
	for k in range(rng.randi_range(2, 4)):
		var h := rng.randf_range(0.8, 1.8)
		_prop_box(x + rng.randf_range(-0.5, 0.5), y + h / 2.0, z + rng.randf_range(-0.5, 0.5),
				Vector3(0.3, h, 0.3), c, 0.35, true)


## ABYSS: a dark rock spire.
func _spire(x: float, y: float, z: float, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(2.0, 3.8)
	_prop_box(x, y + h / 2.0, z, Vector3(0.6, h, 0.6), theme["stone"].darkened(0.2), 0.95)
	# W4 VISUAL: emissive crystal tip (glowing spire accent).
	_prop_box(x, y + h - 0.1, z, Vector3(0.3, 0.5, 0.3),
			theme.get("accent", Color(0.6, 0.8, 1.0)), 0.5, true)


## Distant desaturated backdrop so the chamber does not visibly end at the course.
## VFX2: cheap pad-edge dressing -- AO fade strips where pads meet the walls
## (ground-contact darkening) and a few cracked-tile / moss accents on the
## pit floor. Purely visual: batched into ShellDressing MultiMesh (shared
## box mesh + cached materials), no collision, no nav impact, no lights.
func _build_pad_dressing() -> void:
	if _shell_root == null or nav.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 7100 + Game.level_index
	var accent: Color = theme.get("accent", Color(1.0, 0.72, 0.32))
	# AO fade strips: dark soft-edged quads hugging the pit-floor/wall seams
	# (x = +/-8.6, just inside the +/-9.5 shell walls) and the end walls.
	var ao := Color(0.0, 0.0, 0.0, 0.30)
	var z_min := 0.0
	var z_max := 0.0
	for n in nav:
		var p: Vector3 = n["pos"]
		z_min = minf(z_min, p.z)
		z_max = maxf(z_max, p.z)
	var floor_y := _min_top - 13.5
	var mid_z := (z_max + z_min) / 2.0
	var len_z := z_max - z_min + 24.0
	_batch_add(_shell_root, "box", Vector3(-8.6, floor_y + 0.06, mid_z),
			Vector3(1.6, 0.05, len_z), ao, 1.0)
	_batch_add(_shell_root, "box", Vector3(8.6, floor_y + 0.06, mid_z),
			Vector3(1.6, 0.05, len_z), ao, 1.0)
	_batch_add(_shell_root, "box", Vector3(0, floor_y + 0.06, z_min - 11.2),
			Vector3(18.0, 0.05, 1.6), ao, 1.0)
	_batch_add(_shell_root, "box", Vector3(0, floor_y + 0.06, z_max + 11.2),
			Vector3(18.0, 0.05, 1.6), ao, 1.0)
	# Cracked tiles + moss patches scattered on the pit floor (strided so the
	# count stays small on the long W9 courses).
	var step := maxi(6, int(ceil(float(nav.size()) / 24.0)))
	var moss := Color(0.24, 0.32, 0.16)
	var crack: Color = theme["dirt"].darkened(0.45)
	for i in range(nav.size()):
		if i % step != 0:
			continue
		var p2: Vector3 = nav[i]["pos"]
		var side := 1.0 if i % (2 * step) == 0 else -1.0
		var px := side * rng.randf_range(5.5, 8.0)
		var pz := p2.z + rng.randf_range(-2.5, 2.5)
		if rng.randf() < 0.45:
			_batch_add(_shell_root, "box", Vector3(px, floor_y + 0.05, pz),
					Vector3(rng.randf_range(0.8, 1.6), 0.04,
					rng.randf_range(0.8, 1.6)), moss, 1.0)
		else:
			_batch_add(_shell_root, "box", Vector3(px, floor_y + 0.05, pz),
					Vector3(rng.randf_range(1.2, 2.4), 0.04, 0.12), crack, 1.0)
	# Faded banner strips high on the side walls (accent-tinted cloth).
	var banner := accent.darkened(0.55)
	for i in range(nav.size()):
		if i % (step * 3) != 0:
			continue
		var p3: Vector3 = nav[i]["pos"]
		for sx in [-9.3, 9.3]:
			_batch_add(_shell_root, "box",
					Vector3(sx, _min_top + 6.5, p3.z),
					Vector3(0.1, 3.2, 1.1), banner, 0.95)


## W12: themed landmarks flanking the course (visual only, MultiMesh
## batched, no collision / no nav). Strided so the count stays ~14 per
## chamber on the long W9 courses; each candidate is clearance-checked
## against every other nav waypoint (same rule as _build_theme_props) so
## a landmark never lands on another lane's pads. Plus two banner poles
## flanking the primary goal pad.
func _build_landmarks() -> void:
	if _props_root == null or nav.is_empty():
		return
	var tname := String(theme["name"])
	var accent: Color = theme.get("accent", Color(1.0, 0.72, 0.32))
	var stone: Color = theme["stone"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 8200 + Game.level_index
	var step := maxi(8, int(ceil(float(nav.size()) / 18.0)))
	var placed: Array[Vector2] = []
	for i in range(nav.size()):
		if i % step != 0:
			continue
		if bool(nav[i].get("cp", false)):
			continue
		var p: Vector3 = nav[i]["pos"]
		var side := 1.0 if (i / step) % 2 == 0 else -1.0
		var px := p.x + side * rng.randf_range(5.5, 7.5)
		var pz := p.z + rng.randf_range(-1.5, 1.5)
		var clear := true
		for j in range(nav.size()):
			if j == i:
				continue
			var q: Vector3 = nav[j]["pos"]
			if absf(q.y - p.y) < 3.0 and Vector2(q.x - px, q.z - pz).length() < 3.5:
				clear = false
				break
		if clear:
			for pp in placed:
				if Vector2(pp.x - px, pp.y - pz).length() < 4.0:
					clear = false
					break
		if not clear:
			continue
		placed.append(Vector2(px, pz))
		_landmark(tname, px, p.y - 0.6, pz, accent, stone, rng)
		landmark_count += 1
	# Goal flank: two banner poles beside the primary goal pad.
	if not goal_positions.is_empty():
		var gp: Vector3 = goal_positions[0]
		var top := gp.y - 1.5
		for sx in [-2.8, 2.8]:
			_batch_add(_props_root, "box", Vector3(gp.x + sx, top + 1.1, gp.z),
					Vector3(0.18, 2.2, 0.18), Color(0.3, 0.22, 0.15), 0.9)
			_batch_add(_props_root, "box", Vector3(gp.x + sx, top + 1.7, gp.z),
					Vector3(0.9, 1.1, 0.08), accent.darkened(0.35), 0.95)


func _landmark(tname: String, x: float, y: float, z: float,
		accent: Color, stone: Color, rng: RandomNumberGenerator) -> void:
	match tname:
		"SPACE", "CYBER", "ABYSS", "CRYPT":
			# Crystal cluster: emissive cones on a stone base.
			_batch_add(_props_root, "box", Vector3(x, y + 0.15, z),
					Vector3(1.4, 0.3, 1.4), stone.darkened(0.2), 1.0)
			_batch_add(_props_root, "cone", Vector3(x, y + 1.1, z),
					Vector3(0.9, 2.0, 0.9), accent, 0.4, true)
			_batch_add(_props_root, "cone", Vector3(x + 0.7, y + 0.7, z + 0.4),
					Vector3(0.55, 1.2, 0.55), accent.lightened(0.15), 0.4, true)
		"VOLCANO", "DESERT", "CANYON", "TREASURE":
			# Obelisk: tall slab + pyramid cap + base.
			_batch_add(_props_root, "box", Vector3(x, y + 0.2, z),
					Vector3(1.6, 0.4, 1.6), stone.darkened(0.25), 1.0)
			_batch_add(_props_root, "box", Vector3(x, y + 2.3, z),
					Vector3(0.85, 4.2, 0.85), stone, 0.95)
			_batch_add(_props_root, "cone", Vector3(x, y + 4.7, z),
					Vector3(1.0, 0.9, 1.0), accent.darkened(0.2), 0.6, true)
		"FROST", "SNOW", "ALPINE", "SKY", "SKYCITY":
			# Spire: tall cone on a base.
			_batch_add(_props_root, "box", Vector3(x, y + 0.2, z),
					Vector3(1.5, 0.4, 1.5), stone.darkened(0.2), 1.0)
			_batch_add(_props_root, "cone", Vector3(x, y + 2.2, z),
					Vector3(1.3, 4.0, 1.3), stone.lightened(0.1), 0.8)
		"JUNGLE", "OASIS":
			# Palm: trunk + three flat leaf slabs.
			_batch_add(_props_root, "box", Vector3(x, y + 1.4, z),
					Vector3(0.35, 2.8, 0.35), Color(0.35, 0.24, 0.14), 1.0)
			for k in range(3):
				var a := float(k) * TAU / 3.0 + rng.randf() * 0.4
				_batch_add(_props_root, "box",
						Vector3(x + cos(a) * 0.9, y + 2.9, z + sin(a) * 0.9),
						Vector3(1.7, 0.08, 0.45), Color(0.22, 0.5, 0.2), 0.9)
		_:
			# Banner pole (TOMB / GRANDHALL / default).
			_batch_add(_props_root, "box", Vector3(x, y + 1.3, z),
					Vector3(0.16, 2.6, 0.16), Color(0.3, 0.22, 0.15), 0.9)
			_batch_add(_props_root, "box", Vector3(x, y + 2.1, z),
					Vector3(0.95, 1.2, 0.08), accent.darkened(0.35), 0.95)


## W12: one theme-specific weather emitter over the course volume
## (budget-guarded via _make_fx; visual only). Sets weather_kind so
## tests can assert the mapping without inspecting particle nodes.
func _build_weather() -> void:
	if nav.is_empty():
		return
	var tname := String(theme["name"])
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for n in nav:
		var p: Vector3 = n["pos"]
		lo = lo.min(p)
		hi = hi.max(p)
	var center := (lo + hi) / 2.0
	var extents := (hi - lo) / 2.0 + Vector3(3.0, 2.0, 3.0)
	var w: GPUParticles3D = null
	match tname:
		"SNOW", "FROST", "ALPINE":
			weather_kind = "snow"
			w = _make_fx(28, center, Color(0.92, 0.96, 1.0, 0.8), 6.0,
					0.4, 0.9, false, -0.6, extents, 12.0)
		"DESERT", "CANYON":
			weather_kind = "sand"
			w = _make_fx(24, center, Color(0.9, 0.78, 0.5, 0.5), 4.0,
					0.8, 1.6, true, 0.0, extents, 180.0)
		"JUNGLE", "OASIS":
			weather_kind = "fireflies"
			w = _make_fx(20, center, Color(0.6, 1.0, 0.4, 0.8), 5.0,
					0.2, 0.5, true, 0.0, extents, 180.0)
		"VOLCANO":
			weather_kind = "ember_rain"
			w = _make_fx(24, center, Color(1.0, 0.45, 0.15, 0.85), 3.0,
					0.5, 1.0, false, -1.2, extents, 20.0)
		"SPACE", "CYBER":
			weather_kind = "star_motes"
			w = _make_fx(20, center, Color(0.7, 0.9, 1.0, 0.7), 7.0,
					0.05, 0.15, true, 0.0, extents, 180.0)
	if w != null:
		add_child(w)


func _build_background() -> void:
	if String(theme["name"]) == "TOMB":
		return  # Sealed chamber: backdrop boxes would sit outside the shell (invisible waste).
	if not _shell_stats.is_empty():
		return  # Indoor shell: outdoor backdrop rocks would sit outside the walls.
	var rng := RandomNumberGenerator.new()
	rng.seed = 950 + Game.level_index
	if nav.is_empty():
		return
	var p0: Vector3 = nav[0]["pos"]
	for i in range(14):
		var ang := rng.randf() * TAU
		var dist := rng.randf_range(18.0, 38.0)
		var h := rng.randf_range(5.0, 16.0)
		var w := rng.randf_range(7.0, 16.0)
		var px := p0.x + cos(ang) * dist
		var pz := p0.z + sin(ang) * dist
		# Keep the backdrop off the course: the run can stretch far past
		# nav[0], so skip any rock whose footprint comes within w/2 + 6 of
		# ANY nav pad (review R1: 3/5 non-TOMB chambers had rocks on the path).
		var blocked := false
		for n in nav:
			var np: Vector3 = n["pos"]
			if Vector2(px - np.x, pz - np.z).length() < w / 2.0 + 6.0:
				blocked = true
				break
		if blocked:
			continue
		var c: Color = theme["stone"]
		c = Color(c.r * 0.45, c.g * 0.45, c.b * 0.5)
		_prop_box(px, p0.y + h / 2.0 - 3.0, pz, Vector3(w, h, w), c, 1.0)


func _build_light() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = theme["sun_rot"]
	sun.light_color = theme["sun"]
	# W5A: per-wing light energy tuning (theme field; default keeps old look).
	sun.light_energy = float(theme.get("sun_energy", 1.1))
	sun.shadow_enabled = true
	add_child(sun)
	var env := WorldEnvironment.new()
	env.name = "Env"
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = theme["sky_top"]
	sky_mat.ground_horizon_color = theme["sky_horizon"]
	sky_mat.ground_bottom_color = Color(0.2, 0.22, 0.28)
	sky_mat.sun_angle_max = 30.0
	sky.sky_material = sky_mat
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = float(theme.get("ambient", 0.9 if theme["name"] == "TOMB" else 0.6))
	# VFX: thin sun-lit haze so distant geometry reads with depth.
	e.fog_sun_scatter = 0.10
	e.fog_enabled = true
	e.fog_light_color = theme["sky_horizon"]
	e.fog_density = float(theme.get("fog", 0.005))
	env.environment = e
	add_child(env)


## W4 VISUAL: distributed rim lights along the chamber route. The prior
## single spawn light covered only about half of nav points; now place capped
## accent lights at evenly spaced route samples so geometry reads throughout.
## Visual only; each emitter has no shadows and is clear of the playable path.
func _build_rim_light() -> void:
	if nav.is_empty():
		return
	var accent: Color = theme.get("accent", Color(0.5, 0.9, 0.6))
	var light_count := mini(4, maxi(1, ceili(float(nav.size()) / 5.0)))
	for i in range(light_count):
		var sample := 0 if light_count == 1 else roundi(float(i) * float(nav.size() - 1) / float(light_count - 1))
		var rim := OmniLight3D.new()
		rim.name = "RimLight" if i == 0 else "RimLight_%d" % i
		rim.light_color = accent
		rim.light_energy = 1.35
		rim.omni_range = 26.0
		rim.shadow_enabled = false
		rim.position = nav[sample]["pos"] + Vector3(0, 6.0, 0)
		add_child(rim)


func _physics_process(delta: float) -> void:
	time += delta
	# Torch flicker (tomb only; the array is empty in other themes).
	for i in range(torch_lights.size()):
		torch_lights[i].light_energy = 2.6 + 0.5 * sin(time * 9.0 + float(i) * 1.7) + 0.2 * sin(time * 23.0 + float(i) * 3.1)
	# W5A: shared flame flicker (one material update), rune pulse, treasure
	# gold shimmer + warm light pulse. All cheap scalar writes.
	if flame_mat != null:
		flame_mat.emission_energy_multiplier = 2.0 + 0.55 * sin(time * 11.0) + 0.25 * sin(time * 27.0)
	if rune_mat != null:
		rune_mat.emission_energy_multiplier = 0.9 + 0.4 * sin(time * 1.6)
	for tm in treasure_mats:
		tm.emission_energy_multiplier = 0.8 + 0.35 * sin(time * 2.7)
	for tl in treasure_lights:
		tl.light_energy = 1.4 + 0.3 * sin(time * 2.1)
	for m in movers:
		var off: float = m["amp"] * sin(TAU * time / m["period"] + m["phase"])
		m["body"].position = m["center"] + m["axis"] * off + Vector3(0, -THICK / 2.0, 0)
	for s in spinners:
		s["body"].rotation.y += s["speed"] * delta
	for v in vanish_blocks:
		var t := fmod(time + float(v["phase"]), float(v["period"]))
		var solid: bool = t < float(v["solid"])
		if solid != v["is_solid"]:
			v["is_solid"] = solid
			v["col"].set_deferred("disabled", not solid)
		var a := 0.15
		if solid:
			a = 0.55 if t > float(v["solid"]) - 0.4 else 1.0
		v["mat"].albedo_color.a = a
	for b in blades:
		var boff: float = b["amp"] * sin(TAU * time / float(b["period"]) + float(b["phase"]))
		b["body"].position = b["center"] + b["axis"] * boff + Vector3(0, 1.5, 0)
	for s in scythes:
		var ang: float = float(s["amp"]) * sin(TAU * time / float(s["period"]) + float(s["phase"]))
		var piv: Node3D = s["pivot"]
		piv.basis = Basis(s["axis"], ang)
	for g in gases:
		var t := fmod(time + float(g["phase"]), float(g["period"]))
		var on: bool = t < float(g["active"])
		if on != g["is_on"]:
			g["is_on"] = on
			g["col"].set_deferred("disabled", not on)
		# W6: spike rig rises when the trap arms, retracts when safe.
		# Visual only - collision + bot timing (gas_safe) are unchanged.
		var rig: Node3D = g["rig"]
		var target_y := 0.0 if on else -1.05
		var cur_y: float = float(g["rig_y"])
		if not is_equal_approx(cur_y, target_y):
			cur_y = move_toward(cur_y, target_y, delta * 9.0)
			g["rig_y"] = cur_y
			rig.position.y = float(g["base_y"]) + cur_y
	for f in floods:
		var wt := flood_water_top(f)
		var pos := Vector3(float(f["cx"]), wt - 1.2, float(f["cz"]))
		(f["area"] as Area3D).position = pos
		(f["mesh"] as MeshInstance3D).position = pos
	for p in pillars:
		var off: float = float(p["amp"]) * sin(TAU * time / float(p["period"]) + float(p["phase"]))
		(p["body"] as Node3D).position.y = float(p["center_y"]) + off
	for cr in crumbles:
		if cr["state"] == "warning":
			cr["t"] += delta
			cr["mat"].albedo_color = Color(0.85, 0.45, 0.2)
			if cr["t"] > 0.7:
				cr["state"] = "gone"
				cr["t"] = 0.0
				cr["col"].set_deferred("disabled", true)
				cr["mat"].albedo_color.a = 0.15
		elif cr["state"] == "gone":
			cr["t"] += delta
			if cr["t"] > 3.0:
				cr["state"] = "solid"
				cr["col"].set_deferred("disabled", false)
				cr["mat"].albedo_color = Color(0.6, 0.5, 0.35)
				cr["mat"].albedo_color.a = 1.0


func _on_goal_entered(body: Node3D, area: Area3D = null) -> void:
	if body.is_in_group("player"):
		if _finish_emitted:
			return
		if cfg.get("treasure", false) and Game.relic_count() < Game.RELICS_NEEDED:
			var hud := get_node_or_null("../HUD")
			if hud != null and hud.has_method("toast"):
				hud.toast("NEED %d RELICS!" % Game.RELICS_NEEDED)
			return
		_finish_emitted = true
		# W8: the cleared route decides the all-coins star (any gate counts).
		if area != null:
			active_route_coins = int(area.get_meta("route_coins", coin_total))
		else:
			active_route_coins = coin_total
		finished.emit(_race_time())


func _race_time() -> float:
	var hud := get_node_or_null("../HUD")
	if hud != null and hud.has_method("get_time"):
		return hud.get_time()
	return 0.0


## Checkpoint activation: only when the player is grounded near it (W7 fix:
## respawn must go to the last checkpoint actually reached, never forward).
func checkpoint_at(pos: Vector3) -> Variant:
	for c in checkpoints:
		if absf(c.y - pos.y) < 3.0 and Vector2(c.x - pos.x, c.z - pos.z).length() < 2.5:
			return c
	return null


## Vanish block solid state + remaining solid time (headless bot timing).
func vanish_solid(v: Dictionary) -> bool:
	return v["is_solid"]


func vanish_remaining(v: Dictionary) -> float:
	var t := fmod(time + float(v["phase"]), float(v["period"]))
	return maxf(0.0, float(v["solid"]) - t) if t < float(v["solid"]) else 0.0
