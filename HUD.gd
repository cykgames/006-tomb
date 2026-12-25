extends CanvasLayer
## Obby HUD: timer/coins/falls/level, anchored joystick + jump button,
## start/pause/finish panels, star rating, best record, checkpoint toast,
## red fall flash. All UI built in code (parkour-proven layout).

signal run_started

var time := 0.0
var falls := 0
var coins := 0
## W12 entertainment: coin streak (coins within STREAK_WINDOW seconds)
## and enemy KO count. Display-only: stars / saves are unchanged.
const STREAK_WINDOW := 4.0
var streak := 0
var kills := 0
var _streak_t := 0.0
var running := false
var started := false
var finished := false
var paused := false
var _is_last := false
var _coin_total := 0
var _tick := 0

var _level_label: Label
var _time_label: Label
var _coin_label: Label
var _relic_label: Label
var _fall_label: Label
var _ko_label: Label
var _streak_label: Label
var _msg_label: Label
var _star_label: Label
var _best_label: Label
var _toast_label: Label
var _center_button: Button
var _restart_button: Button
var _exit_button: Button
var _jump_button: Button
var _pause_button: Button
var _cam_button: Button
var _cam_glyph: Label
## W10 combat UI: hearts + weapon cycle + attack key.
var _hearts_label: Label
var _weapon_button: Button
var _atk_button: Button
var _atk_held := false

const CAM_MODE_NAMES := ["TOP", "6H", "5H", "7H"]
const Weapons = preload("res://Weapons.gd")
var _pause_panel: ColorRect
var _flash: ColorRect
var _joy: Joystick
var _start_banner: PanelContainer
var _vignette: TextureRect
var _progress: ProgressBar

@onready var player: CharacterBody3D = get_parent().get_node("Player")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	# W10 combat wiring: hearts + weapon glyph follow the player state.
	if player != null:
		if player.has_signal("hp_changed"):
			player.hp_changed.connect(_update_hearts)
		if player.has_signal("weapon_changed"):
			player.weapon_changed.connect(_update_weapon_glyph)
		if player.get("hp") != null:
			_update_hearts(int(player.get("hp")))
		_update_weapon_glyph(int(player.get("weapon_idx")))
	if DisplayServer.get_name() == "headless":
		start_run()
	else:
		# Single entry gate: tapping a level in the select screen loads this
		# scene and the run auto-starts after a short non-blocking banner.
		# Stick/jump input starts it even earlier (see _on_stick_pressed).
		get_tree().create_timer(1.5).timeout.connect(start_run)


func _mk_label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(1, 1, 1))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 4)
	return l


func _mk_button(text: String, size: int) -> Button:
	var b := Button.new()
	_style_button(b, text, size)
	return b


func _style_button(b: Button, text: String, fsize: int) -> void:
	b.text = text
	b.add_theme_font_size_override("font_size", fsize)
	b.add_theme_color_override("font_color", Color(1, 1, 1))
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	b.add_theme_constant_override("outline_size", 3)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.10, 0.16, 0.82)
	sb.border_color = Color(0.85, 0.92, 1.0, 0.5)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(20)
	sb.set_content_margin_all(14)
	b.add_theme_stylebox_override("normal", sb)
	var sbp := StyleBoxFlat.new()
	sbp.bg_color = Color(0.10, 0.34, 0.72, 0.95)
	sbp.border_color = Color(1, 1, 1, 0.85)
	sbp.set_border_width_all(3)
	sbp.set_corner_radius_all(20)
	sbp.set_content_margin_all(14)
	b.add_theme_stylebox_override("pressed", sbp)
	b.add_theme_stylebox_override("hover", sbp)


func _centered(ctrl: Control, top: float, bottom: float, half_w: float = 320.0) -> void:
	ctrl.set_anchors_preset(Control.PRESET_CENTER)
	ctrl.offset_left = -half_w
	ctrl.offset_right = half_w
	ctrl.offset_top = top
	ctrl.offset_bottom = bottom


