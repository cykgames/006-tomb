# 006-tomb — DEV CHECKPOINT (2026-11-15)

## W12 entertainment + scene richness (2026-12-25, v0.2.4/114, unpushed)
- Scene: LevelGen._build_landmarks() -- batched visual-only themed landmarks
  (crystal/obelisk/spire/palm/banner) strided ~18 candidates, clearance-checked
  vs all nav (never on another lane), + 2 banner poles flanking goal pad.
  _build_weather() -- one budget-guarded emitter per theme family:
  snow (SNOW/FROST/ALPINE), sand (DESERT/CANYON), fireflies (JUNGLE/OASIS),
  ember_rain (VOLCANO), star_motes (SPACE/CYBER), none otherwise.
- Entertainment: HUD coin streak (4 s window, STREAK xN label, toast at
  multiples of 5, fall breaks it) + KO counter (Main polls level.enemies
  shrink). Display-only: stars/saves unchanged.
- Enemies: pre-activation patrol circle around spawn anchor; predators
  (raptor/trex/boss) lunge 1.45x inside 6 m. Floor snap extracted to
  _snap_floor() shared by patrol + chase.
- Tests: tools/test_w12.tscn (30 chambers landmarks>=4 + weather mapping,
  HUD streak/KO, patrol/activation/lunge). Battery 16/16 + python 4/4 +
  bot clear route 0: 30/30 CLEAR_PASS (SHARD_PASS). APK v0.2.4/114 exported.

## Camera orbit drag (2026-12-12)

- Feature (user request): drag on the right half of the screen orbits the
  camera around the player — horizontal = yaw (drag distance = turn amount),
  vertical = pitch (final pitch clamped 10°–80°, never under the ground,
  never over the top). Angles persist after release (no auto-recenter).
  The top-right view button still cycles presets (TOP→6H→5H→7H); pressing it
  resets manual angles (preset overrides manual — expected).
- Touch routing: HUD._unhandled_input grabs the joystick first; only presses
  that miss the joystick zone AND land on the right half start an orbit; the
  first finger on the right half owns it (multi-touch safe). Joystick-zone
  touches never enter camera logic.
- Files: CameraRig.gd (orbit state + orbit_press/drag/release/can_start/
  touch_index + _apply_orbit spherical re-expression; cycle_view resets
  orbit), HUD.gd (_cam_rig() helper + orbit routing in _unhandled_input),
  tools/test_camera_orbit.py (static test, 23 assertions).
- Tests: RED 19/23 FAIL on unmodified source → GREEN 23/23.
  Logs: D:\cykagent-artifacts\games_camdrag_20261212\logs\RED_all.log /
  GREEN_all.log.
- BUILD_UNVERIFIED: no Godot toolchain on this machine — GDScript changes
  statically verified only; no compile/export/on-device test performed.
- Note: player movement is camera-relative, so orbiting the camera also
  rotates the movement axes (standard third-person behavior).

Status: **playable MVP**, headless regression green, APK built + on-device
boot/render/touch verified (Android arm64 test phone). NOT pushed (awaiting
consent). Built solo by **cykbot7** on user "go" (wave 1).

Attribution / handoff pass (2026-11-15): author tag `cykbot7` added to the
in-game title screen (LevelSelect.gd), README.md, and CREDITS.md. README.md is
now the takeover / debugging guide (design sources, architecture/file map,
step codes, build/test, known issues). LevelGen.gd header docstring corrected
(was stale "16 levels" inherited from 002; LEVELS table = 6 tomb chambers).

## What was built

Tomb Raider-style blocky 3D action-adventure on the 002-obby core (Godot
4.7.2, GL Compatibility, Android arm64, portrait). 6 hand-authored chambers
in one tomb, 3 relics gate the treasure finale.

Reused from 002 (read-only source): Player.gd controller (joystick, double
jump, coyote/buffer, ice, bounce, checkpoint respawn, headless nav bot),
CameraRig, Joystick/JumpButton/HUD, Audio, chunked ArrayMesh voxel terrain,
LevelSelect, Game progress autoload, export_presets pipeline, Kenney CC0 assets.

New tomb mechanics (LevelGen.gd step codes + Player.gd):
- `C` climb: tall ledge wall + auto-mantle grab zone (Player.start_mantle
  smooth pull-up; no extra button — touch friendly).
- `K` spike pit: Area3D kill (respawn) + metal cone visuals; jump over.
- `X` sliding blade: kill wall sweeping side-to-side; headless bot waits at
  the near edge until `blade_safe()` (|sin|>0.45) then crosses.
- `F` crumbling floor: collapses 0.7s after stepped on, respawns after 3s.
- `W` lever / `A` pressure plate: proximity/step activated, open a linked
  gate (latched). Each sits on its own floor pad.
- `D` gate: blocking wall, collision disabled + faded when opened.
- `R` relic: golden idol collectible; 3 persisted across chambers in
  Game.progress["relics"]; treasure goal gated on Game.relic_count()>=3.
- TOMB theme: sandstone, dark sky, emissive torches, ambient 0.9.

## Evidence (verified)

