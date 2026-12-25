extends CharacterBody3D
## Obby player: omnidirectional camera-relative movement (joystick Vector2,
## x AND y consumed), double jump, coyote time + jump buffer, ice sliding,
## bounce pads, checkpoint respawn (grounded proximity only -- W7 lesson).
## Block character + procedural run/jump animation + squash&stretch in code;
## the Kenney glTF character at res://assets/character.glb stays as an opt-in
## fallback (run with ++gltf_char=1).
## Headless: waypoint-following bot (level.nav) for regression runs.

const SPEED := 6.0
const GRAVITY := 22.0
const JUMP_VELOCITY := 8.5
const DOUBLE_JUMP_VELOCITY := 8.0
const ACCEL := 40.0
const AIR_ACCEL := 22.0
const FRICTION := 46.0
const ICE_ACCEL := 6.0
const ICE_FRICTION := 1.2
const COYOTE_TIME := 0.12
const JUMP_BUFFER := 0.12
const BOUNCE_VELOCITY := 13.0

signal jumped
signal double_jumped
signal landed
signal fell
signal bounced
signal checkpoint_reached(pos: Vector3)
## W10 combat: HP / weapon signals for the HUD.
signal hp_changed(hp: int)
signal healed
signal weapon_changed(idx: int)
signal attacked(kind: String)

## Analog stick input from the HUD joystick: x = right, y = down (screen).
var input_dir := Vector2.ZERO
var started := false
var autopilot := false
var _coyote := 0.0
var _buffer := 0.0
var _jumps_left := 2
var _dead := false
var _last_checkpoint := Vector3.ZERO
var _on_ice := false
var _on_sand := false   # W4A: standing on sinking sand (slow + sink)
var _sink := 0.0        # W4A: sand sink accumulation (seconds); >2.4 respawns
var _squash := 0.0
var _anim_t := 0.0
var _facing := 0.0
# Headless bot state
var _nav_idx := 0
var _ap_dir := Vector3.ZERO
var _stuck_t := 0.0
var _ap_no_advance := false   # W4A: suppress waypoint advance (pillar mid-air)
# Ledge mantle (auto pull-up when touching a marked ledge)
var _mantle_target: Variant = null
var _mantle_from := Vector3.ZERO
var _mantle_t := 0.0
# W10 combat state: HP, weapons, i-frames.
const HP_MAX := 3
const IFRAME_TIME := 1.2
var hp := HP_MAX
var weapon_idx := 0
var _atk_cd := 0.0
var _iframe := 0.0
var _atk_swing := 0.0
var _blink := false
var _weapon_node: Node3D = null
const Weapons = preload("res://Weapons.gd")

@onready var level: Node3D = get_parent().get_node("LevelGen")
@onready var hud: CanvasLayer = get_parent().get_node("HUD")

const GlowFx = preload("res://fx/glow_fx.gd")

var _visual: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _dust: CPUParticles3D
var _gltf_anim: AnimationPlayer
var _gltf_mode := false


func _ready() -> void:
	add_to_group("player")
	autopilot = DisplayServer.get_name() == "headless"
	started = autopilot
	position = level.spawn_point
	_last_checkpoint = level.spawn_point
	_build_visual()
	_build_dust()
	_update_weapon_visual()
	# Idle facing = course direction (-Z). The Kenney glTF faces +Z at yaw 0,
	# so it needs PI at rest; the block model already faces -Z. Snap the yaw
	# so the first frames do not show a 180deg spin.
	_facing = PI if _gltf_mode else 0.0
	_visual.rotation.y = _facing


## VFX2: character materials are cached by colour (one instance per colour,
## shared by every box of the figure) -- matte cloth/skin with fine grain +
## rim so the block character reads as a person, not flat colour cubes.
static var _char_mat_cache := {}


static func _char_mat(col: Color) -> StandardMaterial3D:
	var k := str(col)
	if _char_mat_cache.has(k):
		return _char_mat_cache[k]
	var m := GlowFx.lit_mat(col, 0.85, 0.3, 1.4, 0.3)
	_char_mat_cache[k] = m
	return m


