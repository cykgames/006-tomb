extends RefCounted
## Spacious indoor shell builder (user request 2026-12-14: adventure scenes
## must read as wide interiors -- walls, ceiling, pit floor, torch-lit
## dressing -- instead of floating platforms in the sky).
##
## Wraps the whole route in one room:
##   - pit floor slab far below kill_y (falls still respawn before landing)
##   - 4 perimeter walls (with collision so the chase cam stays inside)
##   - pilasters + capitals flanking the walls
##   - beam-lattice ceiling: solid girders + cross beams with gaps that act
##     as skylights (sun stripes through the gaps), plus an invisible
##     collision slab so the orbit cam can never rise above the roof
##   - wall torch sconces (CC0 GLB) with a capped OmniLight budget
##   - themed CC0 GLB dressing (candelabras, skeletons, skulls, gargoyle,
##     rune stones, treasure, door, key, corner braziers)
##
## Everything visual is a MeshInstance3D parented to `root`; walls/ceiling
## collision lives in one StaticBody3D ("ShellBody"). Nav, pads, hazards and
## the headless bot are untouched: the shell only ever sits OUTSIDE the
## route bounding box (+MARGIN).
##
## Deterministic: one seeded RNG per level (seed = 3000 + level_index).

const LIGHT_CAP := 7          # max NEW OmniLight3D the shell may add
const MARGIN := 7.0           # wall distance from the route bounding box
const WALL_T := 1.5           # wall thickness
const CEIL_H := 13.0          # ceiling height above the highest pad top
const FLOOR_DROP := 1.5       # pit floor depth below kill_y
const BEAM_SPACING := 4.5     # cross-beam pitch along Z
const PILASTER_SPACING := 8.0 # pilaster pitch along the long walls
const TORCH_SPACING := 10.0   # wall sconce pitch along the long walls

const PROPS_DIR := "res://assets_raw/cc0_props/"

## Prop manifest for 006-tomb (underground tomb dressing). Each entry:
## {file, count, place} -- `place` selects the placement strategy below.
const PROP_MANIFEST := [
	{"file": "gothic-candelabra.glb", "count": 2, "place": "start_goal"},
	{"file": "burning-wooden-torch.glb", "count": 4, "place": "corners"},
	{"file": "halloween-skeleton.glb", "count": 3, "place": "pit"},
	{"file": "cartoon-halloween-skull.glb", "count": 3, "place": "ledge"},
	{"file": "stone-gargoyle-statue.glb", "count": 1, "place": "goal_pedestal"},
	{"file": "fantasy-rune-stone.glb", "count": 2, "place": "wall"},
	{"file": "gold-coin-treasure-pile.glb", "count": 1, "place": "goal_side"},
	{"file": "dungeon-wooden-door.glb", "count": 1, "place": "end_wall"},
	{"file": "skeleton-key.glb", "count": 1, "place": "wall"},
]