## CameraRig node (null only if the scene lacks one).
func _cam_rig() -> Node:
	return get_parent().get_node_or_null("CameraRig")


## Camera view cycle button: TOP -> 6H -> 5H -> 7H (see CameraRig.view_mode).
func _on_cam_pressed() -> void:
	var rig := get_parent().get_node_or_null("CameraRig")
	if rig == null:
		return
	rig.cycle_view()
	_cam_glyph.text = CAM_MODE_NAMES[rig.view_mode]


func _build_ui() -> void:
	# W4 VISUAL: radial vignette (dark corners) — depth + focus, mirrors
	# 001/002 polish. Built first so everything renders on top of it.
	_vignette = TextureRect.new()
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	var vgrad := Gradient.new()
	vgrad.offsets = PackedFloat32Array([0.0, 1.0])
	vgrad.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0.5)])
	var vgt := GradientTexture2D.new()
	vgt.gradient = vgrad
	vgt.fill = GradientTexture2D.FILL_RADIAL
	vgt.fill_from = Vector2(0.5, 0.5)
	vgt.fill_to = Vector2(0.5, 0.0)
	vgt.width = 256
	vgt.height = 256
	_vignette.texture = vgt
	add_child(_vignette)
	var topbg := ColorRect.new()
	topbg.color = Color(0, 0, 0, 0.35)
	topbg.set_anchors_preset(Control.PRESET_TOP_WIDE)
	topbg.offset_bottom = 64.0
	topbg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(topbg)
	var bar := HBoxContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = 18.0
	bar.offset_right = -18.0
	bar.offset_top = 6.0
	bar.offset_bottom = 60.0
	bar.add_theme_constant_override("separation", 26)
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(bar)
	_level_label = _mk_label("1-1", 28)
	_time_label = _mk_label("TIME 000.0", 30)
	_coin_label = _mk_label("COIN 0/0", 30)
	_relic_label = _mk_label("RELIC 0/3", 30)
	_relic_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	_fall_label = _mk_label("FALLS 0", 30)
	_ko_label = _mk_label("KO 0", 30)
	bar.add_child(_level_label)
	bar.add_child(_time_label)
	bar.add_child(_coin_label)
	bar.add_child(_relic_label)
	bar.add_child(_fall_label)
	bar.add_child(_ko_label)
	# Pause: visible chip stays small, but the real touch target is an
	# invisible 166x166 button in the top-right corner (>=120 device px at
	# the 0.84375 portrait scale = ~50dp). Backported from 001-parkour HUD;
	# the old 76x56 bar button measured only ~23x17dp (fun-review H3).
	_pause_button = Button.new()
	_pause_button.focus_mode = Control.FOCUS_NONE
	for sn in ["normal", "hover", "pressed", "focus", "disabled"]:
		_pause_button.add_theme_stylebox_override(sn, StyleBoxEmpty.new())
	_pause_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_pause_button.offset_left = -166.0
	_pause_button.offset_top = 0.0
	_pause_button.offset_right = 0.0
	_pause_button.offset_bottom = 166.0
	_pause_button.pressed.connect(toggle_pause)
	add_child(_pause_button)
	var pause_face := Panel.new()
	pause_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pfs := StyleBoxFlat.new()
	pfs.bg_color = Color(0.07, 0.10, 0.16, 0.82)
	pfs.border_color = Color(0.85, 0.92, 1.0, 0.5)
	pfs.set_border_width_all(3)
	pfs.set_corner_radius_all(20)
	pause_face.add_theme_stylebox_override("panel", pfs)
	pause_face.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	# Bigger chip (user 2026-12-20 "can't exit a level"): 76x56 was easy to
	# miss; now 122x86 with a larger glyph. Hit area stays 166x166.
	pause_face.offset_left = -140.0
	pause_face.offset_top = 6.0
	pause_face.offset_right = -18.0
	pause_face.offset_bottom = 92.0
	_pause_button.add_child(pause_face)
	var pause_glyph := _mk_label("II", 44)
	pause_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_glyph.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pause_face.add_child(pause_glyph)
	_pause_button.button_down.connect(func() -> void: pause_face.modulate = Color(0.55, 0.85, 1.7))
	_pause_button.button_up.connect(func() -> void: pause_face.modulate = Color.WHITE)

	# Camera view cycle (user 2026-11-19): TOP -> 6H -> 5H -> 7H low chase
	# cams (30deg pitch at the player's 6/5/7 o'clock). Same invisible
	# 166x166 hit pattern as pause, stacked directly below it so the two
	# touch rects never overlap.
	_cam_button = Button.new()
	_cam_button.focus_mode = Control.FOCUS_NONE
	for sn in ["normal", "hover", "pressed", "focus", "disabled"]:
		_cam_button.add_theme_stylebox_override(sn, StyleBoxEmpty.new())
	_cam_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_cam_button.offset_left = -166.0
	_cam_button.offset_top = 166.0
	_cam_button.offset_right = 0.0
	_cam_button.offset_bottom = 332.0
	_cam_button.pressed.connect(_on_cam_pressed)
	add_child(_cam_button)
	var cam_face := Panel.new()
	cam_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cfs := StyleBoxFlat.new()
	cfs.bg_color = Color(0.07, 0.10, 0.16, 0.82)
	cfs.border_color = Color(0.85, 0.92, 1.0, 0.5)
	cfs.set_border_width_all(3)
	cfs.set_corner_radius_all(20)
	cam_face.add_theme_stylebox_override("panel", cfs)
	cam_face.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	cam_face.offset_left = -94.0
	cam_face.offset_top = 6.0
	cam_face.offset_right = -18.0
	cam_face.offset_bottom = 62.0
	_cam_button.add_child(cam_face)
	_cam_glyph = _mk_label("TOP", 24)
	_cam_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cam_glyph.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cam_glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cam_glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cam_face.add_child(_cam_glyph)
	var rig0 := get_parent().get_node_or_null("CameraRig")
	if rig0 != null:
		_cam_glyph.text = CAM_MODE_NAMES[rig0.view_mode]
	_cam_button.button_down.connect(func() -> void: cam_face.modulate = Color(0.55, 0.85, 1.7))
	_cam_button.button_up.connect(func() -> void: cam_face.modulate = Color.WHITE)

	# Anchored joystick (bottom-left quadrant): full Vector2, both axes
	# consumed by the obby player. Disc stays near home; finger tracked
	# anywhere. Quadrant rect (user request 2026-12-14): the stick owns the
	# bottom-left 1/4 of the screen at any resolution; everything else orbits.
	_joy = Joystick.new()
	_joy.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_joy.anchor_top = 0.5
	_joy.anchor_right = 0.5
	_joy.anchor_bottom = 1.0
	_joy.offset_left = 0.0
	_joy.offset_right = 0.0
	_joy.offset_top = 0.0
	_joy.offset_bottom = 0.0
	_joy.activated.connect(_on_stick_pressed)
	add_child(_joy)

	_msg_label = _mk_label("", 52)
	_msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_centered(_msg_label, -170, -100)
	add_child(_msg_label)
	_star_label = _mk_label("", 62)
	_star_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_star_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	_centered(_star_label, -85, -10)
	_star_label.visible = false
	add_child(_star_label)
	_best_label = _mk_label("", 28)
	_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_centered(_best_label, 0, 40)
	_best_label.visible = false
	add_child(_best_label)
	_center_button = _mk_button("START", 60)
	_centered(_center_button, 56, 196, 380)
	_center_button.pressed.connect(_on_center_pressed)
	# Hidden until the finish panel reuses it (NEXT LEVEL / LEVEL SELECT).
	_center_button.visible = false
	add_child(_center_button)
	_restart_button = _mk_button("RESTART", 46)
	_centered(_restart_button, 216, 336, 185)
	_restart_button.offset_left -= 195
	_restart_button.offset_right -= 195
	_restart_button.pressed.connect(_on_restart_pressed)
	_restart_button.visible = false
	add_child(_restart_button)
	_exit_button = _mk_button("LEVELS", 46)
	_centered(_exit_button, 216, 336, 185)
	_exit_button.offset_left += 195
	_exit_button.offset_right += 195
	_exit_button.pressed.connect(_on_exit_pressed)
	_exit_button.visible = false
	add_child(_exit_button)

	# Checkpoint toast (fades, never blocks input).
	_toast_label = _mk_label("", 36)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.5))
	_centered(_toast_label, -260, -210)
	_toast_label.visible = false
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_label)

	# W4 VISUAL: course-progress bar (chamber completion), mirrors 001/002.
	_progress = ProgressBar.new()
	_progress.min_value = 0.0
	_progress.max_value = 1.0
	_progress.value = 0.0
	_progress.show_percentage = false
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_progress.offset_left = 18.0
	_progress.offset_right = -18.0
	_progress.offset_top = 64.0
	_progress.offset_bottom = 70.0
	add_child(_progress)

	# W12: coin-streak readout under the progress bar (hidden below x2).
	_streak_label = _mk_label("", 30)
	_streak_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_streak_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
	_centered(_streak_label, 76, 112)
	_streak_label.visible = false
	_streak_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_streak_label)

	# Jump key: same footprint as the joystick disc, 1.5x effective radius.
	_jump_button = JumpButton.new()
	_style_button(_jump_button, "J", 96)
	var jd := Joystick.RADIUS * 2.0
	_jump_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_jump_button.offset_left = -jd - 30; _jump_button.offset_right = -30
	_jump_button.offset_top = -jd - 22; _jump_button.offset_bottom = -22
	for sn in ["normal", "pressed", "hover"]:
		var sb: StyleBoxFlat = _jump_button.get_theme_stylebox(sn)
		sb.set_corner_radius_all(int(Joystick.RADIUS))
		sb.set_border_width_all(4)
	_jump_button.button_down.connect(_on_jump_down); _jump_button.button_up.connect(_on_jump_up)
	add_child(_jump_button)

	# W10 combat keys: ATTACK (left of jump) + weapon cycle (above attack).
	_atk_button = _mk_button("ATK", 64)
	var aw := 250.0
	_atk_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_atk_button.offset_left = -jd - 30 - 24 - aw; _atk_button.offset_right = -jd - 30 - 24
	_atk_button.offset_top = -272; _atk_button.offset_bottom = -22
	for sn in ["normal", "pressed", "hover"]:
		var asb: StyleBoxFlat = _atk_button.get_theme_stylebox(sn)
		asb.set_corner_radius_all(int(aw / 2.0))
		asb.set_border_width_all(4)
	_atk_button.button_down.connect(_on_atk_down)
	_atk_button.button_up.connect(_on_atk_up)
	add_child(_atk_button)
	_weapon_button = _mk_button("K", 52)
	var ww := 140.0
	_weapon_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_weapon_button.offset_left = -jd - 30 - 24 - ww; _weapon_button.offset_right = -jd - 30 - 24
	_weapon_button.offset_top = -436; _weapon_button.offset_bottom = -296
	for sn in ["normal", "pressed", "hover"]:
		var wsb: StyleBoxFlat = _weapon_button.get_theme_stylebox(sn)
		wsb.set_corner_radius_all(int(ww / 2.0))
		wsb.set_border_width_all(4)
	_weapon_button.pressed.connect(_on_weapon_pressed)
	add_child(_weapon_button)
	# Hearts (top-left, under the info bar).
	_hearts_label = _mk_label("", 44)
	_hearts_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_hearts_label.offset_left = 18.0
	_hearts_label.offset_right = 340.0
	_hearts_label.offset_top = 72.0
	_hearts_label.offset_bottom = 126.0
	_hearts_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hearts_label)

	_flash = ColorRect.new()
	_flash.color = Color(1, 0.1, 0.1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)

	_pause_panel = ColorRect.new()
	_pause_panel.color = Color(0, 0, 0, 0.6)
	_pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Explicit ALWAYS: the pause menu must stay interactive while the tree
	# is paused (user 2026-12-20 "can't exit a level"). Children inherit.
	_pause_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_panel.visible = false
	add_child(_pause_panel)
	var pv := VBoxContainer.new()
	pv.set_anchors_preset(Control.PRESET_CENTER)
	pv.offset_left = -190; pv.offset_right = 190
	pv.offset_top = -150; pv.offset_bottom = 150
	pv.add_theme_constant_override("separation", 20)
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	_pause_panel.add_child(pv)
	var pl := _mk_label("PAUSED", 48)
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(pl)
	var resume := _mk_button("RESUME", 40)
	resume.pressed.connect(toggle_pause)
	pv.add_child(resume)
	var prestart := _mk_button("RESTART", 36)
	prestart.pressed.connect(_on_restart_pressed)
	pv.add_child(prestart)
	var plevels := _mk_button("LEVELS", 36)
	plevels.pressed.connect(_on_exit_pressed)
	pv.add_child(plevels)

	# Start banner: bottom strip above the touch controls, never covers the
	# character (screen center). Input passes through; the run auto-starts
	# 1.5s after load, or immediately on stick/jump input.
	_start_banner = PanelContainer.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.05, 0.08, 0.14, 0.85)
	bsb.border_color = Color(1.0, 0.85, 0.2, 0.9)
	bsb.set_border_width_all(3)
	bsb.set_corner_radius_all(16)
	bsb.set_content_margin_all(16)
	_start_banner.add_theme_stylebox_override("panel", bsb)
	_start_banner.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_start_banner.offset_left = 60.0
	_start_banner.offset_right = -60.0
	_start_banner.offset_top = -640.0
	_start_banner.offset_bottom = -520.0
	_start_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bl := _mk_label("GET READY!  STICK: MOVE · J: JUMP", 34)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_start_banner.add_child(bl)
	add_child(_start_banner)


