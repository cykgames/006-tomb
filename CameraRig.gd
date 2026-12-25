extends Camera3D
## Fixed 3/4 view: diagonal offset, orientation never rotates (classic obby
## feel). Smooth follow + trauma shake. Player maps the joystick relative to
## this camera, so the fixed yaw keeps controls stable.

var target: Node3D
var trauma := 0.0
var _look := Vector3.ZERO
var _initialized := false

const OFFSET := Vector3(2.4, 8.0, 1.3)
const LOOK_AHEAD := Vector3(0, 0.5, -1.03)
const FOLLOW_K := 5.0

## View modes (user request 2026-11-19): 0 = legacy overhead rig, 1..3 = low
## chase cam at exactly 30deg pitch, placed at the player's 6 / 5 / 7 o'clock
## (directly behind / behind-right / behind-left). Static so the choice
## survives scene reloads. Default (user request 2026-11-20): start at 6H
## (mode 1, directly behind, 30deg pitch) on device; headless harnesses keep
## mode 0 so test framing stays bit-identical. Static init runs once per
## process before any _ready(), so HUD chip and rig agree on the initial mode.
static var view_mode := _default_view_mode()


static func _default_view_mode() -> int:
	return 0 if DisplayServer.get_name() == "headless" else 1

const CHASE_PITCH_DEG := 30.0
const CHASE_DIST := 6.0      # horizontal distance from the player
const CHASE_LOOK_H := 0.9    # aim at chest/head height
# Clock angles clockwise from 12 o'clock; the player faces -Z (12 o'clock).
const CHASE_CLOCK_DEG := [180.0, 150.0, 210.0]  # modes 1,2,3 = 6,5,7

## W10 mode 4 "HEAD": perched behind the skull, looking down 15 deg -- the
## over-the-shoulder chase view. Auto-engaged while an enemy hunts nearby
## (see _process), manual via the view cycle button.
const HEAD_MODE := 4
const HEAD_BACK := 3.0       # behind the player
const HEAD_UP := 2.7         # above the player's feet
const HEAD_LOOK_AHEAD := 4.0 # look point distance in front
const HEAD_LOOK_H := 0.9     # look point height (=> ~15 deg down-pitch)
const HEAD_CHASE_R := 16.0   # enemy within this range triggers auto-switch
const HEAD_RELEASE_S := 2.5  # seconds enemy-free before auto-release
var _auto_saved_mode := 1
var _chase_timer := 0.0

## Manual orbit drag (user request 2026-12-12, quadrant revision 2026-12-14):
## a finger anywhere OUTSIDE the bottom-left joystick quadrant orbits the
## camera around the player. Horizontal drag = yaw (the camera turns exactly
## as far as the finger drags), vertical drag = pitch. Angles persist after
## release -- no auto-recenter. cycle_view() resets them (a preset view
## overriding manual angles is expected). HUD routes touches here; joystick-
## quadrant presses never reach the orbit (HUD grabs the stick first), and
## the first finger landing outside the quadrant owns the orbit.
const ORBIT_YAW_SENS := 0.28     # deg of yaw per px of horizontal drag
const ORBIT_PITCH_SENS := 0.20   # deg of pitch per px of vertical drag
const ORBIT_PITCH_MIN := 10.0    # final pitch floor: never dip under the ground
const ORBIT_PITCH_MAX := 80.0    # final pitch ceiling: never flip over the top
var orbit_yaw := 0.0             # manual yaw offset (deg), persists after release
var orbit_pitch := 0.0           # manual pitch offset (deg), persists after release
var _orbit_touch := -1           # touch index driving the orbit; -1 = none


func orbit_touch_index() -> int:
	return _orbit_touch


## True if a press at screen point p may start an orbit: anywhere except the
## bottom-left joystick quadrant (the stick owns 1/4 of the screen), and no
## finger already owns the orbit (first finger wins).
func orbit_can_start(p: Vector2, viewport_w: float, viewport_h: float) -> bool:
	var in_joy_quadrant := p.x < viewport_w * 0.5 and p.y > viewport_h * 0.5
	return _orbit_touch == -1 and not in_joy_quadrant


func orbit_press(index: int) -> void:
	_orbit_touch = index


func orbit_release() -> void:
	_orbit_touch = -1


## Force-release any orbit finger (called on pause, like Joystick.force_release).
func force_release() -> void:
	_orbit_touch = -1


## One drag step. dy > 0 (finger down) lowers the camera toward the horizon;
## the final pitch is clamped in _apply_orbit so the camera can never clip
## the ground or flip over the top.
func orbit_drag(dx: float, dy: float) -> void:
	orbit_yaw += dx * ORBIT_YAW_SENS
	orbit_pitch = clampf(orbit_pitch - dy * ORBIT_PITCH_SENS, -ORBIT_PITCH_MAX, ORBIT_PITCH_MAX)