## Build the shell. `ctx` keys: nav (Array), boxes (Array of {min,size}),
## min_top (float), kill_y (float), theme (Dictionary), level_index (int),
## spawn (Vector3), goal (Vector3). Returns the stats Dictionary (see
## tools/test_shell_runner.gd for the contract).
static func build(root: Node3D, ctx: Dictionary) -> Dictionary:
	var nav: Array = ctx["nav"]
	var boxes: Array = ctx["boxes"]
	var min_top: float = ctx["min_top"]
	var kill_y: float = ctx["kill_y"]
	var theme: Dictionary = ctx["theme"]
	var level_index: int = ctx["level_index"]
	var spawn: Vector3 = ctx["spawn"]
	var goal: Vector3 = ctx["goal"]

	var stats := {
		"walls": 0, "beams": 0, "pilasters": 0, "torches": 0,
		"props": 0, "lights": 0, "floor_y": 0.0, "ceil_y": 0.0,
		"prop_kinds": [], "rune_mat": null,
	}
	if nav.is_empty() or boxes.is_empty():
		return stats

	# --- route bounding box (XZ) + highest pad top ---
	var x0 := INF
	var x1 := -INF
	var z0 := INF
	var z1 := -INF
	var top_max := -INF
	for b in boxes:
		var mn: Vector3 = b["min"]
		var sz: Vector3 = b["size"]
		x0 = minf(x0, mn.x)
		x1 = maxf(x1, mn.x + sz.x)
		z0 = minf(z0, mn.z)
		z1 = maxf(z1, mn.z + sz.z)
	for n in nav:
		top_max = maxf(top_max, float(n["pos"].y))

	# --- room extents ---
	var rx0 := x0 - MARGIN
	var rx1 := x1 + MARGIN
	var rz0 := z0 - MARGIN
	var rz1 := z1 + MARGIN
	var floor_y := kill_y - FLOOR_DROP
	var ceil_y := top_max + CEIL_H
	var wall_h := ceil_y - floor_y
	var wall_cy := floor_y + wall_h / 2.0
	var room_w := rx1 - rx0
	var room_d := rz1 - rz0
	var mid_x := (rx0 + rx1) / 2.0
	var mid_z := (rz0 + rz1) / 2.0

	# --- theme palette ---
	var stone: Color = theme.get("stone", Color(0.5, 0.45, 0.4))
	var wall_col := stone.darkened(0.35)
	var floor_col := stone.darkened(0.62)
	var beam_col := stone.darkened(0.2)
	var pil_col := stone.darkened(0.15)
	var accent: Color = theme.get("accent", Color(1.0, 0.72, 0.32))

	var wall_mat := _mat(wall_col, 1.0)
	var floor_mat := _mat(floor_col, 1.0)
	var beam_mat := _mat(beam_col, 0.95)
	var pil_mat := _mat(pil_col, 0.9)

	# --- collision body (walls + roof slab) ---
	var body := StaticBody3D.new()
	body.name = "ShellBody"
	root.add_child(body)

	# --- pit floor (visual only; kill_y is above it so falls still respawn) ---
	_box(root, Vector3(mid_x, floor_y - 0.5, mid_z),
		Vector3(room_w + 2.0 * WALL_T, 1.0, room_d + 2.0 * WALL_T), floor_mat)

	# --- 4 perimeter walls (collision so the chase cam stays inside) ---
	_wall(body, Vector3(mid_x, wall_cy, rz0 - WALL_T / 2.0),
		Vector3(room_w + 2.0 * WALL_T, wall_h, WALL_T), wall_mat)
	_wall(body, Vector3(mid_x, wall_cy, rz1 + WALL_T / 2.0),
		Vector3(room_w + 2.0 * WALL_T, wall_h, WALL_T), wall_mat)
	_wall(body, Vector3(rx0 - WALL_T / 2.0, wall_cy, mid_z),
		Vector3(WALL_T, wall_h, room_d), wall_mat)
	_wall(body, Vector3(rx1 + WALL_T / 2.0, wall_cy, mid_z),
		Vector3(WALL_T, wall_h, room_d), wall_mat)
	stats["walls"] = 4

	# --- ceiling: girders + cross beams (skylight gaps) + invisible roof ---
	_box(root, Vector3(mid_x - room_w / 4.0, ceil_y + 0.5, mid_z),
		Vector3(1.2, 1.0, room_d), beam_mat)
	_box(root, Vector3(mid_x + room_w / 4.0, ceil_y + 0.5, mid_z),
		Vector3(1.2, 1.0, room_d), beam_mat)
	stats["beams"] += 2
	var n_beams := int(room_d / BEAM_SPACING)
	for i in range(n_beams + 1):
		var bz := rz0 + i * BEAM_SPACING
		if bz > rz1:
			break
		_box(root, Vector3(mid_x, ceil_y + 0.4, bz),
			Vector3(room_w, 0.8, 1.2), beam_mat)
		stats["beams"] += 1
	# Invisible collision slab: the orbit cam can never rise above the roof.
	var roof_col := CollisionShape3D.new()
	var roof_shape := BoxShape3D.new()
	roof_shape.size = Vector3(room_w + 2.0 * WALL_T, 0.5, room_d + 2.0 * WALL_T)
	roof_col.shape = roof_shape
	roof_col.position = Vector3(mid_x, ceil_y + 1.4, mid_z)
	body.add_child(roof_col)
	stats["ceil_y"] = ceil_y
	stats["floor_y"] = floor_y

	# --- pilasters + capitals along the long walls ---
	var n_pil := int(room_w / PILASTER_SPACING)
	for i in range(n_pil + 1):
		var px := rx0 + i * PILASTER_SPACING
		if px > rx1:
			break
		for wz in [rz0 + 0.45, rz1 - 0.45]:
			_box(root, Vector3(px, wall_cy, wz),
				Vector3(0.9, wall_h, 0.9), pil_mat)
			_box(root, Vector3(px, ceil_y - 0.5, wz),
				Vector3(1.4, 0.8, 1.4), pil_mat)
			stats["pilasters"] += 2

	# --- wall torch sconces (CC0 GLB) + capped lights ---
	var rng := RandomNumberGenerator.new()
	rng.seed = 3000 + level_index
	var sconce: PackedScene = _load_prop("wall-torch-sconce.glb")
	var lights := 0
	if sconce != null:
		var n_torch := int(room_w / TORCH_SPACING)
		for i in range(n_torch + 1):
			var tx := rx0 + 2.0 + i * TORCH_SPACING
			if tx > rx1 - 2.0:
				break
			for side in [0, 1]:
				var wz := rz0 + 0.6 if side == 0 else rz1 - 0.6
				var inst := sconce.instantiate()
				inst.position = Vector3(tx, min_top + 3.2, wz)
				inst.scale = Vector3(1.15, 1.15, 1.15)
				inst.rotation_degrees = Vector3(0.0, 180.0 if side == 0 else 0.0, 0.0)
				root.add_child(inst)
				stats["torches"] = int(stats["torches"]) + 1
				# Emissive flame tip + every 3rd sconce gets a real light.
				var flame := _box(root, inst.position + Vector3(0, 1.05, 0.0),
					Vector3(0.22, 0.3, 0.22), _emissive(accent))
				flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if lights < LIGHT_CAP - 2 and i % 3 == 0:
					var glow := OmniLight3D.new()
					glow.position = inst.position + Vector3(0, 1.1, 0)
					glow.light_color = Color(1.0, 0.62, 0.28)
					glow.light_energy = 2.2
					glow.omni_range = 9.0
					glow.shadow_enabled = false
					root.add_child(glow)
					lights += 1
					stats["lights"] = int(stats["lights"]) + 1

	# --- themed GLB dressing ---
	stats["props"] = _place_props(root, stats, rng, theme, spawn, goal,
		min_top, floor_y, ceil_y, rx0, rx1, rz0, rz1, mid_x, mid_z, lights, accent)

	return stats


