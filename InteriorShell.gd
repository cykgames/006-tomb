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

## W1 theme expansion: themes that get a distinct environmental-geometry
## shell variant instead of the default tomb room (see _build_theme_variant).
const NEW_THEME_NAMES := ["SKYCITY", "SNOW", "DESERT", "SPACE", "CYBER",
	"ALPINE", "JUNGLE", "GRANDHALL"]

## Prop dressing for W1 expansion themes: a 4-kind subset of the CC0
## manifest that reads as neutral dressing in any environment (candelabras
## flank start/goal, rune stones + key on the north wall, treasure by the
## goal). Keeps the prop_kinds >= 4 contract without tomb-only dressing.
const NEW_THEME_PROPS := [
	{"file": "gothic-candelabra.glb", "count": 2, "place": "start_goal"},
	{"file": "fantasy-rune-stone.glb", "count": 2, "place": "wall"},
	{"file": "skeleton-key.glb", "count": 1, "place": "wall"},
	{"file": "gold-coin-treasure-pile.glb", "count": 1, "place": "goal_side"},
]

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
## ---------------------------------------------------------------------------
## W4 PERF: MultiMesh batching for shell dressing (visual-only). _box visuals
## and icicles are recorded and flushed into MultiMeshInstance3D under a
## "ShellBatch" node. Collision (walls/roof) is NEVER batched.
## ---------------------------------------------------------------------------
static var _box_mesh: BoxMesh = null
static var _cone_dn_mesh: CylinderMesh = null
static var _mat_cache := {}
static var _emis_cache := {}
static var _batch := {}


static func _box_mesh_get() -> BoxMesh:
	if _box_mesh == null:
		_box_mesh = BoxMesh.new()
		_box_mesh.size = Vector3.ONE
	return _box_mesh


static func _cone_dn_mesh_get() -> CylinderMesh:
	if _cone_dn_mesh == null:
		_cone_dn_mesh = CylinderMesh.new()
		_cone_dn_mesh.top_radius = 0.5
		_cone_dn_mesh.bottom_radius = 0.0
		_cone_dn_mesh.height = 1.0
		_cone_dn_mesh.radial_segments = 8
	return _cone_dn_mesh


static func _scale_basis(pos: Vector3, size: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3(size.x, 0, 0), Vector3(0, size.y, 0), Vector3(0, 0, size.z)), pos)


static func build(root: Node3D, ctx: Dictionary) -> Dictionary:
	var stats := _build_shell(root, ctx)
	_flush_batch(root)
	return stats


static func _build_shell(root: Node3D, ctx: Dictionary) -> Dictionary:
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

	# --- W1 theme expansion: distinct environmental-geometry shells ---
	var theme_name := String(theme.get("name", ""))
	if NEW_THEME_NAMES.has(theme_name):
		return _build_theme_variant(root, stats, theme, theme_name, level_index,
			min_top, kill_y, floor_y, ceil_y, rx0, rx1, rz0, rz1,
			mid_x, mid_z, spawn, goal, accent, stone)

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
				# W4 PERF: flame tip -> batched box (emissive accent).
				_batch_box(root, "box", inst.position + Vector3(0, 1.05, 0.0),
					Vector3(0.22, 0.3, 0.22), _emissive(accent))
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
## `manifest` defaults to the tomb PROP_MANIFEST; W1 expansion themes pass
## NEW_THEME_PROPS (see _build_theme_variant).
static func _place_props(root: Node3D, stats: Dictionary,
		rng: RandomNumberGenerator, theme: Dictionary,
		spawn: Vector3, goal: Vector3, min_top: float,
		floor_y: float, ceil_y: float,
		rx0: float, rx1: float, rz0: float, rz1: float,
		mid_x: float, mid_z: float, lights_in: int, accent: Color,
		manifest: Array = PROP_MANIFEST) -> int:
	var props := 0
	var lights := lights_in
	var kinds: Array = stats["prop_kinds"]
	var stone: Color = theme.get("stone", Color(0.5, 0.45, 0.4))
	var ped_mat := _mat(stone.darkened(0.3), 0.95)

	for entry in manifest:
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
	# W4 PERF: cache materials by (color, roughness) — shell dressing reuses
	# a small palette, collapsing thousands of material instances.
	var key := "%s|%s" % [col, rough]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	_mat_cache[key] = m
	return m


static func _emissive(col: Color) -> StandardMaterial3D:
	var key := "E%s" % col
	if _emis_cache.has(key):
		return _emis_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 1.6
	_emis_cache[key] = m
	return m


## Visual-only box (no collision), batched into a MultiMesh (W4 PERF).
static func _box(root: Node3D, pos: Vector3, size: Vector3,
		mat: StandardMaterial3D) -> void:
	_batch_box(root, "box", pos, size, mat)


## Batch recorder: visual-only geometry under `root`, flushed by _flush_batch.
static func _batch_box(root: Node3D, kind: String, pos: Vector3,
		size: Vector3, mat: StandardMaterial3D) -> void:
	var key := root.get_instance_id()
	if not _batch.has(key):
		_batch[key] = {"root": root, "items": []}
	(_batch[key]["items"] as Array).append(
		{"kind": kind, "pos": pos, "size": size, "mat": mat})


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


