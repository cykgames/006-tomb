"""Review-fix regression tests for 006-tomb (static source assertions).

R1 code review found two bugs:
1. _build_background ring around nav[0] only -> rocks on the course path
   (3/5 non-TOMB chambers hit; level 5 wraps the climb route).
2. _build_theme_props drops props by p.y - 0.6 assuming every nav waypoint is
   pad-top + 0.6, but checkpoint nav points are pad-top + 1.5 -> props float
   0.9 above the ground at checkpoints.

Fixes: background skips rocks near ANY nav pad; checkpoint nav points get a
"cp" flag and theme props skip them.

R2 review found the original assertions were hollow: the background guard was
not pinned to the real w/2 + 6 margin, and the cp-flag check scanned the whole
file so ANY nav.append carrying "cp": true would pass. These tests now pin the
actual gate (margin + control flow) and scope the cp flag to the checkpoint
append (the one whose pos is the `cp` variable).

Run: python tools/test_reviewfix.py   (exit 0 = all pass)
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = (ROOT / "LevelGen.gd").read_text(encoding="utf-8")

fails = []


def check(name, ok, detail=""):
    print(("PASS " if ok else "FAIL ") + name + ((" -- " + detail) if detail else ""))
    if not ok:
        fails.append(name)


# --- Fix 1: background must respect all nav pads -----------------------------
m = re.search(r"func _build_background\(.*?\n(.*?)(?=\nfunc |\Z)", SRC, re.S)
check("_build_background exists", m is not None)
body = m.group(1) if m else ""
check("background loops over all nav points",
      re.search(r"for \w+ in nav\b", body) is not None)
check("guard uses Vector2(...).length()",
      re.search(r"Vector2\([^)]*\)\.length\(\)", body) is not None)
check("margin is w / 2.0 + 6.0",
      re.search(r"<\s*w\s*/\s*2\.0\s*\+\s*6\.0", body) is not None)
check("guard sets blocked + breaks", "blocked = true" in body and "break" in body)
check("blocked rock skipped via continue",
      re.search(r"if blocked:\s*\n\s*continue", body) is not None)

# --- Fix 2: checkpoint nav flagged, props skip them ---------------------------
# Scope the cp flag to the checkpoint append: the nav.append that carries
# "cp": true must also use the checkpoint position variable (`"pos": cp`).
cp_appends = [a for a in re.findall(r"nav\.append\(\{[^}]*\}\)", SRC)
              if '"cp": true' in a or '"cp":true' in a]
check("a nav append carries the cp flag", len(cp_appends) >= 1, str(cp_appends))
check("cp flag is on the checkpoint append (pos = cp)",
      any('"pos": cp' in a or '"pos":cp' in a for a in cp_appends), str(cp_appends))

m2 = re.search(r"func _build_theme_props\(.*?\n(.*?)(?=\nfunc |\Z)", SRC, re.S)
check("_build_theme_props exists", m2 is not None)
body2 = m2.group(1) if m2 else ""
# Theme props must read the cp flag and skip those waypoints.
check("theme props read the cp flag",
      re.search(r"\.get\(\s*\"cp\"", body2) is not None)
check("theme props skip cp waypoints via continue",
      re.search(r"if bool\([^\n]*\"cp\"[^\n]*\):\s*\n\s*continue", body2) is not None)
# TOMB is a sealed chamber: theme props must bail out early (prior-round fix).
check("theme props bail out for TOMB",
      re.search(r"world_name == \"TOMB\":\s*\n\s*return", body2) is not None)

print("RESULT=%s fails=%d" % ("PASS" if not fails else "FAIL", len(fails)))
sys.exit(0 if not fails else 1)