## Place every manifest prop. Returns the number of lights added is folded
## into stats by the caller; this helper only mutates `stats`.
static func _place_props(root: Node3D, stats: Dictionary,
		rng: RandomNumberGenerator, theme: Dictionary,
		spawn: Vector3, goal: Vector3, min_top: float,
		floor_y: float, ceil_y: float,
		rx0: float, rx1: float, rz0: float, rz1: float,
		mid_x: float, mid_z: float, lights_in: int, accent: Color) -> int:
	var props := 0
	var lights := lights_in
	var kinds: Array = stats["prop_kinds"]
	var stone: Color = theme.get("stone", Color(0.5, 0.45, 0.4))
	var ped_mat := _mat(stone.darkened(0.3), 0.95)

	for entry in PROP_MANIFEST:
		var scene: PackedScene = _load_prop(String(entry["file"]))
		if scene == null:
			continue
		var count := int(entry["count"])
		var place := String(entry["place"])
		var fname := String(entry["file"])
		if not kinds.has(fname):
			kinds.append(fname)
		for i in range(count):
			var inst := scene.instantiate()
			var s := 1.0
			match place:
				"start_goal":
					# Candelabras flank the start and goal pads.
					var anchor := spawn if i == 0 else goal
					s = 0.95
					inst.position = Vector3(anchor.x + (2.2 if i == 0 else -2.2),
						anchor.y - 0.4, anchor.z + 1.6)
					if lights < LIGHT_CAP:
						var glow := OmniLight3D.new()
						glow.position = inst.position + Vector3(0, 1.2, 0)
						glow.light_color = Color(1.0, 0.75, 0.4)
						glow.light_energy = 2.0
						glow.omni_range = 8.0
						glow.shadow_enabled = false
						root.add_child(glow)
						lights += 1
				"corners":
					# Corner braziers standing on the pit floor.
					s = 1.3
					var cx := rx0 + 2.5 if i % 2 == 0 else rx1 - 2.5
					var cz := rz0 + 2.5 if i < 2 else rz1 - 2.5
					inst.position = Vector3(cx, floor_y + 0.95 * s, cz)
					inst.rotation_degrees = Vector3(0, rng.randf() * 360.0, 0)
				"pit":
					# Skeletons slumped against the walls down in the pit.
					s = 1.0 + rng.randf() * 0.2
					var px := rx0 + 1.5 + rng.randf() * (rx1 - rx0 - 3.0)
					var pz := rz0 + 1.2 if i % 2 == 0 else rz1 - 1.2
					inst.position = Vector3(px, floor_y + 0.95 * s, pz)
					inst.rotation_degrees = Vector3(-70.0 + rng.randf() * 20.0,
						rng.randf() * 360.0, 0)
				"ledge":
					# Skulls perched on wall ledges at mid height.
					s = 0.7
					var lx := rx0 + 3.0 + rng.randf() * (rx1 - rx0 - 6.0)
					var lz := rz0 + 0.8 if i % 2 == 0 else rz1 - 0.8
					inst.position = Vector3(lx, min_top_ledge(floor_y, ceil_y), lz)
					inst.rotation_degrees = Vector3(0, rng.randf() * 360.0, 0)
					# Small ledge shelf under the skull.
					_box(root, inst.position + Vector3(0, -0.75, 0),
						Vector3(1.0, 0.2, 0.8), ped_mat)
				"goal_pedestal":
					# Gargoyle on a pedestal beside the goal.
					s = 1.25
					var gx := goal.x + 3.4
					var gz := goal.z - 2.6
					_box(root, Vector3(gx, floor_y + 1.2, gz),
						Vector3(1.3, 2.4, 1.3), ped_mat)
					inst.position = Vector3(gx, floor_y + 2.4 + 0.95 * s, gz)
					inst.rotation_degrees = Vector3(0, 200.0, 0)
				"goal_side":
					# Treasure pile tucked against the east wall near the goal.
					s = 1.0
					inst.position = Vector3(rx1 - 1.6, floor_y + 0.95 * s,
						goal.z + rng.randf_range(-2.0, 2.0))
					inst.rotation_degrees = Vector3(0, 90.0 + rng.randf() * 30.0, 0)
				"wall":
					# Rune stones / key mounted flush on the north wall.
					s = 0.9 if fname == "fantasy-rune-stone.glb" else 0.7
					var wx := mid_x - 6.0 + i * 12.0
					inst.position = Vector3(wx, min_top + 2.6, rz0 + 0.35)
					inst.rotation_degrees = Vector3(0, 0.0, 0)
				"end_wall":
					# Sealed door on the south end wall.
					s = 1.7
					inst.position = Vector3(mid_x, floor_y + 0.95 * s + 1.0, rz1 - 0.3)
					inst.rotation_degrees = Vector3(0, 180.0, 0)
			inst.scale = Vector3(s, s, s)
			root.add_child(inst)
			props += 1
	stats["lights"] = lights
	return props


static func min_top_ledge(floor_y: float, ceil_y: float) -> float:
	# Ledge height: roughly a third of the way up the wall.
	return floor_y + (ceil_y - floor_y) * 0.34


static func _load_prop(fname: String) -> PackedScene:
	var path := PROPS_DIR + fname
	if not ResourceLoader.exists(path):
		return null
	var res := load(path)
	if res is PackedScene:
		return res
	return null


static func _mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


static func _emissive(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 1.6
	return m


## Visual-only box (no collision), parented to `root`.
static func _box(root: Node3D, pos: Vector3, size: Vector3,
		mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return mi


## Collision wall: visual box + matching BoxShape3D in the shell body.
static func _wall(body: StaticBody3D, pos: Vector3, size: Vector3,
		mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mi)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = pos
	body.add_child(col)