func _box(size: Vector3, color: Color, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _char_mat(color)
	return mi


func _build_visual() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	# VFX2: the block adventurer below is the default hero. The Kenney glTF
	# character stays as an opt-in fallback path (run with ++gltf_char=1).
	if _dbg_flag("gltf_char") and ResourceLoader.exists("res://assets/character.glb"):
		var scene: PackedScene = load("res://assets/character.glb")
		if scene != null:
			var inst := scene.instantiate()
			inst.scale = Vector3(1.4, 1.4, 1.4)
			_visual.add_child(inst)
			_gltf_anim = _find_anim_player(inst)
			_gltf_mode = true
			_decorate_char(inst)
			_visual.position = Vector3(0, -0.8, 0)
			return
	_visual.position = Vector3(0, -0.7, 0)
	# VFX2: richer block adventurer -- muted explorer palette (jacket /
	# backpack / belt / gloves / face) instead of the old flat blue shirt.
	# Colours are pre-darkened: the warm torch-lit shell brightens everything.
	var skin := Color(0.62, 0.45, 0.32)
	var jacket := Color(0.17, 0.21, 0.14)      # dark olive field jacket
	var jacket_dark := Color(0.12, 0.15, 0.10)
	var pants := Color(0.13, 0.12, 0.15)       # charcoal trousers
	var hair := Color(0.13, 0.085, 0.05)
	var shoe := Color(0.08, 0.07, 0.06)
	var pack := Color(0.26, 0.17, 0.10)        # leather backpack
	var strap := Color(0.11, 0.08, 0.055)
	var glove := Color(0.17, 0.12, 0.08)
	var belt := Color(0.09, 0.07, 0.05)
	var buckle := Color(0.55, 0.44, 0.20)
	var eye := Color(0.06, 0.06, 0.09)
	# Legs (pivot at hip y=0.5)
	_leg_l = Node3D.new(); _leg_l.position = Vector3(-0.14, 0.5, 0); _visual.add_child(_leg_l)
	_leg_l.add_child(_box(Vector3(0.22, 0.5, 0.24), pants, Vector3(0, -0.25, 0)))
	_leg_l.add_child(_box(Vector3(0.24, 0.12, 0.30), shoe, Vector3(0, -0.46, -0.03)))
	_leg_r = Node3D.new(); _leg_r.position = Vector3(0.14, 0.5, 0); _visual.add_child(_leg_r)
	_leg_r.add_child(_box(Vector3(0.22, 0.5, 0.24), pants, Vector3(0, -0.25, 0)))
	_leg_r.add_child(_box(Vector3(0.24, 0.12, 0.30), shoe, Vector3(0, -0.46, -0.03)))
	# Torso: jacket + belt + collar + backpack (faces -Z)
	_visual.add_child(_box(Vector3(0.56, 0.60, 0.32), jacket, Vector3(0, 0.80, 0)))
	_visual.add_child(_box(Vector3(0.58, 0.09, 0.34), belt, Vector3(0, 0.545, 0)))
	_visual.add_child(_box(Vector3(0.10, 0.07, 0.03), buckle, Vector3(0, 0.545, -0.175)))
	_visual.add_child(_box(Vector3(0.58, 0.09, 0.34), jacket_dark, Vector3(0, 1.075, 0)))
	_visual.add_child(_box(Vector3(0.40, 0.44, 0.16), pack, Vector3(0, 0.84, 0.23)))
	_visual.add_child(_box(Vector3(0.40, 0.10, 0.17), strap, Vector3(0, 0.98, 0.23)))
	_visual.add_child(_box(Vector3(0.07, 0.50, 0.03), strap, Vector3(-0.17, 0.86, -0.165)))
	_visual.add_child(_box(Vector3(0.07, 0.50, 0.03), strap, Vector3(0.17, 0.86, -0.165)))
	# Arms (pivot at shoulder y=1.05): sleeve + glove hand
	_arm_l = Node3D.new(); _arm_l.position = Vector3(-0.37, 1.05, 0); _visual.add_child(_arm_l)
	_arm_l.add_child(_box(Vector3(0.18, 0.50, 0.20), jacket, Vector3(0, -0.25, 0)))
	_arm_l.add_child(_box(Vector3(0.18, 0.12, 0.20), glove, Vector3(0, -0.52, 0)))
	_arm_r = Node3D.new(); _arm_r.position = Vector3(0.37, 1.05, 0); _visual.add_child(_arm_r)
	_arm_r.add_child(_box(Vector3(0.18, 0.50, 0.20), jacket, Vector3(0, -0.25, 0)))
	_arm_r.add_child(_box(Vector3(0.18, 0.12, 0.20), glove, Vector3(0, -0.52, 0)))
	# Head + hair + face (faces -Z)
	_visual.add_child(_box(Vector3(0.46, 0.46, 0.46), skin, Vector3(0, 1.33, 0)))
	_visual.add_child(_box(Vector3(0.48, 0.14, 0.48), hair, Vector3(0, 1.52, 0)))
	_visual.add_child(_box(Vector3(0.48, 0.10, 0.10), hair, Vector3(0, 1.44, 0.20)))
	_visual.add_child(_box(Vector3(0.06, 0.30, 0.48), hair, Vector3(-0.235, 1.36, 0)))
	_visual.add_child(_box(Vector3(0.06, 0.30, 0.48), hair, Vector3(0.235, 1.36, 0)))
	_visual.add_child(_box(Vector3(0.09, 0.09, 0.02), eye, Vector3(-0.10, 1.36, -0.235)))
	_visual.add_child(_box(Vector3(0.09, 0.09, 0.02), eye, Vector3(0.10, 1.36, -0.235)))
	_visual.add_child(_box(Vector3(0.11, 0.035, 0.02), hair, Vector3(-0.10, 1.445, -0.235)))
	_visual.add_child(_box(Vector3(0.11, 0.035, 0.02), hair, Vector3(0.10, 1.445, -0.235)))
	# Soft contact shadow at the feet (grounding cue; shared cached mesh/mat).
	var blob := GlowFx.blob_shadow_3d(1.15, 0.4)
	blob.position = Vector3(0, -0.68, 0)
	_visual.add_child(blob)


func _find_anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var r := _find_anim_player(c)
		if r != null:
			return r
	return null


## VFX: give every character surface the shared grain/bump detail + rim
## lighting (materials are duplicated per surface, shared by the instance).
func _decorate_char(n: Node) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			for i in range(mi.mesh.get_surface_count()):
				var m = mi.mesh.surface_get_material(i)
				if m is StandardMaterial3D:
					var d := (m as StandardMaterial3D).duplicate() as StandardMaterial3D
					GlowFx.decorate(d, 1.6, 0.0, 0.25)
					mi.set_surface_override_material(i, d)
	for c in n.get_children():
		_decorate_char(c)


func _build_dust() -> void:
	_dust = CPUParticles3D.new()
	_dust.position = Vector3(0, -0.65, 0)
	_dust.emitting = false
	_dust.one_shot = true
	_dust.amount = 14
	_dust.lifetime = 0.45
	_dust.explosiveness = 1.0
	_dust.direction = Vector3(0, 1, 0)
	_dust.spread = 180.0
	_dust.initial_velocity_min = 1.2
	_dust.initial_velocity_max = 2.6
	_dust.gravity = Vector3(0, -3, 0)
	_dust.scale_amount_min = 0.08
	_dust.scale_amount_max = 0.16
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 0.12, 0.12)
	_dust.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.45, 0.30)
	_dust.material_override = mat
	add_child(_dust)