func msg_label_set(text: String) -> void:
	_msg_label.text = text
	_msg_label.visible = true


func set_level_info(lname: String, coin_total: int) -> void:
	_coin_total = coin_total
	var w := Game.level_index / Game.PER_WORLD + 1
	var n := Game.level_index % Game.PER_WORLD + 1
	_level_label.text = "%d-%d %s" % [w, n, lname]
	_coin_label.text = "COIN 0/%d" % coin_total
	_relic_label.text = "RELIC %d/%d" % [Game.relic_count(), Game.RELICS_NEEDED]


func toast(text: String) -> void:
	_toast_label.text = text
	_toast_label.visible = true
	_toast_label.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(0.9)
	tw.tween_property(_toast_label, "modulate:a", 0.0, 0.5)
	tw.tween_callback(func(): _toast_label.visible = false)


func _process(delta: float) -> void:
	if Input.is_action_just_pressed("pause"):
		toggle_pause()
	# Android back button / Escape (ui_cancel): same as the pause chip.
	# User 2026-12-20 "can't exit a level": back used to do nothing.
	# Guard: Escape fires BOTH "pause" and "ui_cancel" on the same frame --
	# only let ui_cancel through when "pause" did not (else double-toggle).
	elif Input.is_action_just_pressed("ui_cancel") \
			and not Input.is_action_just_pressed("pause"):
		toggle_pause()
	player.input_dir = _joy.output
	# W10: holding the attack key auto-fires (weapon cooldown gates the rate).
	if _atk_held and running and not paused and player != null:
		player.attack()
	if running:
		time += delta
		_time_label.text = "TIME %05.1f" % time
		# W4 VISUAL: course-progress = distance covered toward the goal.
		# W8 multi-route: target = NEAREST goal gate; coin denominator = coins
		# attainable on the route that leads to that gate.
		if _progress != null:
			var lvl: Variant = player.get("level")
			if lvl != null:
				var gp: Vector3 = lvl.get("goal_pos")
				if lvl.has_method("nearest_goal"):
					gp = lvl.nearest_goal(player.position)
				var sp: Vector3 = lvl.get("spawn_point")
				var total := sp.distance_to(gp)
				if total > 0.001:
					_progress.value = clampf(1.0 - player.position.distance_to(gp) / total, 0.0, 1.0)
				if lvl.has_method("coins_for_route_at"):
					var n: int = int(lvl.coins_for_route_at(player.position))
					if n != _coin_total:
						_coin_total = n
						_coin_label.text = "COIN %d/%d" % [coins, maxi(_coin_total, coins)]
	# W12: coin streak decays after STREAK_WINDOW without a coin.
	if _streak_t > 0.0:
		_streak_t -= delta
		if _streak_t <= 0.0 and streak > 0:
			streak = 0
			if _streak_label != null:
				_streak_label.visible = false
	_tick += 1
	if DisplayServer.get_name() == "headless" and _tick % 600 == 0:
		print("HUDREPORT level=", Game.level_index, " time=", snappedf(time, 0.1), " falls=", falls, " coins=", coins, " relics=", Game.relic_count(), " pos=", player.position)