## ---------------------------------------------------------------------------
## W1 theme expansion: per-theme environmental-geometry shells.
## Each variant keeps the stats contract (walls==4, beams>0, pilasters>0,
## torches>0, props>0, lights<=LIGHT_CAP, floor_y<kill_y, ceil_y>top_max)
## but replaces the tomb room dressing with theme-specific procedural
## geometry (vertex-free box meshes, same style as the legacy shell).
## ---------------------------------------------------------------------------

## Collision-only wall (no visual mesh): open-sky themes dress the perimeter
## with a low parapet while the orbit cam stays contained by full-height
## invisible collision.
static func _collision_wall(body: StaticBody3D, pos: Vector3, size: Vector3) -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = pos
	body.add_child(col)


## Capped OmniLight helper: adds a light only while under LIGHT_CAP.
static func _add_light(root: Node3D, pos: Vector3, col: Color,
		energy: float, dist: float, lights: int) -> int:
	if lights >= LIGHT_CAP:
		return lights
	var glow := OmniLight3D.new()
	glow.position = pos
	glow.light_color = col
	glow.light_energy = energy
	glow.omni_range = dist
	glow.shadow_enabled = false
	root.add_child(glow)
	return lights + 1


## Invisible roof slab: the orbit cam can never rise above the ceiling.
static func _roof_slab(body: StaticBody3D, mid_x: float, mid_z: float,
		room_w: float, room_d: float, y: float) -> void:
	var roof_col := CollisionShape3D.new()
	var roof_shape := BoxShape3D.new()
	roof_shape.size = Vector3(room_w + 2.0 * WALL_T, 0.5, room_d + 2.0 * WALL_T)
	roof_col.shape = roof_shape
	roof_col.position = Vector3(mid_x, y, mid_z)
	body.add_child(roof_col)


## Four full visual+collision perimeter walls (enclosed themes).
static func _enclosed_walls(body: StaticBody3D, stats: Dictionary,
		env: Dictionary, wall_mat: StandardMaterial3D) -> void:
	_wall(body, Vector3(env["mid_x"], env["wall_cy"], env["rz0"] - WALL_T / 2.0),
		Vector3(env["room_w"] + 2.0 * WALL_T, env["wall_h"], WALL_T), wall_mat)
	_wall(body, Vector3(env["mid_x"], env["wall_cy"], env["rz1"] + WALL_T / 2.0),
		Vector3(env["room_w"] + 2.0 * WALL_T, env["wall_h"], WALL_T), wall_mat)
	_wall(body, Vector3(env["rx0"] - WALL_T / 2.0, env["wall_cy"], env["mid_z"]),
		Vector3(WALL_T, env["wall_h"], env["room_d"]), wall_mat)
	_wall(body, Vector3(env["rx1"] + WALL_T / 2.0, env["wall_cy"], env["mid_z"]),
		Vector3(WALL_T, env["wall_h"], env["room_d"]), wall_mat)
	stats["walls"] = 4


## Four full-height collision walls only (open-sky themes; visuals separate).
static func _open_walls(body: StaticBody3D, stats: Dictionary,
		env: Dictionary) -> void:
	_collision_wall(body, Vector3(env["mid_x"], env["wall_cy"], env["rz0"] - WALL_T / 2.0),
		Vector3(env["room_w"] + 2.0 * WALL_T, env["wall_h"], WALL_T))
	_collision_wall(body, Vector3(env["mid_x"], env["wall_cy"], env["rz1"] + WALL_T / 2.0),
		Vector3(env["room_w"] + 2.0 * WALL_T, env["wall_h"], WALL_T))
	_collision_wall(body, Vector3(env["rx0"] - WALL_T / 2.0, env["wall_cy"], env["mid_z"]),
		Vector3(WALL_T, env["wall_h"], env["room_d"]))
	_collision_wall(body, Vector3(env["rx1"] + WALL_T / 2.0, env["wall_cy"], env["mid_z"]),
		Vector3(WALL_T, env["wall_h"], env["room_d"]))
	stats["walls"] = 4


