extends Node
## Headless portrait layout smoke test for LevelSelect (no device needed).
## Forces a 1080x2400 portrait window, builds the menu UI explicitly (the
## normal _ready skips it in headless), then asserts every button is fully
## on-screen when scrolled into view, >=120 screen px tall, and content
## covers >=45% of the height.
## Since the 30-chamber expansion (W4A) the menu lives in a ScrollContainer,
## so vertical containment is asserted against the scroll content rect
## (scroll-invariant) -- buttons below the fold are legitimately outside the
## viewport until scrolled to.
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tools/test_level_select.tscn

var _fails := 0


func _expect(cond: bool, what: String) -> void:
	if not cond:
		_fails += 1
		print("LAYOUT_FAIL: ", what)


func _find_scroll(n: Node) -> ScrollContainer:
	var p := n.get_parent()
	while p != null:
		if p is ScrollContainer:
			return p
		p = p.get_parent()
	return null


func _ready() -> void:
	get_window().size = Vector2i(1080, 2400)
	# Attach the script AFTER tree entry so the headless scene-skip in
	# LevelSelect._ready never runs; we drive _build_ui ourselves.
	var sel := Control.new()
	add_child(sel)
	sel.set_script(load("res://LevelSelect.gd"))
	sel.set_anchors_preset(Control.PRESET_FULL_RECT)
	sel._build_ui()
	await get_tree().process_frame
	await get_tree().process_frame
	var vr := get_viewport().get_visible_rect().size
	var scale_x := 1080.0 / vr.x
	var buttons: Array = []
	var labels: Array = []
	_collect(sel, buttons, labels)
	var expect_count: int = Game.LEVEL_COUNT
	_expect(buttons.size() == expect_count, "button count %d != %d" % [buttons.size(), expect_count])
	var union := Rect2()
	var first := true
	for b in buttons:
		var r: Rect2 = b.get_global_rect()
		var tag: String = b.text.split("\n")[0]
		_expect(r.position.x >= -0.5 and r.end.x <= vr.x + 0.5, "button %s inside width (%s)" % [tag, r])
		_expect(r.size.y * scale_x >= 120.0, "button %s >=120px tall (%.0f)" % [tag, r.size.y * scale_x])
		# Scrollable menu: a button below the fold is legitimately outside
		# the viewport until scrolled to, so containment is checked against
		# the scroll content rect (scroll-invariant: button and content move
		# together with the scroll offset).
		var sc := _find_scroll(b)
		var content := sc.get_child(0) as Control if sc != null else null
		if content != null:
			var cy := r.position.y - content.get_global_rect().position.y
			_expect(cy >= -0.5 and cy + r.size.y <= content.size.y + 0.5,
				"button %s inside scroll content (dy=%.0f h=%.0f content=%.0f)" % [tag, cy, r.size.y, content.size.y])
		else:
			_expect(r.position.y >= -0.5 and r.end.y <= vr.y + 0.5, "button %s inside height (%s)" % [tag, r])
	for c in buttons + labels:
		var r2: Rect2 = c.get_global_rect()
		union = r2 if first else union.merge(r2)
		first = false
	var coverage := union.size.y / vr.y
	_expect(coverage >= 0.45, "content coverage %.2f >= 0.45" % coverage)
	print("CANVAS=", vr, " BUTTONS=", buttons.size(), " COVERAGE=", snappedf(coverage, 0.01))

	# --- Tap vs swipe (user 2026-12-20: "swipe turns into level select") ---
	# Buttons must not consume touches, otherwise a swipe that starts on a
	# button neither scrolls nor (with the old code) avoids firing on release.
	var ignore_ok := true
	for b in buttons:
		if b.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			ignore_ok = false
	_expect(ignore_ok, "all level buttons MOUSE_FILTER_IGNORE (swipe scrolls)")
	# _tap_at hit test + full tap/swipe simulation through _input.
	var unlocked_idx := -1
	for entry in sel._level_buttons:
		if not (entry["b"] as Button).disabled:
			unlocked_idx = int(entry["idx"])
			break
	_expect(unlocked_idx >= 0, "at least one unlocked chamber for tap test")
	if unlocked_idx >= 0:
		var ub: Button = null
		for entry in sel._level_buttons:
			if int(entry["idx"]) == unlocked_idx:
				ub = entry["b"]
		var c := ub.get_global_rect().get_center()
		_expect(sel._tap_at(c) == unlocked_idx, "_tap_at(center) == %d" % unlocked_idx)
		_expect(sel._tap_at(Vector2(-9999, -9999)) == -1, "_tap_at(empty) == -1")
		var chosen: Array = []
		sel.level_chosen.connect(func(i: int) -> void: chosen.append(i))
		Game.level_index = 7
		# Swipe: press on the button, drag past slop, release -> no selection.
		var press := InputEventScreenTouch.new()
		press.index = 0
		press.pressed = true
		press.position = c
		sel._input(press)
		var drag := InputEventScreenDrag.new()
		drag.index = 0
		drag.position = c + Vector2(0, 200)
		drag.relative = Vector2(0, 200)
		sel._input(drag)
		var release := InputEventScreenTouch.new()
		release.index = 0
		release.pressed = false
		release.position = c + Vector2(0, 200)
		sel._input(release)
		_expect(chosen.is_empty() and Game.level_index == 7,
			"swipe on button does not select (chosen=%s level_index=%d)" % [chosen, Game.level_index])
		# Tap: press + release without travel -> selects the chamber.
		press.position = c
		sel._input(press)
		release.position = c
		sel._input(release)
		_expect(chosen == [unlocked_idx] and Game.level_index == unlocked_idx,
			"tap on button selects it (chosen=%s level_index=%d)" % [chosen, Game.level_index])

	if _fails == 0:
		print("LEVEL_SELECT_LAYOUT_PASS")
	else:
		print("LEVEL_SELECT_LAYOUT_FAIL count=", _fails)
	get_tree().quit(0 if _fails == 0 else 1)


func _collect(n: Node, buttons: Array, labels: Array) -> void:
	if n is Button:
		buttons.append(n)
	elif n is Label:
		labels.append(n)
	for c in n.get_children():
		_collect(c, buttons, labels)