func _physics_process(delta: float) -> void:
	if _dead or not started:
		return
	# W10 combat timers tick even mid-mantle.
	_atk_cd = maxf(0.0, _atk_cd - delta)
	_iframe = maxf(0.0, _iframe - delta)
	_atk_swing = maxf(0.0, _atk_swing - delta)
	if _mantle_target != null:
		_mantle_t += delta
		var k := clampf(_mantle_t / 0.28, 0.0, 1.0)
		position = (_mantle_from as Vector3).lerp(_mantle_target, k)
		velocity = Vector3.ZERO
		if k >= 1.0:
			_mantle_target = null
			_jumps_left = 2
			_coyote = COYOTE_TIME
			_buffer = 0.0
		return
	var was_on_floor := is_on_floor()
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
		_coyote -= delta
	else:
		_coyote = COYOTE_TIME
		_jumps_left = 2
	_buffer -= delta
	if Input.is_action_just_pressed("jump"):
		_buffer = JUMP_BUFFER
	if autopilot:
		_autopilot_think(delta)
	# Jump: ground (coyote) first, then one air jump (double jump).
	if _buffer > 0.0:
		if _coyote > 0.0:
			velocity.y = JUMP_VELOCITY
			_buffer = 0.0
			_coyote = 0.0
			_jumps_left = 1
			_squash = -0.25
			jumped.emit()
		elif _jumps_left > 0:
			velocity.y = DOUBLE_JUMP_VELOCITY
			_buffer = 0.0
			_jumps_left = 0
			_squash = -0.25
			double_jumped.emit()
	# Wish direction: camera-relative from the full joystick Vector2.
	var wish := Vector3.ZERO
	if autopilot:
		wish = _ap_dir
	else:
		var d2 := input_dir
		if Input.is_action_pressed("move_left"):
			d2.x -= 1.0
		if Input.is_action_pressed("move_right"):
			d2.x += 1.0
		if Input.is_action_pressed("move_forward"):
			d2.y -= 1.0
		if Input.is_action_pressed("move_back"):
			d2.y += 1.0
		d2 = Vector2(clampf(d2.x, -1.0, 1.0), clampf(d2.y, -1.0, 1.0))
		if d2.length() > 1.0:
			d2 = d2.normalized()
		var cam := get_viewport().get_camera_3d()
		if cam != null and d2.length() > 0.01:
			var fwd := global_position - cam.global_position
			fwd.y = 0.0
			if fwd.length() > 0.01:
				fwd = fwd.normalized()
				var right := fwd.cross(Vector3.UP)
				wish = right * d2.x + fwd * (-d2.y)
	# Acceleration / friction (ice = low grip both ways).
	var accel := ACCEL
	var fric := FRICTION
	if not is_on_floor():
		accel = AIR_ACCEL
		fric = 2.0
	elif _on_ice:
		accel = ICE_ACCEL
		fric = ICE_FRICTION
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	if wish.length() > 0.01:
		# W4A: sinking sand slows the player (keep moving!).
		var spd := SPEED * (0.55 if _on_sand else 1.0)
		hv = hv.move_toward(wish * spd, accel * delta)
	else:
		hv = hv.move_toward(Vector3.ZERO, fric * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	move_and_slide()
	# Floor material + bounce pads.
	_on_ice = false
	_on_sand = false
	if is_on_floor():
		var fc := get_last_slide_collision()
		if fc != null and fc.get_collider() != null:
			var body := fc.get_collider()
			if body.is_in_group("ice"):
				_on_ice = true
			if body.is_in_group("sand"):
				_on_sand = true
			if not was_on_floor and body.is_in_group("bounce"):
				velocity.y = BOUNCE_VELOCITY
				_jumps_left = 1
				_squash = -0.35
				bounced.emit()
	# W4A: sinking sand -- linger too long and you go under.
	if _on_sand and is_on_floor():
		_sink += delta
		if _sink > 2.4:
			respawn()
	else:
		_sink = maxf(0.0, _sink - delta * 1.5)
	if is_on_floor() and not was_on_floor:
		_squash = 0.35
		if _dust:
			_dust.restart()
		if velocity.y <= 0.0:
			landed.emit()
	# Checkpoint: only while grounded, only ones actually reached.
	if is_on_floor():
		var cp = level.checkpoint_at(position)
		if cp != null and cp != _last_checkpoint:
			_last_checkpoint = cp
			checkpoint_reached.emit(cp)
	if position.y < level.kill_y:
		respawn()


func _autopilot_think(delta: float) -> void:
	var target: Vector3 = level.goal_pos
	# W8 multi-route: skip nav waypoints owned by other routes (route -1 =
	# shared prefix / untagged entries are always followed).
	var want_route: int = Game.bot_route
	if want_route >= 0:
		while _nav_idx < level.nav.size():
			var nr: int = int((level.nav[_nav_idx] as Dictionary).get("route", -1))
			if nr < 0 or nr == want_route:
				break
			_nav_idx += 1
	var have_nav: bool = _nav_idx < level.nav.size()
	_ap_no_advance = false
	if have_nav:
		var n: Dictionary = level.nav[_nav_idx]
		target = n["pos"]
		if n["kind"] == "mover" and n["ref"] != null:
			target = (n["ref"] as Node3D).global_position + Vector3(0, 0.6, 0)
		if n["kind"] == "vanish" and is_on_floor():
			# Wait at the edge until the block is solid with time to spare.
			if not level.vanish_solid(n["ref"]) or level.vanish_remaining(n["ref"]) < 1.0:
				_ap_dir = Vector3.ZERO
				return
		if n["kind"] == "blade" and is_on_floor():
			# Wait at the near edge until the blade sweeps away from center.
			if not level.blade_safe(n["ref"]):
				_ap_dir = Vector3.ZERO
				return
		if n["kind"] == "scythe" and is_on_floor():
			# Wait before the sweep pad until the pendulum is at an extreme
			# and moving away (center stays clear for the crossing).
			if _dbg_flag("scythe_debug") and Engine.get_physics_frames() % 15 == 0:
				var s: Dictionary = n["ref"]
				var phi: float = TAU * float(level.time) / float(s["period"]) + float(s["phase"])
				var ang: float = float(s["amp"]) * sin(phi)
				var piv: Node3D = s["pivot"]
				var nxt_p = level.nav[_nav_idx + 1]["pos"] if _nav_idx + 1 < level.nav.size() else Vector3.ZERO
				print("SCYTHE nav=%d pos=%s safe=%s ang=%.2f bladx=%.2f waitpt=%s piv=%s nxt=%s" % [
					_nav_idx, position, level.scythe_safe(s), ang, 2.45 * sin(ang),
					n["pos"], piv.global_position if piv != null else Vector3.ZERO, nxt_p])
			if not level.scythe_safe(n["ref"]):
				_ap_dir = Vector3.ZERO
				return
		if n["kind"] == "gas" and is_on_floor():
			# Wait before the vent until the gas is off with margin to cross.
			if not level.gas_safe(n["ref"]):
				_ap_dir = Vector3.ZERO
				return
		if n["kind"] == "flood" and is_on_floor():
			# Wait before the pad until the water is low and receding.
			if not level.flood_safe(n["ref"]):
				_ap_dir = Vector3.ZERO
				return
		if n["kind"] == "pillar":
			# Stone pillar elevator: always track the platform; board when its
			# top is below the feet and descending, ride up, step off near top.
			var pb: Node3D = n["ref"]["body"]
			var ptop: float = level.pillar_top(n["ref"])
			target = pb.global_position + Vector3(0, 0.6, 0)
			if _pillar_dbg() and Engine.get_physics_frames() % 30 == 0:
				print("PILLAR nav=%d pos=%s ptop=%.2f floor=%s" % [_nav_idx, position, ptop, is_on_floor()])
			if is_on_floor():
				var feet := position.y - 0.7
				var on_plat := _ray_hits_body(pb)
				# Next GROUND waypoint: skip checkpoint markers (cp:true sits at
				# pad_top+1.5, which would overestimate next_ground by 0.9 and
				# make the ride gate unreachable). The main nav sits at pad_top+0.6.
				var nxt: Dictionary = {}
				for k in range(_nav_idx + 1, level.nav.size()):
					var cand: Dictionary = level.nav[k]
					if not cand.get("cp", false):
						nxt = cand
						break
				var next_ground: float = float(nxt.get("pos", position).y) - 0.6 if not nxt.is_empty() else ptop
				if _pillar_dbg() and Engine.get_physics_frames() % 30 == 0:
					print("PILLAR2 on_plat=%s boardable=%s feet=%.2f next_g=%.2f" % [on_plat, level.pillar_boardable(n["ref"], feet), feet, next_ground])
				if on_plat:
					if ptop < next_ground - 0.15:
						_ap_dir = Vector3.ZERO   # ride up
						return
					# Near the top: fall through (advance + walk off onto ledge).
				else:
					if not level.pillar_boardable(n["ref"], feet):
						_ap_dir = Vector3.ZERO   # wait at the near edge
						return
			else:
				_ap_no_advance = true   # falling toward the platform: don't skip ahead
	var to := target - position
	var flat := Vector3(to.x, 0.0, to.z)
	if flat.length() < 1.3 and absf(to.y) < 2.5 and not _ap_no_advance:
		if have_nav:
			_nav_idx += 1
			_stuck_t = 0.0
			return
	_ap_dir = flat.normalized() if flat.length() > 0.05 else Vector3.ZERO
	var sp := get_world_3d().direct_space_state
	if is_on_floor():
		var from := position + _ap_dir * 1.0 + Vector3(0, -0.4, 0)
		var hit := sp.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -2.5, 0)))
		var need_up := target.y > position.y + 0.8 and flat.length() < 4.0
		if hit.is_empty() or need_up:
			_buffer = JUMP_BUFFER
	elif velocity.y < -2.0 and _jumps_left > 0:
		# Double jump only when neither below nor the predicted landing spot
		# (0.35s ahead) has floor -- small gaps stay single-jump so the bot
		# lands early on the pad instead of flying over it.
		var hit := sp.intersect_ray(PhysicsRayQueryParameters3D.create(position, position + Vector3(0, -3.5, 0)))
		var ahead := position + Vector3(velocity.x, 0.0, velocity.z) * 0.35
		var hit_ahead := sp.intersect_ray(PhysicsRayQueryParameters3D.create(ahead, ahead + Vector3(0, -3.5, 0)))
		if hit.is_empty() and hit_ahead.is_empty():
			_buffer = JUMP_BUFFER
	# Stuck recovery (spinner pushes, mover drift): hop after 2s of no motion.
	var hspeed := Vector2(velocity.x, velocity.z).length()
	if _ap_dir.length() > 0.1 and hspeed < 0.5:
		_stuck_t += delta
	else:
		_stuck_t = 0.0
	if _stuck_t > 2.0:
		_buffer = JUMP_BUFFER
		_stuck_t = 0.0


