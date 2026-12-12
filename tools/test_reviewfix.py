"""Review-fix regression tests for 006-tomb (static source assertions).

R1 code review found two bugs:
1. _build_background ring around nav[0] only -> rocks on the course path
   (3/5 non-TOMB chambers hit; level 5 wraps the climb route).
2. _build_theme_props drops props by p.y - 0.6 assuming every nav waypoint is
   pad-top + 0.6, but checkpoint nav points are pad-top + 1.5 -> props float
   0.9 above the ground at checkpoints.

Fixes: background skips rocks near ANY nav pad; checkpoint nav points get a
"cp" flag and theme props skip them.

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
check("background checks all nav points",
      re.search(r"for \w+ in nav\b", body) is not None)
check("background skips rocks near pads",
      re.search(r"length\(\) < ", body) is not None and "continue" in body)

# --- Fix 2: checkpoint nav flagged, props skip them ---------------------------
# The checkpoint nav append must carry a "cp" marker.
cp_appends = re.findall(r"nav\.append\(\{[^\n]*\}\)", SRC)
check("checkpoint nav append carries cp flag",
      any('"cp": true' in a or '"cp":true' in a for a in cp_appends),
      str(cp_appends))

m2 = re.search(r"func _build_theme_props\(.*?\n(.*?)(?=\nfunc |\Z)", SRC, re.S)
check("_build_theme_props exists", m2 is not None)
body2 = m2.group(1) if m2 else ""
check("theme props skip checkpoint nav",
      '"cp"' in body2 and "continue" in body2)

print("RESULT=%s fails=%d" % ("PASS" if not fails else "FAIL", len(fails)))
sys.exit(0 if not fails else 1)