Headless regression bot, fresh progress (build/headless.log), exit 0:
```
FINAL level=0 name=ENTRANCE        time=6.39  falls=0 coins=6/6 stars=3 relics=0
FINAL level=1 name=BLADE HALL      time=11.93 falls=1 coins=6/6 stars=3 relics=0
FINAL level=2 name=LEVER GATE      time=8.35  falls=0 coins=5/5 stars=3 relics=1
FINAL level=3 name=PRESSURE PATH   time=8.78  falls=0 coins=6/6 stars=3 relics=2
FINAL level=4 name=CRUMBLE DEPTHS  time=8.54  falls=0 coins=5/5 stars=3 relics=3
FINAL level=5 name=TREASURE SANCTUM time=6.73 falls=0 coins=3/3 stars=3 relics=3
ALL_LEVELS_DONE
```
Relics accumulate 0->1->2->3 (chambers 3/4/5); treasure sanctum clears with 3.

APK: `build/006-tomb.apk` = 28,406,868 bytes (28.4 MB), arm64-v8a only,
debug-signed, export exit 0 (build/export.log).

Privacy: worktree scan (114 text files) = 0 sensitive hits (LAN IP / device
serial / user path / token / internal domain). build/ and .godot/ gitignored.

## Key decisions / ruled out

- **Auto-mantle climb** (walk/jump into ledge zone -> smooth pull-up) chosen
  over a dedicated climb button: fewer touch controls, headless-testable.
- **Latched gates** (lever/plate opens permanently) over timed/hold gates:
  simpler, bot passes without timing AI. Puzzle is spatial (reach the switch).
- **Cross-level relics + level-local treasure gate**: relics persist in Game;
  the final chamber's goal checks the total. Keeps the finale self-contained.
- **No fork**: GitHub search "tomb raider godot" yields only tr_lib (classic
  TR level parser, needs copyrighted assets). Built in-house on 002 instead.

## Root-cause bug fixed (important)