## W4A: true when the bot is standing on the given body (pillar platform).
func _ray_hits_body(body: Node) -> bool:
	var sp := get_world_3d().direct_space_state
	var from := position + Vector3(0, -0.2, 0)
	var hit := sp.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -1.6, 0)))
	return not hit.is_empty() and hit.get("collider") == body


## W4A debug: true when run with ++pillar_debug=1.
func _pillar_dbg() -> bool:
	return _dbg_flag("pillar_debug")


## W4A debug: true when run with ++<flag> (any user arg starting with flag).
func _dbg_flag(flag: String) -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(flag):
			return true
	return false


func _process(delta: float) -> void:
	if _visual == null:
		return
	_anim_t += delta
	var active := started and not _dead
	var hspeed := Vector2(velocity.x, velocity.z).length()
	if hspeed > 0.5:
		# Block character faces -Z; the Kenney glTF character faces +Z.
		_facing = atan2(velocity.x, velocity.z) + (0.0 if _gltf_mode else PI)
	_visual.rotation.y = lerp_angle(_visual.rotation.y, _facing, 0.2)
	if _gltf_mode:
		if _gltf_anim != null:
			var want := "idle"
			if not is_on_floor():
				want = "jump"
			elif hspeed > 0.5 and active:
				want = "walk"
			if _gltf_anim.has_animation(want) and _gltf_anim.current_animation != want:
				_gltf_anim.play(want)
		if not is_on_floor():
			_visual.rotation.x = -0.12
		else:
			_visual.rotation.x = 0.0
	else:
		if is_on_floor() and active and hspeed > 0.5:
			var swing := sin(_anim_t * 13.0) * 0.75
			_leg_l.rotation.x = swing
			_leg_r.rotation.x = -swing
			_arm_l.rotation.x = -swing * 0.8
			_arm_r.rotation.x = swing * 0.8
		elif not is_on_floor():
			_leg_l.rotation.x = 0.5
			_leg_r.rotation.x = -0.3
			_arm_l.rotation.x = -0.9
			_arm_r.rotation.x = -0.9
		else:
			_leg_l.rotation.x = 0.0
			_leg_r.rotation.x = 0.0
			_arm_l.rotation.x = 0.0
			_arm_r.rotation.x = 0.0
	# W10: attack swing override + i-frame blink.
	if _atk_swing > 0.0 and _arm_r != null:
		_arm_r.rotation.x = -1.9
	if _iframe > 0.0:
		_visual.visible = fmod(_anim_t, 0.16) < 0.09
	elif not _visual.visible:
		_visual.visible = true
	# Squash & stretch spring back to rest.
	if absf(_squash) > 0.001:
		_squash = move_toward(_squash, 0.0, delta * 5.0)
		_visual.scale = Vector3(1.0 + _squash * 0.5, 1.0 - _squash, 1.0 + _squash * 0.5)
	else:
		_visual.scale = Vector3.ONE
	# W4A: sinking sand -- the character sinks into the sand as _sink grows.
	_visual.position.y = (-0.8 if _gltf_mode else -0.7) - minf(_sink * 0.13, 0.4)