## Dispatch: build the theme-specific environmental shell.
static func _build_theme_variant(root: Node3D, stats: Dictionary,
		theme: Dictionary, theme_name: String, level_index: int,
		min_top: float, kill_y: float, floor_y: float, ceil_y: float,
		rx0: float, rx1: float, rz0: float, rz1: float,
		mid_x: float, mid_z: float, spawn: Vector3, goal: Vector3,
		accent: Color, stone: Color) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3000 + level_index
	var room_w := rx1 - rx0
	var room_d := rz1 - rz0
	var wall_h := ceil_y - floor_y
	var env := {
		"floor_y": floor_y, "ceil_y": ceil_y, "wall_h": wall_h,
		"wall_cy": floor_y + wall_h / 2.0,
		"rx0": rx0, "rx1": rx1, "rz0": rz0, "rz1": rz1,
		"mid_x": mid_x, "mid_z": mid_z, "room_w": room_w, "room_d": room_d,
		"min_top": min_top, "spawn": spawn, "goal": goal,
		"accent": accent, "stone": stone,
		"grass": theme.get("grass", stone), "dirt": theme.get("dirt", stone.darkened(0.4)),
	}

	# --- pit floor (visual only; kill_y is above it so falls still respawn) ---
	_box(root, Vector3(mid_x, floor_y - 0.5, mid_z),
		Vector3(room_w + 2.0 * WALL_T, 1.0, room_d + 2.0 * WALL_T),
		_mat(env["dirt"].darkened(0.35), 1.0))
	stats["floor_y"] = floor_y

	var body := StaticBody3D.new()
	body.name = "ShellBody"
	root.add_child(body)

	var lights := 0
	match theme_name:
		"SKYCITY":
			lights = _variant_sky_city(root, body, stats, rng, env)
		"SNOW":
			lights = _variant_snow(root, body, stats, rng, env)
		"DESERT":
			lights = _variant_desert(root, body, stats, rng, env)
		"SPACE":
			lights = _variant_space(root, body, stats, rng, env)
		"CYBER":
			lights = _variant_cyber(root, body, stats, rng, env)
		"ALPINE":
			lights = _variant_alpine(root, body, stats, rng, env)
		"JUNGLE":
			lights = _variant_jungle(root, body, stats, rng, env)
		"GRANDHALL":
			lights = _variant_grand_hall(root, body, stats, rng, env)

	# --- themed GLB dressing (4-kind neutral subset) ---
	stats["props"] = _place_props(root, stats, rng, theme, spawn, goal,
		min_top, floor_y, ceil_y, rx0, rx1, rz0, rz1, mid_x, mid_z,
		lights, accent, NEW_THEME_PROPS)
	return stats


## SKYCITY: open sky over a marble terrace -- low balustrade perimeter,
## marble colonnades with gold orb lamps, floating cloud platforms and a
## partial marble-beam ceiling high above.
static func _variant_sky_city(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var accent: Color = env["accent"]
	var marble: StandardMaterial3D = _mat(env["stone"], 0.7)
	var cloud := _mat(Color(0.96, 0.97, 1.0), 1.0)
	var lights := 0
	_open_walls(body, stats, env)
	# Low marble balustrade (visual) along all four sides.
	for wz in [env["rz0"] - 0.4, env["rz1"] + 0.4]:
		_box(root, Vector3(env["mid_x"], env["floor_y"] + 1.1, wz),
			Vector3(env["room_w"] + 1.6, 2.2, 0.8), marble)
	for wx in [env["rx0"] - 0.4, env["rx1"] + 0.4]:
		_box(root, Vector3(wx, env["floor_y"] + 1.1, env["mid_z"]),
			Vector3(0.8, 2.2, env["room_d"]), marble)
	# Marble colonnade with gold orb lamps along the long walls.
	var n_pil: int = int(env["room_w"] / PILASTER_SPACING)
	for i in range(n_pil + 1):
		var px: float = env["rx0"] + i * PILASTER_SPACING
		if px > env["rx1"]:
			break
		for wz in [env["rz0"] + 0.7, env["rz1"] - 0.7]:
			var col_h: float = env["wall_h"] * 0.55
			_box(root, Vector3(px, env["floor_y"] + col_h / 2.0, wz),
				Vector3(1.0, col_h, 1.0), marble)
			_box(root, Vector3(px, env["floor_y"] + col_h + 0.4, wz),
				Vector3(1.5, 0.8, 1.5), marble)
			_box(root, Vector3(px, env["floor_y"] + col_h + 1.1, wz),
				Vector3(0.4, 0.4, 0.4), _emissive(accent))
			stats["pilasters"] = int(stats["pilasters"]) + 2
			stats["torches"] = int(stats["torches"]) + 2
			if i % 3 == 0:
				lights = _add_light(root,
					Vector3(px, env["floor_y"] + col_h + 1.4, wz),
					Color(1.0, 0.9, 0.6), 2.0, 9.0, lights)
	# Partial ceiling: a few marble beams high above the route.
	for i in range(3):
		var bz: float = env["rz0"] + env["room_d"] * (0.2 + 0.3 * float(i))
		_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.4, bz),
			Vector3(env["room_w"], 0.8, 1.2), marble)
		stats["beams"] = int(stats["beams"]) + 1
	# Floating cloud platforms drifting above and beyond the terrace.
	for i in range(12):
		var cx: float = rng.randf_range(env["rx0"] - 8.0, env["rx1"] + 8.0)
		var cz: float = rng.randf_range(env["rz0"] - 8.0, env["rz1"] + 8.0)
		var s := rng.randf_range(3.0, 7.0)
		_box(root, Vector3(cx, env["ceil_y"] + rng.randf_range(0.5, 3.5), cz),
			Vector3(s, 0.8, s * rng.randf_range(0.6, 1.0)), cloud)
		stats["beams"] = int(stats["beams"]) + 1
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"],
		env["ceil_y"] + 4.5)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## SNOW: a snowbound courtyard -- snow-bank walls, mounded drifts on the