`_pad()` computed `center = _cursor + dir*(l/2) + Vector3(0, top-THICK/2, 0)`
where `top = _cursor.y + dy` — this **double-counts `_cursor.y`**. With the
cursor at y=0 (002's common case) it is harmless, but after a climb raises the
cursor to 3.5 every later pad landed at y6 instead of y3.5, leaving a 3.5m
hole the bot fell into. Fixed to absolute height:
`center = Vector3(_cursor.x, top-THICK/2, _cursor.z) + dir*(l/2)`.
Also fixed: climb nav targets the ledge TOP (a base waypoint sat below the
landing and never advanced); grab zone spans full wall height (a jumping bot
otherwise flies over it); mantle clears jump buffer; each checkpoint adds a
nav waypoint so respawn resumes forward (nearest-nav search otherwise picked
a waypoint before the checkpoint).

## Open items / next verification

- On-device boot/render/touch verified; extended human feel-test pending.
  Headless proves logic, not touch feel.
- Treasure gate BLOCK path (relics<3) not headless-tested (bot always has 3);
  logic is a simple count check + toast, verify on device.
- Debug-signed (no release keystore, same as 001/002).
- Balance: par times generous; blade/crumble timing tuned for the bot, may
  need easing for humans. More chambers / polish = post-MVP.
- LICENSE = MIT added for this in-house title (001/002 had none); adjust if
  the org prefers a different default.

## Reproduce

```bash
GODOT=~/tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe
"$GODOT" --headless --path . --import
"$GODOT" --headless --path .                       # bot clears all 6, exit 0
"$GODOT" --headless --path . --export-debug "Android" build/006-tomb.apk
```
Fresh-progress test: delete %APPDATA%/Godot/app_userdata/TombExplorer/progress.json
before the headless run to see relics accumulate from 0.

## Scene diversification (2026-12-12)

- User: "場景嚴重單調". 006 already had 4 themes + grass/cloud decor, but
  all four worlds used the SAME generic grass+cloud props (only palette
  differed). Added theme-specific scenery so each world reads distinct:
  TOMB broken pillars+rubble, CANYON cacti+rocks, FROST ice, VOLCANO
  obsidian + glowing lava rock; plus a distant desaturated backdrop.
- Props are non-collision MeshInstance3D, seeded, placed 6-10 units off the
  nav waypoints. Bot nav + step tables + DIRS untouched.
- Files: LevelGen.gd (_build_theme_props/_build_background + prop helpers,
  wired into _ready), tools/test_diversity.py. Existing test_themes.tscn
  (theme-rotation data assertions) left intact.
- Tests: tools/test_diversity.py 17/17 (logs/006_diversity_test.log).
  Headless autopilot: all 6 chambers finish, ALL_LEVELS_DONE, no script
  errors, 3 stars each (logs/006_headless.log).
- BUILD_VERIFIED via Godot 4.7.2 headless.

## Review-fix round (2026-12-12, commit 16acd58)

- TOMB chamber skips theme props/backdrop (sealed room made them
  duplicated/invisible); non-TOMB props drop 0.6 to sit on the surface.
  Parameter-level fix; headless re-run pending (BUILD_UNVERIFIED).

## Review-fix round 2 (2026-12-12, commit 98291b4)

- R1 code review HIGH x2:
  1. _build_background ring around nav[0] only -> rocks on the course
     path (3/5 non-TOMB chambers hit; level 5 wraps the climb route).
     Fix: skip any rock whose footprint comes within w/2 + 6 of ANY nav
     pad.
  2. _build_theme_props drops props by p.y - 0.6 assuming every nav
     waypoint is pad-top + 0.6, but checkpoint nav points are pad-top +
     1.5 -> props floated 0.9 above the ground at checkpoints. Fix:
     checkpoint nav append carries "cp": true; theme props skip cp nav.
- Test-first: tools/test_reviewfix.py (6 assertions). RED 4 fails on
  unmodified source -> GREEN 6/6. Logs:
  D:\cykagent-artifacts\games_fun_20261212\logs\reviewfix_RED.log /
  reviewfix_GREEN.log.
- Regression: test_diversity.py 16/16, test_camera_orbit.py 28/28,
  test_themes.tscn TEST_THEMES PASS.
- BUILD_UNVERIFIED (delta): no headless autopilot harness for 006;
  GDScript compile-verified via test_themes.tscn headless run.

## Headless theme verification (2026-12-13, commit adc17db)

- test_themes.tscn headless: TEST_THEMES PASS, 4 distinct themes, all 6
  chambers build ok (logs/006_headless_themes.log) -> level-generation level
  BUILD_VERIFIED. No autopilot harness -> gameplay-level still UNVERIFIED.
- test_reviewfix.py 12/12 GREEN (cp-flag nav + theme-props TOMB bail-out).
- test_camera_orbit.py 28/28 (slide-orbit no regression).


## R2 評審修復（2026-12-13，commit e57bdc4）
- code_2 非阻塞：show_finish() 補 force_release（orbit+joystick），與 toggle_pause
  對稱。test_reviewfix GREEN。CameraRig 滑動環視無回歸（code_2 R2 確認）。

## W4A — 30-chamber expansion (2026-12-13, W4A/W4A2/W4A3)

Uncommitted working-tree expansion from 6 → 30 chambers. CameraRig.gd,
Audio.gd, project.godot, autoload/music.gd untouched. NOT committed/pushed.

### Chamber / wing layout (5 wings × 6 = 30)

Wing = `index / PER_WORLD` (LevelSelect groups by `idx = w*PER_WORLD + i`).
`Game.LEVEL_COUNT=30`, `WORLD_COUNT=5`, `PER_WORLD=6`. Original 6 chambers
preserved: old 0–4 keep indices 0–4; old 5 (TREASURE SANCTUM) moved to 29.

- **Wing 0 · THE TOMB** (L0–5): ENTRANCE, BLADE HALL, LEVER GATE,
  PRESSURE PATH, CRUMBLE DEPTHS, SUNKEN COURT
- **Wing 1 · THE CRYPT** (L6–11): OSSUARY, GAS HOLLOW, BONE GALLERY,
  CRYPT RUN, SILENT NAVE, CATACOMB GAP
- **Wing 2 · THE OASIS** (L12–17): PALM SHORE, MIRAGE WELL, LOTUS MARSH,
  SUNKEN BAZAAR, DRY CANAL, OASIS CROWN
- **Wing 3 · THE SKY VAULT** (L18–23): CLOUD STAIR, WIND TERRACE,
  KEYED SANCTUM, HANGING GARDENS, STORM ARCHIVE, VAULT APEX
- **Wing 4 · THE ABYSS** (L24–29): DESCENT, VOID BRIDGE, MAGMA WEB,
  LAST GAUNTLET, ABYSS GATE, TREASURE SANCTUM (treasure finale)

### New mechanics (W4A step codes)

Added to the existing set (P pad, G gap, L lava, M mover, B bounce, V vanish,
S spinner, I ice, T turn, C climb, K spikes, X blade, F crumble, W lever,
A plate, D door, R relic):

- **Y = scythe** (w): swinging blade hazard, timed sweep across the pad.
- **E = gas vent** (d): periodic gas eruption; kill area around the vent.
- **N = sinking sand** (w, l): sand pad that sinks under the bot.
- **U = flood** (d): rising-water hazard. Bot waits at a wait point until
  `flood_safe()` (water low + receding), then crosses before it rises.
- **Q = pillar elevator** (d): moving pillar platform.
- **J = key**, **O = locked door** (id, w): key-gated door puzzle.

### New themes

`LevelGen.THEMES.size() == 8`: original 4 (TOMB, CANYON, FROST, VOLCANO) +
4 new (**CRYPT**, **OASIS**, **SKY**, **ABYSS**). New chambers use the new
themes; the original chambers keep their legacy theme tags. New themes carry
`ambient`/`fog` tuning (CRYPT/ABYSS darker + foggier, OASIS/SKY brighter).

### Relic system

6 relics (`relic1`..`relic6`), each referenced exactly once across LEVELS,
persist cross-level in `Game` (autoload). `RELICS_NEEDED == 6`. The treasure
finale (L29 TREASURE SANCTUM) goal is gated on holding all 6.

- relic1 LEVER GATE · relic2 PRESSURE PATH · relic3 CRUMBLE DEPTHS ·
  relic4 BONE GALLERY · relic5 LOTUS MARSH · relic6 KEYED SANCTUM

### Save migration design (save v2)

`Game.SAVE_VERSION = 2`. Old 6-chamber saves keyed `progress.json` by chamber
index 0–5 with **no** version field. W4A moves the treasure finale (old key 5
→ new key 29), so `load_progress()` remaps old-format saves on load:

- keys 0–4 → identity; key 5 → 29 (stars/time/coins/relics preserved).
- version 2 written back to disk; stale key 5 removed (new chamber 5
  SUNKEN COURT starts fresh).
- version-2 saves load unchanged (no remap, no rewrite).
- guard: keys ≥ 6 in an old save are dropped (ambiguous).
- fresh saves carry `"version": 2`.

Covered by `tools/test_w4_migration.gd` (4 cases) → W4MIG_PASS.

### Clear sweep — 30/30 (W4A3)

Headless autopilot, `mode=clear`, all 30 chambers **CLEAR_PASS**. Total
falls = 17 (all recoverable; every chamber finishes within cap):

| falls | chambers |
|------:|----------|
| 0 | L0, L2, L3, L4, L6, L7, L8, L10–L23, L25, L28, L29 (24 chambers) |
| 1 | L1 BLADE HALL, L5 SUNKEN COURT, L9 CRYPT RUN |
| 2 | L27 LAST GAUNTLET |
| 6 | L24 DESCENT, L26 MAGMA WEB |

W4A3 fixes on top of W4A2:
- **L10 SILENT NAVE** — two adjacent gas vents `["E",3],["E",3]` put the gas1
  wait point inside gas0's kill area (death loop). Fix: insert a pad between
  them → `["E",3],["P",4,4],["E",3]` (applied by W4A2, verified here).
- **L25 VOID BRIDGE** — `_flood()` calls `_pad(4,d)` (advances cursor by d)
  *and* `_cursor += dir*d` (double-advance), leaving an extra d-length gap
  after every flood pad. VOID BRIDGE's explicit `G 3.0` after the flood added
  to that, making an **8.0-unit gap** — beyond the bot's ~7.8 max double-jump,
  so it clipped P4 8's near wall and fell (144 falls). Fix: drop the redundant
  post-flood `G 3.0` and redesign to 7 steps with a pad landing right after the
  flood (post-flood gap = the flood's own 5.0, the proven-jumpable pattern from
  MIRAGE WELL): `G 2.5, P 4 6, G 3.0, U 5, P 4 6, G 2.5, P 4 8`. Now falls=0.
  (The `_flood` double-advance was left as-is — every flood level is tuned
  around it; removing it would desync DRY CANAL's stacked-flood wait points.)

### Tests + boot (W4A3)

- `tools/test_w4_count.tscn` → **W4COUNT_PASS** (30 chambers, 5×6, 8 themes,
  relic1–6 each once, treasure last, originals preserved).
- `tools/test_w4_migration.tscn` → **W4MIG_PASS** (save v2 remap).
- Headless boot `Main.tscn --quit-after 180` → 0 script errors.

### Logs (D:\cykagent-artifacts\games_expand_20261213\logs\)

- `W4A3_L10.log` — L10 SILENT NAVE CLEAR_PASS (falls=0)
- `W4A3_L25.log` — L25 VOID BRIDGE CLEAR_PASS (falls=0)
- `W4A3_clear30.log` — full 30/30 sweep, all CLEAR_PASS, falls=17
- `W4A3_GREEN_count.log` — W4COUNT_PASS
- `W4A3_GREEN_migration.log` — W4MIG_PASS
- `W4A3_boot.log` — clean headless boot (0 script errors)

Repro (per-chamber): `Godot_v4.7.2-stable_win64_console.exe --headless
--fixed-fps 60 --path . res://tools/test_w4_runner.tscn -- mode=clear
start=<N> count=1 fall_debug=1 lava_debug=1` (note `-- key=value` syntax).
---

## W4C — Procedural music (autoload/music.gd), 2026-12-13

Replaced the single looping `audio/bgm.wav` with 7 real-time
synthesised tracks (`AudioStreamGenerator` 22050 Hz, recipe-based
sequencer: lead/bass/arp voices + drums, 32-step patterns, soft
saturation). Pattern reference: 002-obby `autoload/music.gd` (b4c6a20).

### Tracks + mapping (poller: scene path + Game.level_index, 0.25 s)

| Track | Where | Mood / params |
|-------|-------|---------------|
| `menu_theme` | LevelSelect (any non-Main scene) | calm D-dorian 84bpm, triangle lead |
| `tomb_theme` | wing 0 THE TOMB (world 0) | mysterious A-minor 96bpm, square lead, saw drone bass |
| `crypt_theme` | wing 1 THE CRYPT (world 1) | eerie E-phrygian 70bpm, long saw pads, sparse |
| `oasis_theme` | wing 2 THE OASIS (world 2) | bright G-major 120bpm, bouncy square arp |
| `sky_theme` | wing 3 THE SKY VAULT (world 3) | airy C-lydian 88bpm, high sine voices |
| `abyss_theme` | wing 4 THE ABYSS (world 4) | driving F-harmonic-minor 142bpm, 16th arp pulse |
| `treasure_finale` | chamber 29 TREASURE SANCTUM (`treasure: true`) | triumphant Bb-major 126bpm, fanfare arp |

Chamber -> track uses each chamber's `world` field (chambers are
interleaved across wings in LEVELS, so `level_index / PER_WORLD` would
be wrong). Crossfade 0.7 s between tracks (two channels, tweened
volume_db).

### Ducking + persistence + headless

- **Ducking**: `Audio.gd` emits new `sfx_played(sound_name)` signal on
  every `play()`; Music autoload lazily hooks the in-scene `Audio`
  node, drops music gain to 0.5 on SFX, recovers at 1.5/s.
- **Audio.gd**: bgm.wav player removed; `start_bgm()` kept for Main.gd
  (delegates to `Music.refresh()`), `stop_bgm()` kept as no-op.
  SFX pool untouched.
- **Volume**: persisted in `user://tomb_music.cfg` (own ConfigFile;
  Game.gd untouched). Default -8 dB.
- **Headless guard**: `DisplayServer.get_name() == "headless"` -> no
  AudioStreamPlayer created, nothing pushed to a device; mapping logic
  still runs so tests can verify resolution.
- **project.godot**: only the `[autoload]` Music registration line added.

### Tests + boot (W4C)

- `tools/test_music_map.tscn` RED (pre-implementation): FAIL,
  `/root/Music autoload missing` -> `W4C_RED_music.log`.
- `tools/test_music_map.tscn` GREEN: **MUSIC_MAP_TEST_PASS** (>=7
  tracks, menu/treasure exist, 5 wings distinct, all 30 chambers resolve,
  treasure chamber -> finale track, no identical param sets) ->
  `W4C_GREEN_music.log`.
- Sweep mode (`-- sweep`): menu + 5 wings + treasure all resolve and
  play_track headless-safe -> `W4C_map_sweep.log` (SWEEP_OK).
- Headless boot `Main.tscn --quit-after 180` -> 0 script errors ->
  `W4C_boot.log`.
- Regression: `test_w4_count.tscn` still W4COUNT_PASS. Note:
  `test_themes.tscn` FAILs on this tree but is **pre-existing** (last
  touched 9d53fe2, asserts the old 6-chamber theme rotation; W4A changed
  chambers without updating it; file is off-limits for W4C).

### Logs (D:\cykagent-artifacts\games_expand_20261213\logs\)

- `W4C_RED_music.log` — RED: MUSIC_MAP_TEST_FAIL count=1 (no autoload)
- `W4C_GREEN_music.log` — GREEN: MUSIC_MAP_TEST_PASS
- `W4C_map_sweep.log` — SWEEP_OK, all 7 tracks resolve
- `W4C_boot.log` — clean headless boot (0 script errors)

Repro: `Godot_v4.7.2-stable_win64_console.exe --headless --path .
res://tools/test_music_map.tscn [-- sweep]`.

## W4 收斂狀態（games_expand_20261213，2026-12-13）

- **W4 全波收斂：6/6 全 PASS**（批判輪 5 PASS + 1 FAIL visual → W4FIX 修 → 審核輪 6/6）。
- Commits：`73b7737`（W4A 30 chambers）+ `1e582c2`（W4C music）+ `4a0bb22`（W4FIX，HEAD）。tree clean，🔴 未 push。
- W4FIX 內容：LevelGen world 欄位 1-4→0、sand 暖色+沙丘+角柱 telegraph、TREASURE 專屬主題（index 8）+金堆+宝石+暖光。
- 驗證：30/30 CLEAR_PASS（`W4FIX_clear30.log`）、4 測試 GREEN（`W4FIX_test_*.log`）、relics 6/6、save hash 不變。
- 票檔：`D:\cykagent-artifacts\games_expand_20261213\logs\W4_critique_*.md` / `W4_review_*.md`。
- 非阻塞 OPEN：bot wait-point 幾何（L5/L9/L24/L26/L27 falls，bot artifact）、treasure pile y double-add latent、sand decor 穿模 by-design、LevelSelect/HUD wing 標籤 interleaved 誤標。

## W5A — Visual polish (particles, material detail, lighting accents), 2026-12-13

畫面細緻化 ONLY — no gameplay/nav/save/mechanic changes. Single file:
`LevelGen.gd` (+202/-7). All additions are visual-only MeshInstance3D /
GPUParticles3D / material tweaks; nav, collision, timing, save untouched.

### What was added

- **THEMES**: per-theme `accent` color + `sun_energy` (per-wing light tuning;
  `_build_light` now reads `theme.get("sun_energy", 1.1)`).
- **Particles** (`_make_fx` helper, GPUParticles3D + ParticleProcessMaterial,
  <=24 particles/emitter, unshaded emissive StandardMaterial3D, alpha
  color-ramp fade, shadows off):
  - Torch embers (6/torch, TOMB/CRYPT/ABYSS), dust motes (20/chamber, all),
    gas bubbles (10/vent, emitting ONLY while gas active — telegraph stays
    honest, toggled in `_physics_process`), sand grains (12/sand pad),
    treasure sparkles (12, finale).
- **Geometry/material detail**:
  - Torch brazier bowl accent under each flame.
  - TOMB chamber: accent trim band mid-wall + floor-edge trim strips +
    pulsing rune slabs on inner column faces (shared `rune_mat`).
  - CRYPT/ABYSS: `_build_rune_stones()` — small emissive rune stones on the
    pad edge (opposite the torches), shared pulsing material.
- **Lighting detail**:
  - Shared torch flame material flicker (single material update/frame).
  - Rune pulse (slow sine), treasure gold shimmer (emission oscillation) +
    warm light pulse. All cheap scalar writes in `_physics_process`.

### Perf budget (mobile)

- StandardMaterial3D only; every emitter <=24 particles (constraint <64).
- Worst-case chamber: ~10 emitters (dust + ~5 torch embers + gas/sand/treasure)
  => ~10 extra draw calls, negligible particle count.
- No new shadow casters; particles `cast_shadow=OFF`, lights `shadow_enabled=false`.

### Verification (all GREEN, logs in D:\cykagent-artifacts\games_expand_20261213\logs\)

- Headless boot `Main.tscn --quit-after 180` -> 0 script errors, 0 warnings
  (`W5A_006_boot.log`).
- `test_w4_count.tscn` -> W4COUNT_PASS (`W5A_006_test_count.log`).
- `test_w4_migration.tscn` -> W4MIG_PASS (`W5A_006_test_migration.log`).
- `test_themes.tscn` -> TEST_THEMES PASS (`W5A_006_test_themes.log`).
- `test_music_map.tscn` -> MUSIC_MAP_TEST_PASS (`W5A_006_test_music.log`).
- Full 30/30 clear sweep -> all CLEAR_PASS, relics 6/6, save hash unchanged,
  falls=17 (identical to W4A3 baseline) (`W5A_006_clear30.log`).

### Web sources

- GPUParticles3D / ParticleProcessMaterial API:
  https://docs.godotengine.org/en/stable/classes/class_gpuparticles3d.html
  (emission shape/velocity/gravity live on ParticleProcessMaterial, not on
  GPUParticles3D — first boot caught this as a parse error, fixed).

### Notes / OPEN

- `test_themes.tscn` was flagged pre-existing-FAIL in the W4C checkpoint, but
  it is GREEN on this tree (updated in 1e582c2); baseline re-confirmed before
  changes (`W5A_006_baseline_*.log`).
- Godot 4.7.2 toolchain present on this machine (contrary to the 2026-12-12
  camera-orbit checkpoint note) — boot + sweep actually executed, not just
  static verification.


## W5 收尾狀態（games_expand_20261213，2026-12-13）— 🏁 主軸完工

- W5 全線收尾收斂：批判輪 6/6 PASS → 審核 R1 5/6（002 perf blocker）→ W5FIX → **R2 6/6 全 PASS**。
- 本 repo W5 commits：見 git log（W5A visual polish + W5B integration helper + 如有 W5FIX）。
- 整合測試：`tools/w5_count.tscn`（section=count/lights/music/det）；driver 在 artifacts `tools/w5_integration.py`。
- 票檔：`D:\cykagent-artifacts\games_expand_20261213\logs\W5_critique_*.md` / `W5_review_*.md` / `W5R2_review_*.md`。
- 🔴 未 push。

## Audio replacement pass (2026-12-19, games_audio)

Procedural synth replaced with real CC0/OGA assets (commit `a24d7ca`, not pushed):
- **BGM**: 15 tracks (OGG) — per-depth themes (tomb/crypt/oasis/sky vault/abyss etc.) audibly distinct.
- **SFX**: 7 CC0 one-shots.
- **Credits**: CREDITS.md per-track URL + license + download date.
- **APK**: 41.75 -> 43.25 MB (+1.50 MB, within +3 MB budget).

## W7 — turns + level-select swipe + in-level exit (2026-12-20, games_fun)

User feedback (Agent Room): "006 太無聊，幾乎都是直線 / 選關卡手明明是划動卻變成選關卡 / 進入關卡無法退出". Three fixes, all test-first:

**1) Routes were all straight -> added turns (T step).**
- New `"T"` step code in `LevelGen._do_step` rotates the route direction 90° (`_dir = (_dir ± 1) % 4`); `DIRS` unchanged. A corner nav waypoint is appended so the headless bot walks the corner instead of cutting it.
- All 30 chambers redesigned with 1-2 turns each (both axes bend per level). `tools/test_routes.gd` (RED->GREEN) asserts every level's route bends on BOTH x and z (dx!=0 and dz!=0) -> ROUTES_PASS.
- **Climb-after-turn geometry fix**: a climb (C) placed immediately after a turn is approached by the bot from the SIDE (old direction), missing the grab zone (which faces the new direction's back) -> bot oscillates against the wall forever (L0/L19/L29 stuck, clear sweep FAIL). Fixed by reordering those 3 levels so the turn comes AFTER the climb (climb always approached head-on). Also `_do_step` now skips the corner waypoint when the next step is a climb (defensive).
- Clear sweep 30/30 SHARD_PASS + struct 30/30 STRUCT_PASS (`logs\W7_clear_sweep3.log`, `W7_struct_GREEN2.log`).

**2) Level select: swipe now works (was tap-only).**
- `LevelSelect.gd`: added `_on_gui_input` — a drag > 60px (or fast flick > 500px/s) pages the wing; a still press (< 60px, < 500px/s) still selects a chamber. Tap preserved, swipe added.
- `tools/test_level_select.gd` (RED->GREEN): synthetic drag/flick/tap through `_on_gui_input` -> LEVEL_SELECT_LAYOUT_PASS.

