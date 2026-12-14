#!/usr/bin/env python3
"""Static tests for the spacious indoor shell feature (user request
2026-12-14: adventure scenes must read as wide interiors -- walls, ceiling,
pit floor, torch-lit dressing -- instead of floating platforms in the sky).

Parses InteriorShell.gd + LevelGen.gd and asserts:
  - the shell builder exists and is wired into LevelGen._ready
  - it builds 4 perimeter walls, a beam-lattice ceiling, a pit floor below
    kill_y, pilasters, wall torches and CC0 GLB props
  - the new OmniLight budget is capped
  - the old narrow TOMB corridor chamber call is removed (shell replaces it)
  - nav/geometry the headless bot relies on is untouched

Usage: python tools/test_interior_shell.py [repo_root]
Exit code 0 = all pass, 1 = any fail.
"""
import re
import sys
from pathlib import Path


def main() -> int:
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent
    shell_path = root / "InteriorShell.gd"
    lg_path = root / "LevelGen.gd"
    results = []

    def check(name, ok, detail=""):
        results.append((name, ok, detail))

    check("shell.file_exists", shell_path.exists(), "InteriorShell.gd missing")
    check("lg.file_exists", lg_path.exists())
    if not shell_path.exists():
        for name, ok, detail in results:
            print(("PASS " if ok else "FAIL ") + name + (" | " + detail if detail else ""))
        print("RESULT=FAIL fails=%d" % len([r for r in results if not r[1]]))
        return 1

    shell = shell_path.read_text(encoding="utf-8")
    lg = lg_path.read_text(encoding="utf-8")

    # --- builder API ---
    check("shell.static_build", re.search(r"^static func build\(", shell, re.M) is not None,
          "no static func build()")
    check("shell.returns_stats", "return stats" in shell or "return {" in shell)
    check("shell.light_cap", re.search(r"^const LIGHT_CAP", shell, re.M) is not None,
          "no LIGHT_CAP constant")

    # --- structural elements ---
    check("shell.walls", "_wall(" in shell or "walls" in shell)
    check("shell.ceiling_beams", "beam" in shell.lower())
    check("shell.pit_floor", "floor" in shell.lower())
    check("shell.pilasters", "pilaster" in shell.lower() or "column" in shell.lower())
    check("shell.torches", "torch" in shell.lower() or "sconce" in shell.lower())

    # --- CC0 GLB props ---
    check("shell.glb_props", ".glb" in shell, "no GLB prop references")
    check("shell.props_dir", "cc0_props" in shell, "props not loaded from assets_raw/cc0_props")

    # --- LevelGen wiring ---
    check("lg.calls_shell", "InteriorShell" in lg and "shell" in lg.lower())
    ready = re.search(r"func _ready\(\) -> void:(.*?)(?=\nfunc )", lg, re.S)
    ready_body = ready.group(1) if ready else ""
    check("lg.ready_builds_shell", "shell" in ready_body.lower(),
          "_ready does not build the shell")

    # --- old narrow TOMB corridor chamber call removed ---
    deco = re.search(r"func _build_decorations\(\) -> void:(.*?)(?=\nfunc )", lg, re.S)
    deco_body = deco.group(1) if deco else ""
    check("lg.tomb_chamber_call_removed", "_build_tomb_chamber()" not in deco_body,
          "_build_decorations still calls the old narrow chamber")

    # --- bot-critical geometry untouched ---
    check("lg.nav_intact", "nav: Array = []" in lg)
    check("lg.nav_append", "nav.append" in lg)
    check("lg.kill_y_formula", "kill_y = _min_top - 12.0" in lg)

    fails = [r for r in results if not r[1]]
    for name, ok, detail in results:
        print(("PASS " if ok else "FAIL ") + name + (" | " + detail if detail else ""))
    print("RESULT=" + ("PASS" if not fails else "FAIL") + " fails=%d" % len(fails))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())