## W10: forward vector of the block character (faces -Z at yaw 0). Used by
## the camera HEAD mode and weapon aim.
func head_forward() -> Vector3:
	return Vector3(-sin(_facing), 0.0, -cos(_facing))


## W10: take damage. Headless runs are immune (bot regression tests);
## i-frames prevent grind damage. HP 0 -> full heal + checkpoint respawn.
func hurt(n: int, from: Vector3 = Vector3.ZERO) -> void:
	if Game.headless or _iframe > 0.0 or _dead or not started:
		return
	hp -= n
	_iframe = IFRAME_TIME
	hp_changed.emit(hp)
	hud.flash_red()
	var cam := get_parent().get_node_or_null("CameraRig")
	if cam != null and cam.has_method("add_trauma"):
		cam.add_trauma(0.45)
	# Knockback away from the hit source.
	if from != Vector3.ZERO:
		var away := position - from
		away.y = 0.0
		if away.length() > 0.1:
			velocity += away.normalized() * 5.0
			velocity.y = maxf(velocity.y, 3.0)
	if hp <= 0:
		hp = HP_MAX
		hp_changed.emit(hp)
		respawn()


## W10: heal up to HP_MAX. Returns true when the heal actually applied
## (health packs stay on the ground at full HP).
func heal(n: int) -> bool:
	if hp >= HP_MAX:
		return false
	hp = mini(HP_MAX, hp + n)
	hp_changed.emit(hp)
	healed.emit()
	return true