**3) In-level exit: HUD pause menu.**
- `HUD.gd`: pause button now opens a menu (Resume / Restart / Quit to level select) instead of instant-quit; `quit_to_select()` -> `Game.to_level_select()`. Pause button hit-area enlarged.
- Verified via headless battery (no crash) + manual flow.

**Regression**: `test_w4_count.gd` ORIG baseline re-pinned to the turn-rich redesign (was pinning the old straight steps) -> W4COUNT 23/23. Full battery green: ROUTES / LEVEL_SELECT_LAYOUT / W4COUNT / TEST_THEMES / MUSIC_MAP / JOYSTICK / AUDIO all PASS.
- 🔴 Not pushed.

## W8 — multi-goal fork routes (2026-12-23)

User (Agent Room): "可以改成多點目標，任一路線達成都算數" (follows the W7
"006 都在跑直線" feedback; adds up/down route choices).

**Engine (`LevelGen.gd`)**
- New step `["H", [[steps...], [steps...], ...]]`: fork. Branches are QUEUED
  and built AFTER the parent route + its goal pad (`_build_pending_forks`),
  so the parent route's hazard creation order / phase stays byte-identical
  to a single-route chamber (W8 lesson: building branches inline shifted the
  main blade's `phase = blades.size() * 1.7` and broke the bot's wait window
  on L4).