## Joystick touch routing (parkour-proven): disc is MOUSE_FILTER_IGNORE, the
## finger is tracked ANYWHERE on screen; JumpButton is real GUI so it never
## reaches here. Presses outside the joystick grab circle (1.5x disc radius)
## start a camera orbit drag (CameraRig.orbit_*); the first finger outside
## the circle owns it, and the circle is excluded because the stick grabs
## first (user request 2026-12-12, quadrant revision 2026-12-14, circle
## revision 2026-12-25). emulate_touch_from_mouse makes this work on
## desktop.
func _unhandled_input(event: InputEvent) -> void:
	if paused or finished:
		return
	var touch := event as InputEventScreenTouch
	if touch != null:
		var lp := _joy.get_global_transform_with_canvas().affine_inverse() * touch.position
		if touch.pressed:
			if _joy.touch_index() == -1 and _joy.can_activate(lp):
				_joy.press_at(lp, touch.index)
			else:
				var cam := _cam_rig()
				var joy_global := _joy.get_global_transform_with_canvas() * _joy.center()
				if cam != null and cam.orbit_can_start(touch.position, joy_global, Joystick.GRAB_RADIUS):
					cam.orbit_press(touch.index)
		elif touch.index == _joy.touch_index():
			_joy.release_touch()
		else:
			var cam_rel := _cam_rig()
			if cam_rel != null and touch.index == cam_rel.orbit_touch_index():
				cam_rel.orbit_release()
		return
	var drag := event as InputEventScreenDrag
	if drag != null:
		if drag.index == _joy.touch_index():
			var lp := _joy.get_global_transform_with_canvas().affine_inverse() * drag.position
			_joy.drag_to(lp)
		else:
			var cam_drag := _cam_rig()
			if cam_drag != null and drag.index == cam_drag.orbit_touch_index():
				cam_drag.orbit_drag(drag.relative.x, drag.relative.y)