## floor, ice-pillar colonnade with glowing ice orbs, icicle fringed beams.
static func _variant_snow(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var accent: Color = env["accent"]
	var snow_mat := _mat(Color(0.88, 0.92, 0.98), 1.0)
	var ice_mat := _mat(Color(0.62, 0.78, 0.92), 0.4)
	var lights := 0
	_enclosed_walls(body, stats, env, snow_mat)
	# Snow drifts mounded against the wall bases.
	for i in range(14):
		var dx: float = rng.randf_range(env["rx0"], env["rx1"])
		var dz: float = env["rz0"] + 1.0 if i % 2 == 0 else env["rz1"] - 1.0
		var s := rng.randf_range(1.5, 3.5)
		_box(root, Vector3(dx, env["floor_y"] + s * 0.25, dz),
			Vector3(s, s * 0.5, s * 0.8), snow_mat)
	# Ice-pillar colonnade with glowing ice orbs.
	var n_pil: int = int(env["room_w"] / PILASTER_SPACING)
	for i in range(n_pil + 1):
		var px: float = env["rx0"] + i * PILASTER_SPACING
		if px > env["rx1"]:
			break
		for wz in [env["rz0"] + 0.7, env["rz1"] - 0.7]:
			var col_h: float = env["wall_h"] * 0.6
			_box(root, Vector3(px, env["floor_y"] + col_h / 2.0, wz),
				Vector3(0.9, col_h, 0.9), ice_mat)
			_box(root, Vector3(px, env["floor_y"] + col_h + 0.5, wz),
				Vector3(0.5, 1.0, 0.5), ice_mat)
			_box(root, Vector3(px, env["floor_y"] + col_h + 1.3, wz),
				Vector3(0.35, 0.35, 0.35), _emissive(accent))
			stats["pilasters"] = int(stats["pilasters"]) + 2
			stats["torches"] = int(stats["torches"]) + 2
			if i % 3 == 0:
				lights = _add_light(root,
					Vector3(px, env["floor_y"] + col_h + 1.5, wz),
					Color(0.6, 0.8, 1.0), 1.8, 8.0, lights)
	# Ice beams with hanging icicles.
	_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.4, env["mid_z"]),
		Vector3(env["room_w"], 0.8, 1.4), ice_mat)
	stats["beams"] = int(stats["beams"]) + 1
	var n_beams: int = int(env["room_d"] / BEAM_SPACING)
	for i in range(n_beams + 1):
		var bz: float = env["rz0"] + i * BEAM_SPACING
		if bz > env["rz1"]:
			break
		_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.4, bz),
			Vector3(env["room_w"], 0.7, 1.0), ice_mat)
		stats["beams"] = int(stats["beams"]) + 1
		for k in range(3):
			var ix: float = env["rx0"] + rng.randf_range(1.0, env["room_w"] - 1.0)
			# W4 PERF: icicle -> batched downward cone (shared mesh).
			var ih := rng.randf_range(0.7, 1.4)
			_batch_box(root, "conedn", Vector3(ix, env["ceil_y"] - ih / 2.0, bz),
				Vector3(0.32, ih, 0.32), ice_mat)
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"],
		env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## DESERT: a canyon basin -- ochre canyon walls with rim overhangs, tapered
## rock pillars, sand dunes and cacti on the floor, brazier-lit pergola
## beams overhead.
static func _variant_desert(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var accent: Color = env["accent"]
	var rock: StandardMaterial3D = _mat(env["stone"].darkened(0.1), 1.0)
	var sand: StandardMaterial3D = _mat(env["grass"], 1.0)
	var wood := _mat(Color(0.42, 0.30, 0.18), 0.95)
	var cactus_mat := _mat(Color(0.30, 0.55, 0.30), 0.9)
	var lights := 0
	_enclosed_walls(body, stats, env, rock)
	# Canyon rim overhangs jutting in from the top of the long walls.
	for wz_sign in [-1.0, 1.0]:
		var wz: float = env["rz0"] + 1.2 if wz_sign < 0.0 else env["rz1"] - 1.2
		_box(root, Vector3(env["mid_x"], env["ceil_y"] - 0.6, wz),
			Vector3(env["room_w"], 1.2, 3.0), rock)
		stats["beams"] = int(stats["beams"]) + 1
	# Pergola beams spanning the basin.
	for i in range(4):
		var bz: float = env["rz0"] + env["room_d"] * (0.15 + 0.23 * float(i))
		_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.3, bz),
			Vector3(env["room_w"] * 0.7, 0.5, 0.7), wood)
		stats["beams"] = int(stats["beams"]) + 1
	# Tapered rock pillars along the long walls.
	var n_pil: int = int(env["room_w"] / PILASTER_SPACING)
	for i in range(n_pil + 1):
		var px: float = env["rx0"] + i * PILASTER_SPACING
		if px > env["rx1"]:
			break
		for wz in [env["rz0"] + 0.8, env["rz1"] - 0.8]:
			var col_h: float = env["wall_h"] * 0.5
			_box(root, Vector3(px, env["floor_y"] + col_h * 0.3, wz),
				Vector3(1.6, col_h * 0.6, 1.6), rock)
			_box(root, Vector3(px, env["floor_y"] + col_h * 0.8, wz),
				Vector3(1.1, col_h * 0.5, 1.1), rock)
			stats["pilasters"] = int(stats["pilasters"]) + 2
	# Sand dunes + cacti scattered on the pit floor.
	for i in range(10):
		var dx: float = rng.randf_range(env["rx0"] + 2.0, env["rx1"] - 2.0)
		var dz: float = rng.randf_range(env["rz0"] + 2.0, env["rz1"] - 2.0)
		var s := rng.randf_range(2.0, 5.0)
		_box(root, Vector3(dx, env["floor_y"] + s * 0.12, dz),
			Vector3(s, s * 0.25, s * 0.7), sand)
		if i % 3 == 0:
			var h := rng.randf_range(1.4, 2.4)
			_box(root, Vector3(dx, env["floor_y"] + h / 2.0, dz),
				Vector3(0.45, h, 0.45), cactus_mat)
			_box(root, Vector3(dx + 0.45, env["floor_y"] + h * 0.6, dz),
				Vector3(0.5, 0.3, 0.3), cactus_mat)
	# Braziers: warm light posts flanking the route.
	for i in range(3):
		var bx: float = env["rx0"] + env["room_w"] * (0.25 + 0.25 * float(i))
		for wz in [env["rz0"] + 1.5, env["rz1"] - 1.5]:
			_box(root, Vector3(bx, env["floor_y"] + 1.0, wz),
				Vector3(0.5, 2.0, 0.5), wood)
			_box(root, Vector3(bx, env["floor_y"] + 2.2, wz),
				Vector3(0.4, 0.4, 0.4), _emissive(accent))
			stats["torches"] = int(stats["torches"]) + 2
			if i == 1:
				lights = _add_light(root, Vector3(bx, env["floor_y"] + 2.5, wz),
					Color(1.0, 0.65, 0.3), 2.2, 9.0, lights)
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"],
		env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## SPACE: a station interior -- dark hull walls with glowing strip lines and