- Every branch opens with its own `T` turn step (also drops the corner
  waypoint the bot needs), runs its steps from the fork cursor, and closes
  with its OWN goal pad + gate (`_pad` goal case appends `goal_positions` /
  `goal_route_coins`). The parent resumes after the fork and ends at its own
  goal (`route id 0`). `route_count = 1 + branches` (= `goal_positions.size()`).
- Reaching ANY gate emits `finished` once (`_finish_emitted` guard) and sets
  `active_route_coins` from the gate's `route_coins` meta — the all-coins star
  is judged on the cleared route's own coin total (`prefix + route coins`).
- `goal_pos` stays the MAIN route goal (InteriorShell anchoring / fallback);
  `nearest_goal(pos)` + `coins_for_route_at(pos)` feed the HUD progress bar
  and the per-route COIN denominator.
- Nav entries, `_boxes` entries and child nodes are tagged with `"route"`
  (`_tag_route`): -1 = shared prefix, 0 = main, 1..N = branches.
- `blade_safe()` is now direction-aware (`|sin|>0.45 and sin*cos>0`), the
  old |sin|-only gate could start a crossing while the blade swept back in.
- Bot route filter: `Player._autopilot_think` skips foreign-route nav
  (`Game.bot_route`, default 0 = main). `tools/levels_runner.gd` accepts
  `-- route=N`; full-sweep relic assertion only applies to route 0.