func get_time() -> float:
	return time


func add_fall() -> void:
	falls += 1
	_fall_label.text = "FALLS %d" % falls
	# Falling breaks the coin streak.
	streak = 0
	_streak_t = 0.0
	if _streak_label != null:
		_streak_label.visible = false


func add_coin() -> void:
	coins += 1
	_coin_label.text = "COIN %d/%d" % [coins, maxi(_coin_total, coins)]
	# W12: streak = coins chained within STREAK_WINDOW seconds.
	streak += 1
	_streak_t = STREAK_WINDOW
	if _streak_label != null and streak >= 2:
		_streak_label.text = "STREAK x%d" % streak
		_streak_label.visible = true
	if streak >= 5 and streak % 5 == 0:
		toast("STREAK x%d!" % streak)


func add_kill() -> void:
	kills += 1
	if _ko_label != null:
		_ko_label.text = "KO %d" % kills


func add_relic() -> void:
	_relic_label.text = "RELIC %d/%d" % [Game.relic_count(), Game.RELICS_NEEDED]


func flash_red() -> void:
	_flash.color = Color(1, 0.1, 0.1, 0.45)
	var tw := create_tween()
	tw.tween_property(_flash, "color:a", 0.0, 0.4)


func start_run() -> void:
	if started:
		return
	started = true
	running = true
	player.started = true
	_msg_label.visible = false
	_center_button.visible = false
	_start_banner.visible = false
	toast("GO!")
	run_started.emit()