## a starfield, hull-rib pilasters, girder ceiling, panel lights and
## asteroids drifting past the windows.
static func _variant_space(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var accent: Color = env["accent"]
	var hull: StandardMaterial3D = _mat(env["stone"].darkened(0.55), 0.8)
	var rib: StandardMaterial3D = _mat(env["stone"].darkened(0.35), 0.8)
	var star := _emissive(Color(0.95, 0.97, 1.0))
	var panel := _emissive(accent)
	var lights := 0
	_enclosed_walls(body, stats, env, hull)
	# Glowing strip lines + starfield on the inner wall faces.
	for wz in [env["rz0"] + 0.1, env["rz1"] - 0.1]:
		_box(root, Vector3(env["mid_x"], env["floor_y"] + env["wall_h"] * 0.55, wz),
			Vector3(env["room_w"], 0.15, 0.1), panel)
	for i in range(40):
		var sx: float = rng.randf_range(env["rx0"], env["rx1"])
		var sz: float = env["rz0"] + 0.05 if i % 2 == 0 else env["rz1"] - 0.05
		_box(root, Vector3(sx, env["floor_y"] + rng.randf_range(2.0, env["wall_h"] - 1.0), sz),
			Vector3(0.12, 0.12, 0.06), star)
	# Hull-rib pilasters with panel lights.
	var n_pil: int = int(env["room_w"] / PILASTER_SPACING)
	for i in range(n_pil + 1):
		var px: float = env["rx0"] + i * PILASTER_SPACING
		if px > env["rx1"]:
			break
		for wz in [env["rz0"] + 0.5, env["rz1"] - 0.5]:
			_box(root, Vector3(px, env["wall_cy"], wz),
				Vector3(0.8, env["wall_h"], 0.8), rib)
			_box(root, Vector3(px, env["floor_y"] + env["wall_h"] * 0.5, wz),
				Vector3(0.3, 0.6, 0.9), panel)
			stats["pilasters"] = int(stats["pilasters"]) + 2
			stats["torches"] = int(stats["torches"]) + 2
			if i % 3 == 0:
				lights = _add_light(root,
					Vector3(px, env["floor_y"] + env["wall_h"] * 0.5, wz),
					accent, 1.6, 8.0, lights)
	# Girder ceiling (solid, no skylights -- this is a pressurised hull).
	_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.5, env["mid_z"]),
		Vector3(env["room_w"], 1.0, env["room_d"]), hull)
	stats["beams"] = int(stats["beams"]) + 1
	var n_beams: int = int(env["room_d"] / BEAM_SPACING)
	for i in range(n_beams + 1):
		var bz: float = env["rz0"] + i * BEAM_SPACING
		if bz > env["rz1"]:
			break
		_box(root, Vector3(env["mid_x"], env["ceil_y"] - 0.3, bz),
			Vector3(env["room_w"], 0.6, 0.9), rib)
		stats["beams"] = int(stats["beams"]) + 1
	# Asteroids drifting past outside the hull.
	for i in range(8):
		var ax: float = rng.randf_range(env["rx0"] - 10.0, env["rx1"] + 10.0)
		var az: float = rng.randf_range(env["rz0"] - 10.0, env["rz1"] + 10.0)
		var s := rng.randf_range(1.0, 3.0)
		_box(root, Vector3(ax, env["floor_y"] + rng.randf_range(4.0, env["wall_h"]), az),
			Vector3(s, s * 0.8, s * 0.9), _mat(Color(0.25, 0.24, 0.28), 1.0))
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"],
		env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## CYBER: a neon megacity interior -- dark tower walls with vertical neon
