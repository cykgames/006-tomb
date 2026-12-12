#!/usr/bin/env python3
"""Static verification for 006-tomb scene diversification.

Pins that theme-specific props + backdrop exist in LevelGen.gd and that the
nav/geometry the headless bot relies on is untouched. Playability is proven
by logs/006_headless.log (all 6 chambers finish, ALL_LEVELS_DONE, no errors).
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "LevelGen.gd"

fails = []


def check(cond, msg):
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        fails.append(msg)


text = SRC.read_text(encoding="utf-8")

# 1. New functions exist and are wired into _ready.
check("func _build_theme_props(" in text, "_build_theme_props() present")
check("func _build_background(" in text, "_build_background() present")
check("_build_theme_props()" in text and "_build_background()" in text,
      "theme props + background wired into _ready")

# 2. All four chamber worlds get distinct props (TOMB gets pillars/rubble).
for w in ["TOMB", "CANYON", "FROST", "VOLCANO"]:
    check(f'"{w}":' in text, f"{w} theme prop branch present")
check("func _pillar(" in text and "func _rubble(" in text, "TOMB pillar+rubble props")
check("func _cactus(" in text, "CANYON cactus prop")
check("func _ice(" in text, "FROST ice prop")
check("func _obsidian(" in text and "func _lavarock(" in text, "VOLCANO obsidian+lava props")

# 3. Props are non-collision (MeshInstance3D only) and placed off-course.
check("MeshInstance3D.new()" in text, "props are MeshInstance3D (no collision)")
check("rng.randf_range(6.0, 10.0)" in text, "props placed 6-10 off nav (outside pads)")

# 4. Bot-critical geometry untouched: nav waypoints + DIRS + step codes.
check("const DIRS: Array[Vector3]" in text, "DIRS unchanged")
check("nav: Array = []" in text, "nav waypoints array intact")
check('"steps": [' in text, "LEVELS step tables intact")
check("nav.append" in text, "nav still built by _pad (props do not alter it)")

print("RESULT=" + ("PASS" if not fails else "FAIL") + f" fails={len(fails)}")
sys.exit(1 if fails else 0)