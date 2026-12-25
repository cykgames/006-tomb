#!/usr/bin/env python3
"""Static tests for the camera orbit-drag feature (user request 2026-12-12,
quadrant revision 2026-12-14).

Parses CameraRig.gd + HUD.gd + Joystick.gd and asserts the circle design
(2026-12-25): the joystick owns only its 1.5x disc-radius grab circle; every
point outside that circle can start a camera orbit drag;
drag handling exists, pitch is clamped, the view-cycle button path is
preserved, and angles persist after release.

Usage: python tools/test_camera_orbit.py [repo_root]
Exit code 0 = all pass, 1 = any fail.
"""
import re
import sys
from pathlib import Path


def func_body(src: str, name: str) -> str:
    """Return the body of `func name(...)` up to the next top-level line."""
    m = re.search(r"^func %s\(.*?:\s*$" % re.escape(name), src, re.M)
    if not m:
        return ""
    rest = src[m.end():]
    body = []
    for ln in rest.splitlines(keepends=True):
        if ln.strip() == "":
            body.append(ln)
            continue
        if not ln[0].isspace():
            break
        body.append(ln)
    return "".join(body)


def main() -> int:
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent
    rig = (root / "CameraRig.gd").read_text(encoding="utf-8")
    hud = (root / "HUD.gd").read_text(encoding="utf-8")
    joy = (root / "Joystick.gd").read_text(encoding="utf-8")
    results = []

    def check(name, ok, detail=""):
        results.append((name, ok, detail))

    # --- CameraRig: orbit API ---
    for fn in ("orbit_drag", "orbit_press", "orbit_release", "orbit_can_start", "orbit_touch_index"):
        check(f"rig.func_{fn}", f"func {fn}(" in rig)
    check("rig.orbit_touch_state", "var _orbit_touch := -1" in rig)

    # --- pitch clamp ---
    check("rig.pitch_min_const", re.search(r"^const ORBIT_PITCH_MIN", rig, re.M) is not None)
    check("rig.pitch_max_const", re.search(r"^const ORBIT_PITCH_MAX", rig, re.M) is not None)
    apply_body = func_body(rig, "_apply_orbit")
    check("rig.apply_orbit_clamps",
          "clampf(" in apply_body and "ORBIT_PITCH_MIN" in apply_body and "ORBIT_PITCH_MAX" in apply_body,
          "no clamp in _apply_orbit")

    # --- cycle_view resets orbit (preset overrides manual) ---
    cv = func_body(rig, "cycle_view")
    check("rig.cycle_view_resets_yaw", "orbit_yaw = 0.0" in cv)
    check("rig.cycle_view_resets_pitch", "orbit_pitch = 0.0" in cv)
    check("rig.cycle_view_keeps_mode", "view_mode = (view_mode + 1) % 4" in cv)

    # --- preset path uses orbit ---
    vo = func_body(rig, "_view_offset")
    check("rig.view_offset_uses_orbit", "_apply_orbit(" in vo)

    # --- no auto-recenter: _process must not touch orbit angles ---
    proc = func_body(rig, "_process")
    check("rig.no_auto_recenter", "orbit_yaw" not in proc and "orbit_pitch" not in proc)

    # --- circle gate (2026-12-25): joystick owns only its 1.5x disc-radius
    # grab circle; every point outside that circle may start an orbit;
    # first finger wins ---
    ocs = func_body(rig, "orbit_can_start")
    check("rig.circle_gate",
          "distance_to(joy_center) > grab_radius" in ocs,
          "orbit_can_start must exclude only the joystick grab circle")
    check("rig.orbit_takes_circle", "joy_center: Vector2" in rig and "grab_radius: float" in rig)
    check("rig.first_finger_wins", "_orbit_touch == -1" in ocs)
    # joystick grab itself is circle-only (no quadrant zone)
    check("joy.circle_only_grab",
          "func can_activate" in joy and "distance_to(_center) <= GRAB_RADIUS" in joy
          and "zone.has_point" not in joy,
          "can_activate must be the 1.5x disc-radius circle only")

    # --- R1 fixes: true 3D radius in _apply_orbit (D1) ---
    check("rig.apply_orbit_true_radius",
          "radius := " in apply_body and "hd := radius * cos(pitch)" in apply_body
          and "radius * sin(pitch)" in apply_body,
          "_apply_orbit must rebuild with the true 3D radius, not horiz.length()")

    # --- R1 fixes: force_release + pause/cycle recovery (D2) ---
    fr = func_body(rig, "force_release")
    check("rig.force_release_exists", "func force_release(" in rig)
    check("rig.force_release_clears", "_orbit_touch = -1" in fr)
    check("rig.cycle_view_clears_touch", "_orbit_touch = -1" in cv)

    # --- HUD: pause must force-release the orbit finger ---
    tp = func_body(hud, "toggle_pause")
    check("hud.pause_releases_orbit", "force_release()" in tp and tp.count("force_release()") >= 2,
          "toggle_pause must force-release both joystick and camera orbit")

    # --- HUD routing ---
    check("hud.unhandled_input", "func _unhandled_input(" in hud)
    ui = func_body(hud, "_unhandled_input")
    check("hud.orbit_press_routed", "orbit_press(" in ui)
    check("hud.orbit_drag_routed", "orbit_drag(drag.relative.x, drag.relative.y)" in ui)
    check("hud.orbit_release_routed", "orbit_release()" in ui)
    check("hud.orbit_passes_circle", "orbit_can_start(touch.position, joy_global, Joystick.GRAB_RADIUS)" in ui,
          "HUD must pass the joystick grab circle (global center + GRAB_RADIUS) to orbit_can_start")
    # joystick-first: can_activate/press_at appear before orbit routing
    check("hud.joystick_first",
          ui.find("_joy.can_activate(") != -1 and ui.find("orbit_can_start(") != -1
          and ui.find("_joy.can_activate(") < ui.find("orbit_can_start("))
    check("hud.joystick_press_first",
          ui.find("_joy.press_at(") != -1 and ui.find("orbit_press(") != -1
          and ui.find("_joy.press_at(") < ui.find("orbit_press("))
    # button path preserved
    cam_pressed = func_body(hud, "_on_cam_pressed")
    check("hud.cam_button_preserved", "cycle_view()" in cam_pressed)

    # --- joystick rect = proportional bottom-left quadrant (2026-12-14) ---
    jb_start = hud.find("_joy = Joystick.new()")
    jb_end = hud.find("add_child(_joy)")
    jb = hud[jb_start:jb_end] if jb_start != -1 and jb_end != -1 else ""
    check("hud.joy_quadrant_anchors",
          "anchor_right = 0.5" in jb and "anchor_bottom = 1.0" in jb,
          "joystick rect must be the proportional bottom-left quadrant")
    check("hud.joy_quadrant_anchor_top",
          "anchor_top = 0.5" in jb,
          "PRESET_BOTTOM_LEFT leaves anchor_top=1.0 -> zero-height rect (disc drawn off-screen); must set anchor_top=0.5")
    check("hud.joy_no_fixed_rect", "600.0" not in jb and "-480.0" not in jb,
          "fixed 600x480 pixel rect must be gone")

    # --- Joystick: disc home re-anchors on quadrant resize. Godot 4.7 never
    # calls the resized() virtual (verified headless: only NOTIFICATION_RESIZED
    # fires), so the re-anchor must hook _notification. Home sits at the jump
    # button center height (jd/2 + 22 = 187px above bottom) so both controls
    # align (user request 2026-12-14).
    check("joy.home_reanchor_hook",
          "func _notification(" in joy and "NOTIFICATION_RESIZED" in joy,
          "Godot 4.7 never calls the resized() virtual; home re-anchor must hook _notification(NOTIFICATION_RESIZED)")
    check("joy.home_matches_jump_height",
          "size.y - 187.0" in joy,
          "disc home must sit at the jump button center height (187px above bottom) so stick and J align")

    fails = 0
    for name, ok, detail in results:
        print(("PASS" if ok else "FAIL"), name, detail)
        if not ok:
            fails += 1
    print(f"--- {len(results) - fails}/{len(results)} passed ---")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())