## strips, glowing ceiling strips, neon-edged corner pillars and a light
## grid on the floor.
static func _variant_cyber(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var accent: Color = env["accent"]
	var magenta := Color(0.95, 0.20, 0.65)
	var dark: StandardMaterial3D = _mat(env["stone"].darkened(0.3), 0.9)
	var neon_a := _emissive(accent)
	var neon_b := _emissive(magenta)
	var lights := 0
	_enclosed_walls(body, stats, env, dark)
	# Vertical neon strips on the long walls, alternating cyan/magenta.
	var n_strips: int = int(env["room_w"] / 3.0)
	for i in range(n_strips + 1):
		var sx: float = env["rx0"] + i * 3.0
		if sx > env["rx1"]:
			break
		for wz in [env["rz0"] + 0.1, env["rz1"] - 0.1]:
			_box(root, Vector3(sx, env["wall_cy"], wz),
				Vector3(0.15, env["wall_h"] * 0.8, 0.1),
				neon_a if i % 2 == 0 else neon_b)
	# Neon-edged corner pillars.
	var n_pil: int = int(env["room_w"] / PILASTER_SPACING)
	for i in range(n_pil + 1):
		var px: float = env["rx0"] + i * PILASTER_SPACING
		if px > env["rx1"]:
			break
		for wz in [env["rz0"] + 0.6, env["rz1"] - 0.6]:
			_box(root, Vector3(px, env["wall_cy"], wz),
				Vector3(1.0, env["wall_h"], 1.0), dark)
			_box(root, Vector3(px, env["wall_cy"], wz),
				Vector3(1.1, env["wall_h"] * 0.9, 0.15),
				neon_b if i % 2 == 0 else neon_a)
			stats["pilasters"] = int(stats["pilasters"]) + 2
			stats["torches"] = int(stats["torches"]) + 2
			if i % 3 == 0:
				lights = _add_light(root,
					Vector3(px, env["floor_y"] + env["wall_h"] * 0.6, wz),
					accent if i % 2 == 0 else magenta, 1.8, 9.0, lights)
	# Neon ceiling strips.
	var n_beams: int = int(env["room_d"] / BEAM_SPACING)
	for i in range(n_beams + 1):
		var bz: float = env["rz0"] + i * BEAM_SPACING
		if bz > env["rz1"]:
			break
		_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.3, bz),
			Vector3(env["room_w"], 0.15, 0.3),
			neon_a if i % 2 == 0 else neon_b)
		stats["beams"] = int(stats["beams"]) + 1
	# Glowing floor grid lines.
	for i in range(5):
		var gx: float = env["rx0"] + env["room_w"] * (0.1 + 0.2 * float(i))
		_box(root, Vector3(gx, env["floor_y"] + 0.06, env["mid_z"]),
			Vector3(0.12, 0.05, env["room_d"]), neon_a)
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"],
		env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## ALPINE: a mountain pass -- rocky walls with snow caps, snow-crowned
## peaks rising beyond the rim, ridge overhangs and beacon fires on rock
## pillars under an open sky.
static func _variant_alpine(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var accent: Color = env["accent"]
	var rock: StandardMaterial3D = _mat(env["stone"].darkened(0.15), 1.0)
	var snow := _mat(Color(0.92, 0.95, 1.0), 1.0)
	var fire := _emissive(Color(1.0, 0.6, 0.25))
	var lights := 0
	_enclosed_walls(body, stats, env, rock)
	# Snow caps along the wall tops.
	for wz in [env["rz0"], env["rz1"]]:
		_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.1, wz),
			Vector3(env["room_w"] + 2.0, 0.4, 2.0), snow)
	# Snow-crowned peaks rising beyond the long walls (visible over the rim).
	for i in range(6):
		var px: float = env["rx0"] + env["room_w"] * rng.randf()
		var wz: float = env["rz0"] - 6.0 if i % 2 == 0 else env["rz1"] + 6.0
		var h: float = env["wall_h"] * rng.randf_range(0.9, 1.5)
		_box(root, Vector3(px, env["floor_y"] + h * 0.35, wz),
			Vector3(h * 0.9, h * 0.7, h * 0.7), rock)
		_box(root, Vector3(px, env["floor_y"] + h * 0.85, wz),
			Vector3(h * 0.45, h * 0.35, h * 0.4), snow)
		stats["pilasters"] = int(stats["pilasters"]) + 2
	# Ridge overhangs jutting from the wall tops.
	for i in range(4):
		var rx: float = env["rx0"] + env["room_w"] * (0.15 + 0.23 * float(i))
		for wz in [env["rz0"] + 1.0, env["rz1"] - 1.0]:
			_box(root, Vector3(rx, env["ceil_y"] - 1.0, wz),
				Vector3(4.0, 1.0, 2.5), rock)
			stats["beams"] = int(stats["beams"]) + 1
	# Beacon fires on rock pillars flanking the route.
	for i in range(3):
		var bx: float = env["rx0"] + env["room_w"] * (0.2 + 0.3 * float(i))
		for wz in [env["rz0"] + 1.2, env["rz1"] - 1.2]:
			var col_h: float = env["wall_h"] * 0.45
			_box(root, Vector3(bx, env["floor_y"] + col_h / 2.0, wz),
				Vector3(1.2, col_h, 1.2), rock)
			_box(root, Vector3(bx, env["floor_y"] + col_h + 0.3, wz),
				Vector3(0.5, 0.5, 0.5), fire)
			stats["pilasters"] = int(stats["pilasters"]) + 2
			stats["torches"] = int(stats["torches"]) + 2
			if i == 1:
				lights = _add_light(root,
					Vector3(bx, env["floor_y"] + col_h + 0.8, wz),
					Color(1.0, 0.62, 0.28), 2.2, 10.0, lights)
	# Snow patches on the pit floor.
	for i in range(8):
		var dx: float = rng.randf_range(env["rx0"], env["rx1"])
		var dz: float = rng.randf_range(env["rz0"], env["rz1"])
		var s := rng.randf_range(1.5, 4.0)
		_box(root, Vector3(dx, env["floor_y"] + 0.08, dz),
			Vector3(s, 0.15, s * 0.7), snow)
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"],
		env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## JUNGLE: a rainforest glade -- foliage walls, a leafy canopy ceiling with