## Re-express a preset offset in spherical coords around the look point, add
## the manual orbit offsets, clamp pitch, rebuild the offset vector. With no
## manual input this is the identity, so preset framing stays bit-identical.
func _apply_orbit(base: Vector3) -> Vector3:
	if orbit_yaw == 0.0 and orbit_pitch == 0.0:
		return base
	var look_h := _view_look().y
	var rel := Vector3(base.x, base.y - look_h, base.z)
	var radius := rel.length()
	var yaw := atan2(base.x, -base.z) + deg_to_rad(orbit_yaw)
	var pitch := clampf(atan2(rel.y, Vector2(base.x, base.z).length()) + deg_to_rad(orbit_pitch), deg_to_rad(ORBIT_PITCH_MIN), deg_to_rad(ORBIT_PITCH_MAX))
	var hd := radius * cos(pitch)
	return Vector3(sin(yaw) * hd, look_h + radius * sin(pitch), -cos(yaw) * hd)


func cycle_view() -> void:
	view_mode = (view_mode + 1) % 5
	orbit_yaw = 0.0
	orbit_pitch = 0.0
	_orbit_touch = -1
	snap()


## W10: player facing (HEAD mode sits behind the skull).
func _head_fwd() -> Vector3:
	if target != null and target.has_method("head_forward"):
		return target.head_forward()
	return Vector3(0, 0, -1)


func _view_offset() -> Vector3:
	if view_mode == HEAD_MODE:
		var back := -_head_fwd()
		return _apply_orbit(back * HEAD_BACK + Vector3(0.0, HEAD_UP, 0.0))
	if view_mode == 0:
		return _apply_orbit(OFFSET)
	var a := deg_to_rad(CHASE_CLOCK_DEG[view_mode - 1])
	var dir := Vector3(sin(a), 0.0, -cos(a))
	var h := CHASE_LOOK_H + CHASE_DIST * tan(deg_to_rad(CHASE_PITCH_DEG))
	return _apply_orbit(dir * CHASE_DIST + Vector3(0.0, h, 0.0))


func _view_look() -> Vector3:
	if view_mode == HEAD_MODE:
		return _head_fwd() * HEAD_LOOK_AHEAD + Vector3(0.0, HEAD_LOOK_H, 0.0)
	if view_mode == 0:
		return LOOK_AHEAD
	return Vector3(0.0, CHASE_LOOK_H, 0.0)


## Low chase cams can sit inside walls/pads: ray from the look point to the
## desired camera pos and pull in front of the first hit. Mode 0 (high rig)
## is untouched so harness framing stays bit-identical.
func _occlude(desired: Vector3, tp: Vector3) -> Vector3:
	if view_mode == 0:
		return desired
	var sp := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(tp + _view_look(), desired)
	if target is CollisionObject3D:
		q.exclude = [target.get_rid()]
	var hit := sp.intersect_ray(q)
	if hit.is_empty():
		return desired
	return hit.position + hit.normal * 0.25


func _ready() -> void:
	target = get_parent().get_node("Player")
	snap()


func snap() -> void:
	if target == null:
		return
	global_position = _occlude(target.global_position + _view_offset(), target.global_position)
	_look = target.global_position + _view_look()
	look_at(_look, Vector3.UP)
	_initialized = true


func add_trauma(amount: float) -> void:
	trauma = minf(1.0, trauma + amount)


func _process(delta: float) -> void:
	if target == null or not _initialized:
		return
	var tp := target.global_position
	# W10: auto HEAD view while an enemy hunts nearby; release 2.5s after the
	# coast is clear. Headless harnesses keep their fixed framing.
	if DisplayServer.get_name() != "headless":
		var near := false
		for e in get_tree().get_nodes_in_group("enemy"):
			if is_instance_valid(e) and e.global_position.distance_to(tp) < HEAD_CHASE_R:
				near = true
				break
		if near:
			_chase_timer = 0.0
			if view_mode != HEAD_MODE:
				_auto_saved_mode = view_mode
				view_mode = HEAD_MODE
				snap()
		elif view_mode == HEAD_MODE:
			_chase_timer += delta
			if _chase_timer >= HEAD_RELEASE_S:
				view_mode = _auto_saved_mode
				_chase_timer = 0.0
				snap()
	var desired := _occlude(tp + _view_offset(), tp)
	var k := 1.0 - exp(-delta * FOLLOW_K)
	global_position = global_position.lerp(desired, k)
	_look = _look.lerp(tp + _view_look(), k)
	look_at(_look, Vector3.UP)
	trauma = maxf(0.0, trauma - delta * 2.2)
	if trauma > 0.0:
		var s := trauma * trauma * 0.22
		h_offset = randf_range(-s, s)
		v_offset = randf_range(-s, s)
	else:
		h_offset = 0.0
		v_offset = 0.0