func toggle_pause() -> void:
	if not started or finished:
		return
	paused = not paused
	get_tree().paused = paused
	_pause_panel.visible = paused
	running = not paused
	if paused:
		_joy.force_release()
		var cam := _cam_rig()
		if cam != null:
			cam.force_release()


func show_finish(stars: int, t: float, pcoins: int, pfalls: int, best: Dictionary, is_last: bool, improved: bool) -> void:
	finished = true
	running = false
	# Symmetric with toggle_pause: a finger still held on the right half when
	# the level ends would otherwise leave _orbit_touch set (the finished:
	# return in _input swallows the release). Harmless in practice (a new rig
	# is built on replay, the camera key clears it too) but one line to be safe.
	_joy.force_release()
	var cam := _cam_rig()
	if cam != null:
		cam.force_release()
	_is_last = is_last
	msg_label_set("LEVEL CLEAR!")
	_star_label.text = "*".repeat(stars) + "-".repeat(3 - stars)
	_star_label.visible = true
	var bt := ""
	if improved:
		bt = "NEW RECORD!  "
	if not best.is_empty():
		bt += "BEST %05.1fs" % float(best.get("time", 0.0))
	_best_label.text = bt
	_best_label.visible = true
	_center_button.text = "LEVEL SELECT" if is_last else "NEXT LEVEL"
	_center_button.visible = true
	_restart_button.visible = true
	_exit_button.visible = true
	_joy.visible = false
	_jump_button.visible = false