## light gaps, tree-trunk pilasters with canopy crowns, hanging vines and
## glowing pods for light.
static func _variant_jungle(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var accent: Color = env["accent"]
	var leaf_wall := _mat(Color(0.16, 0.30, 0.14), 1.0)
	var trunk := _mat(Color(0.38, 0.26, 0.15), 0.95)
	var leaf := _mat(Color(0.22, 0.48, 0.20), 0.9)
	var pod := _emissive(accent)
	var lights := 0
	_enclosed_walls(body, stats, env, leaf_wall)
	# Leaf blobs clinging to the wall faces.
	for i in range(16):
		var lx: float = rng.randf_range(env["rx0"], env["rx1"])
		var lz: float = env["rz0"] + 0.3 if i % 2 == 0 else env["rz1"] - 0.3
		var s := rng.randf_range(1.0, 2.5)
		_box(root, Vector3(lx, env["floor_y"] + rng.randf_range(1.5, env["wall_h"] - 1.0), lz),
			Vector3(s, s * 0.7, 0.5), leaf)
	# Tree-trunk pilasters with canopy crowns.
	var n_pil: int = int(env["room_w"] / PILASTER_SPACING)
	for i in range(n_pil + 1):
		var px: float = env["rx0"] + i * PILASTER_SPACING
		if px > env["rx1"]:
			break
		for wz in [env["rz0"] + 1.0, env["rz1"] - 1.0]:
			var col_h: float = env["wall_h"] * 0.75
			_box(root, Vector3(px, env["floor_y"] + col_h / 2.0, wz),
				Vector3(0.9, col_h, 0.9), trunk)
			_box(root, Vector3(px, env["floor_y"] + col_h + 0.8, wz),
				Vector3(3.0, 1.6, 3.0), leaf)
			_box(root, Vector3(px, env["floor_y"] + col_h * 0.6, wz),
				Vector3(0.3, 0.3, 0.3), pod)
			stats["pilasters"] = int(stats["pilasters"]) + 2
			stats["torches"] = int(stats["torches"]) + 2
			if i % 3 == 0:
				lights = _add_light(root,
					Vector3(px, env["floor_y"] + col_h * 0.6, wz),
					Color(0.6, 1.0, 0.5), 1.6, 8.0, lights)
	# Canopy ceiling: leafy slabs with light gaps + branch beams.
	for i in range(3):
		var bz: float = env["rz0"] + env["room_d"] * (0.15 + 0.35 * float(i))
		_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.5, bz),
			Vector3(env["room_w"], 0.6, env["room_d"] * 0.22), leaf)
		stats["beams"] = int(stats["beams"]) + 1
	var n_beams: int = int(env["room_d"] / BEAM_SPACING)
	for i in range(n_beams + 1):
		var bz2: float = env["rz0"] + i * BEAM_SPACING
		if bz2 > env["rz1"]:
			break
		_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.2, bz2),
			Vector3(env["room_w"], 0.4, 0.6), trunk)
		stats["beams"] = int(stats["beams"]) + 1
	# Hanging vines.
	for i in range(12):
		var vx: float = rng.randf_range(env["rx0"], env["rx1"])
		var vz: float = rng.randf_range(env["rz0"], env["rz1"])
		var vh: float = rng.randf_range(2.0, env["wall_h"] * 0.5)
		_box(root, Vector3(vx, env["ceil_y"] - vh / 2.0, vz),
			Vector3(0.1, vh, 0.1), leaf)
	# Ferns on the pit floor.
	for i in range(10):
		var dx: float = rng.randf_range(env["rx0"], env["rx1"])
		var dz: float = rng.randf_range(env["rz0"], env["rz1"])
		_box(root, Vector3(dx, env["floor_y"] + 0.4, dz),
			Vector3(0.8, 0.8, 0.8), leaf)
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"],
		env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## GRANDHALL: a cathedral-scale hall -- very high coffered ceiling, grand