## W10: cycle knife -> gun -> cannon.
func cycle_weapon() -> void:
	weapon_idx = (weapon_idx + 1) % Weapons.WEAPONS.size()
	weapon_changed.emit(weapon_idx)
	_update_weapon_visual()


## W10: attack with the current weapon. Aim assist snaps to the nearest
## enemy inside a forward cone so touch play stays fair.
func attack() -> void:
	if _atk_cd > 0.0 or _dead or not started:
		return
	var w: Dictionary = Weapons.WEAPONS[weapon_idx]
	_atk_cd = float(w["cd"])
	_atk_swing = 0.22
	attacked.emit(String(w["id"]))
	var dir := _aim_dir()
	var muzzle := global_position + Vector3(0, 1.05, 0) + dir * 0.55
	if bool(w.get("melee", false)):
		# Instant arc: every enemy in range and inside the forward cone.
		var enemies: Array = level.enemies if level != null else []
		for e in enemies:
			if not is_instance_valid(e):
				continue
			var to: Vector3 = e.global_position - global_position
			to.y = 0.0
			var d := to.length()
			if d < float(w["range"]) + float(e.get("scale_f")) and d > 0.05:
				if to.normalized().dot(dir) > 0.25:
					e.hurt(int(w["dmg"]), global_position)
	else:
		Weapons.fire(level, muzzle, dir, w)