func _on_center_pressed() -> void:
	if finished:
		if _is_last:
			_go_levels()
		else:
			Game.level_index += 1
			_reload()
	elif not started:
		start_run()


func _on_restart_pressed() -> void:
	_reload()


func _on_exit_pressed() -> void:
	_go_levels()


func _go_levels() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://LevelSelect.tscn")


func _reload() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_stick_pressed() -> void:
	if not started:
		start_run()


func _on_jump_down() -> void:
	if not started:
		start_run()
	Input.action_press("jump")


func _on_jump_up() -> void:
	Input.action_release("jump")


## W10: attack key -- fire once on press, then auto-fire while held.
func _on_atk_down() -> void:
	_atk_held = true
	if not started:
		start_run()
	if player != null:
		player.attack()


func _on_atk_up() -> void:
	_atk_held = false


## W10: weapon cycle button.
func _on_weapon_pressed() -> void:
	if player != null and player.has_method("cycle_weapon"):
		player.cycle_weapon()


## W10: hearts row (rich text: filled red / empty grey).
func _update_hearts(hp: int) -> void:
	if _hearts_label == null:
		return
	var s := ""
	for i in range(3):
		if i < hp:
			s += "♥"
		else:
			s += "♡"
	_hearts_label.text = s
	_hearts_label.add_theme_color_override("font_color", Color(1.0, 0.27, 0.33) if hp > 0 else Color(0.35, 0.37, 0.42))


## W10: weapon glyph on the cycle button + toast with the weapon name.
func _update_weapon_glyph(idx: int) -> void:
	if _weapon_button == null:
		return
	var w: Dictionary = Weapons.WEAPONS[idx]
	_weapon_button.text = String(w["glyph"])
	toast("WEAPON: %s" % String(w["id"]).to_upper())