## colonnades with capitals, chandeliers hanging from the vault and an
## accent carpet runner down the middle.
static func _variant_grand_hall(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var accent: Color = env["accent"]
	var stone_mat: StandardMaterial3D = _mat(env["stone"], 0.9)
	var stone_dark: StandardMaterial3D = _mat(env["stone"].darkened(0.25), 0.95)
	var gold := _emissive(accent)
	var lights := 0
	# Very high ceiling: one extra CEIL_H above the standard shell height.
	var gh_ceil: float = env["ceil_y"] + CEIL_H
	var gh_env := env.duplicate()
	gh_env["ceil_y"] = gh_ceil
	gh_env["wall_h"] = gh_ceil - env["floor_y"]
	gh_env["wall_cy"] = env["floor_y"] + gh_env["wall_h"] / 2.0
	_enclosed_walls(body, stats, gh_env, stone_mat)
	# Grand colonnade: tall columns with base + capital, both sides.
	var n_pil: int = int(env["room_w"] / PILASTER_SPACING)
	for i in range(n_pil + 1):
		var px: float = env["rx0"] + i * PILASTER_SPACING
		if px > env["rx1"]:
			break
		for wz in [env["rz0"] + 1.2, env["rz1"] - 1.2]:
			_box(root, Vector3(px, env["floor_y"] + 0.5, wz),
				Vector3(1.8, 1.0, 1.8), stone_dark)
			_box(root, Vector3(px, env["floor_y"] + gh_env["wall_h"] * 0.45, wz),
				Vector3(1.2, gh_env["wall_h"] * 0.85, 1.2), stone_mat)
			_box(root, Vector3(px, gh_ceil - 1.0, wz),
				Vector3(1.8, 1.0, 1.8), stone_dark)
			stats["pilasters"] = int(stats["pilasters"]) + 2
			# Chandelier every other column pair.
			if i % 2 == 0:
				var cy := gh_ceil - 3.5
				_box(root, Vector3(px, gh_ceil - 1.8, wz),
					Vector3(0.12, 2.4, 0.12), stone_dark)
				_box(root, Vector3(px, cy, wz),
					Vector3(1.2, 0.5, 1.2), gold)
				_box(root, Vector3(px, cy - 0.5, wz),
					Vector3(0.6, 0.4, 0.6), gold)
				stats["torches"] = int(stats["torches"]) + 2
				lights = _add_light(root, Vector3(px, cy - 0.4, wz),
					Color(1.0, 0.85, 0.55), 2.4, 12.0, lights)
	# Cofferced ceiling: dense beam grid at the high vault.
	_box(root, Vector3(env["mid_x"] - env["room_w"] / 4.0, gh_ceil + 0.5, env["mid_z"]),
		Vector3(1.2, 1.0, env["room_d"]), stone_dark)
	_box(root, Vector3(env["mid_x"] + env["room_w"] / 4.0, gh_ceil + 0.5, env["mid_z"]),
		Vector3(1.2, 1.0, env["room_d"]), stone_dark)
	stats["beams"] = int(stats["beams"]) + 2
	var n_beams: int = int(env["room_d"] / (BEAM_SPACING / 2.0))
	for i in range(n_beams + 1):
		var bz: float = env["rz0"] + i * (BEAM_SPACING / 2.0)
		if bz > env["rz1"]:
			break
		_box(root, Vector3(env["mid_x"], gh_ceil + 0.4, bz),
			Vector3(env["room_w"], 0.8, 1.0), stone_dark)
		stats["beams"] = int(stats["beams"]) + 1
	# Accent carpet runner down the middle of the pit floor.
	_box(root, Vector3(env["mid_x"], env["floor_y"] + 0.06, env["mid_z"]),
		Vector3(2.5, 0.1, env["room_d"]), _mat(accent.darkened(0.45), 1.0))
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"],
		gh_ceil + 1.4)
	stats["ceil_y"] = gh_ceil
	stats["lights"] = lights
	return lights

## Flush recorded shell-dressing boxes under `root` into MultiMeshInstance3D
## children of a "ShellBatch" node (W4 PERF). Collision is never batched.
static func _flush_batch(root: Node3D) -> void:
	var key := root.get_instance_id()
	if not _batch.has(key):
		return
	var items: Array = _batch[key]["items"]
	_batch.erase(key)
	if items.is_empty():
		return
	var container := Node3D.new()
	container.name = "ShellBatch"
	root.add_child(container)
	var groups := {}
	for it0 in items:
		var mat0: StandardMaterial3D = it0["mat"]
		var gkey := String(it0["kind"]) + "|" + str(mat0.get_instance_id())
		if not groups.has(gkey):
			groups[gkey] = {"kind": String(it0["kind"]), "mat": mat0, "xf": []}
		(groups[gkey]["xf"] as Array).append(it0)
	for gk in groups:
		var g: Dictionary = groups[gk]
		var xf: Array = g["xf"]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		match String(g["kind"]):
			"conedn":
				mm.mesh = _cone_dn_mesh_get()
			_:
				mm.mesh = _box_mesh_get()
		mm.instance_count = xf.size()
		var i := 0
		for it0 in xf:
			mm.set_instance_transform(i, _scale_basis(it0["pos"], it0["size"]))
			i += 1
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = g["mat"]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		container.add_child(mmi)