## W10: aim direction with enemy snap (16 m, ~75 deg cone).
func _aim_dir() -> Vector3:
	var fwd := head_forward()
	var best: Node3D = null
	var best_dot := 0.3
	if level != null:
		var enemies: Array = level.enemies
		for e in enemies:
			if not is_instance_valid(e):
				continue
			var to: Vector3 = e.global_position - global_position
			to.y = 0.0
			var d := to.length()
			if d < 16.0 and d > 0.5:
				var dot := to.normalized().dot(fwd)
				if dot > best_dot:
					best_dot = dot
					best = e
	if best != null:
		var to2: Vector3 = best.global_position - global_position
		to2.y = 0.0
		if to2.length() > 0.05:
			return to2.normalized()
	return fwd


## W10: held weapon in the right hand (shared unit-box meshes).
func _update_weapon_visual() -> void:
	if _weapon_node != null and is_instance_valid(_weapon_node):
		_weapon_node.queue_free()
	_weapon_node = null
	if _gltf_mode or _arm_r == null:
		return
	var w: Dictionary = Weapons.WEAPONS[weapon_idx]
	var node := Node3D.new()
	node.position = Vector3(0, -0.52, -0.05)
	_arm_r.add_child(node)
	_weapon_node = node
	var steel := Color(0.62, 0.64, 0.68)
	var dark := Color(0.16, 0.16, 0.18)
	match String(w["id"]):
		"knife":
			_wbox(node, Vector3(0.05, 0.46, 0.10), steel, Vector3(0, 0.18, 0))
			_wbox(node, Vector3(0.06, 0.14, 0.07), Color(0.3, 0.2, 0.12), Vector3(0, -0.10, 0))
		"gun":
			_wbox(node, Vector3(0.09, 0.14, 0.38), dark, Vector3(0, 0.05, -0.10))
			_wbox(node, Vector3(0.07, 0.16, 0.09), dark, Vector3(0, -0.08, 0.02))
		"cannon":
			_wbox(node, Vector3(0.16, 0.16, 0.46), dark, Vector3(0, 0.06, -0.12))
			_wbox(node, Vector3(0.18, 0.18, 0.08), Color(0.6, 0.2, 0.1), Vector3(0, 0.06, -0.36))