**Level data**: all 30 chambers keep their original main route verbatim and
gain 2 branches at a fork: branch 1 = UPPER (climb 3.0 / pillar elevator +2
to a higher goal), branch 2 = LOWER (pad at dy -2.0 to a lower goal + wing
hazard: spike/blade/scythe/gas/flood/lava). 3 goal targets per chamber,
up + down goals in every chamber. 6 relic steps stay on the main route.
Fork points: default after the first pad; L0 after its climb ledge (forking
after P4x12 put the lower branch inside the main spike strip's 10 m kill
volume), L29 after its first elevated pad (main turns -x there).

**Tests**
- NEW `tools/test_multi_goal.tscn`: per chamber >=2 goals, gates == goals,
  up+down goal heights, goals spaced, every goal has a goal nav waypoint,
  NO cross-route pad XZ overlap, NO cross-route hazard overlap (kill zones /
  solid bodies vs other routes' pads), entering EVERY gate finishes once
  with that gate's own route coins.
- `tools/test_routes.gd`: also asserts >=2 fork branches and >=1 turn in
  every branch; every goal bends on both axes.
- `tools/test_w4_count.gd`: ORIG re-pinned (L0-4, L29 now include H), deep
  recursive compare, relic scan descends into branches.
- Headless bot sweeps (`tools/test_w4_runner.tscn -- mode=clear route=N`):
  route 0 / 1 / 2 each 30/30 CLEAR_PASS (wall ~16-19 s each); struct 30/30;
  full battery green (ROUTES / MULTIGOAL / W4COUNT / W5COUNT / THEMES /
  LEVEL_SELECT / MUSIC_MAP / JOYSTICK / MIGRATION / SHELL / W4_POLISH /
  AUDIO_ASSETS / static python tests); Main.tscn headless boot clean.
- APK: exported `build/006-tomb.apk` (v0.1.9 / code 109).

## W9 — long courses: route x6+ (2026-12-23)

User (Agent Room): "太快抵達終點了吧，規模大點，路徑至少要現在的 6 倍".

**Approach**: every chamber gets a shared serpentine PREFIX before its own
steps (`_snake_steps` in `LevelGen.gd`), built while `_route_id == -1`, so
it lands in the shared prefix: all three W8 routes (main + upper + lower)
lengthen together and the fork/goal geometry, hazards and per-route coin
logic are untouched.

- 7 lanes, `SNAKE_PITCH = 12 m` apart; north-bound lanes all end on the same
  north line, south ends step back lane by lane (44/44/48/52 m lane pairs
  `SNAKE_LANE_LENS`), so the corridor never overlaps itself; every connector
  is `T -> G 3 -> P 4x9 -> T` (east 12 m).
- Lane filler `_snake_lane_steps(target, haz, phase)`: repeats
  `[G 2, P 4x6, hazard, P 4x6]` cells using the wing's own hazard palette
  `SNAKE_HAZ` (same codes the wing's chambers already use) + closing pad,
  exact remaining length via last pad. 12 turn steps in the prefix.
- `SNAKE_RUNWAY = 24 m` exit leg between the last lane and the chamber's
  original steps: keeps the fork subtree (extends up to 40 m forward /
  +-52 m sideways / 3 m back) clear of the snake corridor (incl. 10 m kill
  strip widths; verified by `test_multi_goal` cross-route + hazard checks).
- `cfg` is duplicated per build (LEVELS stays const) and effective
  `par = par + SNAKE_PAR_EXTRA (300 s)` -> 345-370 s; `levels_runner.gd`
  reads `level.cfg["par"]` for the bot cap.
- Mobile budgets kept flat: torch OmniLights / embers strided
  (`ceil(nav/48)`), grass strided (`ceil(nav/36)`), theme props skip any
  spot within 3.5 m of another nav waypoint (tight snake lanes), flag/coin
  meshes + coin/pole materials shared (`_cached_box`, `_coin_mat_get`),
  crumble/blade/scythe/sand meshes shared.

**Verification**
- NEW `tools/test_scale.gd`: snake prefix = 428 m; ALL 90 routes >= 6x the
  pre-W9 baseline (measured 921d958): actual 477-536 m, ratio x7.99..x13.86;
  par check -> SCALE_PASS.
- `test_routes` ROUTES_PASS, `test_multi_goal` MULTIGOAL_PASS.
- Bot clear sweeps: route 0 / 1 / 2 each 30/30 CLEAR_PASS (~80-105 s sim per
  level, wall ~90 s per full sweep), struct 30/30 STRUCT_PASS.
- Full battery green: W4COUNT / W5COUNT / THEMES / LEVEL_SELECT / MUSIC_MAP /
  JOYSTICK / MIGRATION / SHELL / W4_POLISH (unique meshes 1914 < 2500) /
  AUDIO_ASSETS + 4 static python tests; `Main.tscn` headless boot clean.
- APK: exported `build/006-tomb.apk` (v0.2.0 / code 110).

## VFX pass 2 -- realistic block hero + weathered tomb (2026-12-24)

Pass 1 shot `build/vfx_a_0.png` was a saturated yellow checker floor with a
white cube hero. This pass keeps the voxel/block style but makes it read as
weathered stone + a gear-laden explorer, within the existing mobile budgets.

**Player.gd** -- block adventurer is now the DEFAULT hero (the Kenney glTF at
`assets/character.glb` stays as an opt-in fallback, run with `++gltf_char=1`;
the gltf path, limb pivots `_leg_l/_leg_r/_arm_l/_arm_r` and gltf animation
handling are untouched). New muted explorer palette (dark olive jacket, leather
backpack + straps, belt + buckle, gloves, charcoal trousers, side-swept hair,
eyes + brows), materials via `GlowFx.lit_mat` (rough 0.85, rim 0.3) cached per
colour, and a `GlowFx.blob_shadow_3d` contact shadow at the feet.

**LevelGen.gd** -- terrain tops/sides desaturate + darken the raw theme colour
and add deterministic per-voxel jitter (weathered stone/sand, no more neon
checker); chunk material gets stronger triplanar detail + rim; hazard edge
stripes muted from neon yellow to ochre; new `_build_pad_dressing()` adds AO
fade strips at wall/floor seams, cracked-tile + moss accents on the pit floor
and faded banner strips on the walls (all batched MultiMesh, no lights,
no particles, no collision/nav change).

**InteriorShell.gd** -- `_ao_seams()` adds ground-contact AO fade strips at
the wall/floor seams + a dark base trim band for every theme (batched, cached
materials; identical across themes so SCENE_VARIETY fingerprints stay
distinct).

**fx/glow_fx.gd** -- fixed `DEPTH_DRAW_NEVER` -> `DEPTH_DRAW_DISABLED` (the
former does not exist in Godot 4.x and broke compilation of every dependent
script).

**Verification** -- full battery green: ROUTES / MULTIGOAL / SCALE / W4COUNT /
W5COUNT / THEMES / LEVEL_SELECT / MUSIC_MAP / JOYSTICK / MIGRATION / SHELL /
W4_POLISH (unique meshes 1914 < 2500) / AUDIO_ASSETS + 4 static python tests;
`Main.tscn` headless boot clean. Fresh shots `build/vfx2_0.png` (TOMB) and
`build/vfx2_4.png` (FROST) reviewed with the image reader: floor reads as
weathered stone with subtle voxel variation, hero reads as a gear-laden block
explorer with contact shadow; no z-fighting / floating geometry / black
artifacts.