static var _wbox_mesh: BoxMesh = null


func _wbox(parent: Node3D, size: Vector3, col: Color, pos: Vector3) -> void:
	if _wbox_mesh == null:
		_wbox_mesh = BoxMesh.new()
		_wbox_mesh.size = Vector3.ONE
	var mi := MeshInstance3D.new()
	mi.mesh = _wbox_mesh
	mi.scale = size
	mi.position = pos
	mi.material_override = _char_mat(col)
	parent.add_child(mi)


func respawn() -> void:
	if _dbg_flag("fall_debug"):
		print("FALL pos=%s nav=%d cp=%s" % [position, _nav_idx, _last_checkpoint])
	position = _last_checkpoint
	velocity = Vector3.ZERO
	_jumps_left = 2
	_mantle_target = null
	_sink = 0.0
	_on_sand = false
	# W10: brief mercy i-frames after a respawn.
	_iframe = 1.2
	_atk_cd = 0.0
	if autopilot:
		# Resume from the nav waypoint nearest the checkpoint we fell back to.
		var best := 0
		var best_d := 1e20
		for i in range(level.nav.size()):
			var d: float = level.nav[i]["pos"].distance_to(_last_checkpoint)
			if d < best_d:
				best_d = d
				best = i
		_nav_idx = best
	fell.emit()
	hud.add_fall()


func die() -> void:
	_dead = true
	velocity = Vector3.ZERO


## Auto-mantle: smoothly pull up onto a ledge top (called by LevelGen zones).
func start_mantle(top: Vector3) -> void:
	if _mantle_target != null or _dead:
		return
	_mantle_from = position
	_mantle_target = top
	_mantle_t = 0.0
	_buffer = 0.0
	velocity = Vector3.ZERO


func win() -> void:
	_dead = true
	velocity = Vector3.ZERO
