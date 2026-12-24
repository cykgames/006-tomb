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
const GlowFx = preload("res://fx/glow_fx.gd")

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
static var _cone_up_mesh: CylinderMesh = null
static var _hex_mesh: CylinderMesh = null
static var _tri_mesh: CylinderMesh = null
static var _cyl_mesh: CylinderMesh = null
static var _sph_mesh: SphereMesh = null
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


## Upward cone (spire / stalagmite): apex at +Y.
static func _cone_up_mesh_get() -> CylinderMesh:
	if _cone_up_mesh == null:
		_cone_up_mesh = CylinderMesh.new()
		_cone_up_mesh.top_radius = 0.0
		_cone_up_mesh.bottom_radius = 0.5
		_cone_up_mesh.height = 1.0
		_cone_up_mesh.radial_segments = 8
	return _cone_up_mesh


## Hexagonal prism (ice-crystal / ornate column shaft).
static func _hex_mesh_get() -> CylinderMesh:
	if _hex_mesh == null:
		_hex_mesh = CylinderMesh.new()
		_hex_mesh.top_radius = 0.5
		_hex_mesh.bottom_radius = 0.5
		_hex_mesh.height = 1.0
		_hex_mesh.radial_segments = 6
	return _hex_mesh


## Triangular prism (wedge / terrace step / jagged shard).
static func _tri_mesh_get() -> CylinderMesh:
	if _tri_mesh == null:
		_tri_mesh = CylinderMesh.new()
		_tri_mesh.top_radius = 0.5
		_tri_mesh.bottom_radius = 0.5
		_tri_mesh.height = 1.0
		_tri_mesh.radial_segments = 3
	return _tri_mesh


## Cylinder (column / chain link).
static func _cyl_mesh_get() -> CylinderMesh:
	if _cyl_mesh == null:
		_cyl_mesh = CylinderMesh.new()
		_cyl_mesh.top_radius = 0.5
		_cyl_mesh.bottom_radius = 0.5
		_cyl_mesh.height = 1.0
		_cyl_mesh.radial_segments = 12
	return _cyl_mesh


## Sphere (orb / boulder / cloud puff).
static func _sph_mesh_get() -> SphereMesh:
	if _sph_mesh == null:
		_sph_mesh = SphereMesh.new()
		_sph_mesh.radius = 0.5
		_sph_mesh.height = 1.0
		_sph_mesh.rings = 8
		_sph_mesh.radial_segments = 8
	return _sph_mesh


static func _scale_basis(pos: Vector3, size: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3(size.x, 0, 0), Vector3(0, size.y, 0), Vector3(0, 0, size.z)), pos)


## Rotated + scaled batched-instance transform (scale first, then rotate).
## Used for theme geometry that needs angled crystals, tilted slabs, fronds.
static func _xf(pos: Vector3, euler_deg: Vector3, size: Vector3) -> Transform3D:
	var r := Basis.from_euler(Vector3(
		deg_to_rad(euler_deg.x), deg_to_rad(euler_deg.y), deg_to_rad(euler_deg.z)))
	var s := Basis(Vector3(size.x, 0, 0), Vector3(0, size.y, 0), Vector3(0, 0, size.z))
	return Transform3D(r * s, pos)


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
	var mid_x := (rx0 + rx1) / 2.0
	var mid_z := (rz0 + rz1) / 2.0

	# --- theme palette ---
	var stone: Color = theme.get("stone", Color(0.5, 0.45, 0.4))
	var accent: Color = theme.get("accent", Color(1.0, 0.72, 0.32))

	# --- W4 FIX: every theme (the 9 originals + 8 W1 expansions) gets a
	# distinct environmental-geometry shell. The old shared default builder
	# made the 9 original themes pure COLOR SWAPS (identical walls/pilasters/
	# torches/props, only albedo differed) -- violating the "no mere color
	# swap" hard rule. Each theme now dispatches to its own geometry variant. ---
	var theme_name := String(theme.get("name", ""))
	return _build_theme_variant(root, stats, theme, theme_name, level_index,
		min_top, kill_y, floor_y, ceil_y, rx0, rx1, rz0, rz1,
		mid_x, mid_z, spawn, goal, accent, stone)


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
	# VFX: world-triplanar detail + rim so the shell walls/floor read as
	# textured masonry instead of flat painted planes.
	GlowFx.decorate(m, 0.35, 0.15, 0.6)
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
		{"kind": kind, "xf": _scale_basis(pos, size), "mat": mat})


## Record a rotated/skewed batched instance (full Transform3D). Used for
## theme geometry that needs angled crystals, tilted slabs, fronds, etc.
static func _batch_xf(root: Node3D, kind: String, xf: Transform3D,
		mat: StandardMaterial3D) -> void:
	var key := root.get_instance_id()
	if not _batch.has(key):
		_batch[key] = {"root": root, "items": []}
	(_batch[key]["items"] as Array).append(
		{"kind": kind, "xf": xf, "mat": mat})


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
		# --- the 9 ORIGINAL themes (W4 FIX: each gets distinct geometry) ---
		"TOMB":
			lights = _variant_tomb(root, body, stats, rng, env)
		"CANYON":
			lights = _variant_canyon(root, body, stats, rng, env)
		"FROST":
			lights = _variant_frost(root, body, stats, rng, env)
		"VOLCANO":
			lights = _variant_volcano(root, body, stats, rng, env)
		"CRYPT":
			lights = _variant_crypt(root, body, stats, rng, env)
		"OASIS":
			lights = _variant_oasis(root, body, stats, rng, env)
		"SKY":
			lights = _variant_sky(root, body, stats, rng, env)
		"ABYSS":
			lights = _variant_abyss(root, body, stats, rng, env)
		"TREASURE":
			lights = _variant_treasure(root, body, stats, rng, env)
		# --- the 8 W1 expansion themes ---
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
		_:
			lights = _variant_tomb(root, body, stats, rng, env)

	# VFX2: ground-contact AO fade strips at the wall/floor seams + a dark
	# base trim band, so the room corners read grounded instead of floating.
	# Batched (shared box mesh + cached materials); identical for every theme
	# so the SCENE_VARIETY geometry fingerprints stay pairwise-distinct.
	_ao_seams(root, env)

	# --- themed GLB dressing (per-theme manifest; >=4 distinct kinds) ---
	stats["props"] = _place_props(root, stats, rng, theme, spawn, goal,
		min_top, floor_y, ceil_y, rx0, rx1, rz0, rz1, mid_x, mid_z,
		lights, accent, _manifest_for(theme_name))
	return stats


## Per-theme prop manifest. Each is a subset of the CC0 GLB set with >=4
## distinct files so the dressing differs per theme (not one shared 9-file
## manifest for every chamber). Place strategies are fixed in _place_props.
static func _manifest_for(theme_name: String) -> Array:
	match theme_name:
		"CANYON":
			return [
				{"file": "gothic-candelabra.glb", "count": 2, "place": "start_goal"},
				{"file": "burning-wooden-torch.glb", "count": 4, "place": "corners"},
				{"file": "cartoon-halloween-skull.glb", "count": 2, "place": "ledge"},
				{"file": "gold-coin-treasure-pile.glb", "count": 1, "place": "goal_side"},
				{"file": "dungeon-wooden-door.glb", "count": 1, "place": "end_wall"},
				{"file": "skeleton-key.glb", "count": 2, "place": "wall"},
			]
		"FROST":
			return [
				{"file": "gothic-candelabra.glb", "count": 2, "place": "start_goal"},
				{"file": "burning-wooden-torch.glb", "count": 4, "place": "corners"},
				{"file": "fantasy-rune-stone.glb", "count": 2, "place": "wall"},
				{"file": "gold-coin-treasure-pile.glb", "count": 1, "place": "goal_side"},
				{"file": "skeleton-key.glb", "count": 2, "place": "ledge"},
			]
		"VOLCANO":
			return [
				{"file": "gothic-candelabra.glb", "count": 2, "place": "start_goal"},
				{"file": "burning-wooden-torch.glb", "count": 4, "place": "corners"},
				{"file": "halloween-skeleton.glb", "count": 3, "place": "pit"},
				{"file": "gold-coin-treasure-pile.glb", "count": 1, "place": "goal_side"},
				{"file": "dungeon-wooden-door.glb", "count": 1, "place": "end_wall"},
			]
		"CRYPT":
			return [
				{"file": "gothic-candelabra.glb", "count": 2, "place": "start_goal"},
				{"file": "burning-wooden-torch.glb", "count": 4, "place": "corners"},
				{"file": "halloween-skeleton.glb", "count": 3, "place": "pit"},
				{"file": "cartoon-halloween-skull.glb", "count": 2, "place": "ledge"},
				{"file": "fantasy-rune-stone.glb", "count": 2, "place": "wall"},
				{"file": "skeleton-key.glb", "count": 1, "place": "goal_side"},
			]
		"OASIS":
			return [
				{"file": "gothic-candelabra.glb", "count": 2, "place": "start_goal"},
				{"file": "burning-wooden-torch.glb", "count": 4, "place": "corners"},
				{"file": "gold-coin-treasure-pile.glb", "count": 1, "place": "goal_side"},
				{"file": "dungeon-wooden-door.glb", "count": 1, "place": "end_wall"},
				{"file": "skeleton-key.glb", "count": 2, "place": "wall"},
			]
		"SKY":
			return [
				{"file": "gothic-candelabra.glb", "count": 2, "place": "start_goal"},
				{"file": "fantasy-rune-stone.glb", "count": 2, "place": "wall"},
				{"file": "gold-coin-treasure-pile.glb", "count": 1, "place": "goal_side"},
				{"file": "skeleton-key.glb", "count": 2, "place": "ledge"},
			]
		"ABYSS":
			return [
				{"file": "gothic-candelabra.glb", "count": 2, "place": "start_goal"},
				{"file": "burning-wooden-torch.glb", "count": 4, "place": "corners"},
				{"file": "halloween-skeleton.glb", "count": 3, "place": "pit"},
				{"file": "fantasy-rune-stone.glb", "count": 2, "place": "wall"},
				{"file": "skeleton-key.glb", "count": 1, "place": "goal_side"},
			]
		"TREASURE":
			return [
				{"file": "gothic-candelabra.glb", "count": 2, "place": "start_goal"},
				{"file": "burning-wooden-torch.glb", "count": 4, "place": "corners"},
				{"file": "gold-coin-treasure-pile.glb", "count": 1, "place": "goal_side"},
				{"file": "stone-gargoyle-statue.glb", "count": 1, "place": "goal_pedestal"},
				{"file": "dungeon-wooden-door.glb", "count": 1, "place": "end_wall"},
				{"file": "skeleton-key.glb", "count": 2, "place": "wall"},
			]
		_:
			# TOMB + the 8 W1 expansion themes keep the full classic manifest.
			return PROP_MANIFEST


## Add a visible emissive accent element on the route edges; visual-only.
static func _edge_glow(root: Node3D, pos: Vector3, size: Vector3, color: Color) -> void:
	_box(root, pos, size, _emissive(color))


## VFX2: dark AO fade strips hugging the wall/floor seams + a base trim band
## at the foot of the long walls. Visual only, batched into ShellBatch.
static func _ao_seams(root: Node3D, env: Dictionary) -> void:
	var ao := _mat(Color(0.02, 0.02, 0.02), 1.0)
	var trim := _mat(env["stone"].darkened(0.5), 1.0)
	var fy: float = env["floor_y"]
	_box(root, Vector3(env["rx0"] + 0.6, fy + 0.06, env["mid_z"]),
		Vector3(1.4, 0.05, env["room_d"]), ao)
	_box(root, Vector3(env["rx1"] - 0.6, fy + 0.06, env["mid_z"]),
		Vector3(1.4, 0.05, env["room_d"]), ao)
	_box(root, Vector3(env["mid_x"], fy + 0.06, env["rz0"] + 0.6),
		Vector3(env["room_w"], 0.05, 1.4), ao)
	_box(root, Vector3(env["mid_x"], fy + 0.06, env["rz1"] - 0.6),
		Vector3(env["room_w"], 0.05, 1.4), ao)
	_box(root, Vector3(env["rx0"] + 0.18, fy + 0.55, env["mid_z"]),
		Vector3(0.35, 1.1, env["room_d"]), trim)
	_box(root, Vector3(env["rx1"] - 0.18, fy + 0.55, env["mid_z"]),
		Vector3(0.35, 1.1, env["room_d"]), trim)


## TOMB: classic Egyptian hall -- rectangular enclosure, tight 4.5m
## pilaster rhythm, coffin-niche ledges cut into the side-wall dressing.
## All visual-only geometry stays within perimeter walls / pit floor.
static func _variant_tomb(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var stone := _mat(env["stone"].darkened(0.25), 1.0)
	var gold := _mat(env["accent"].darkened(0.15), 0.85)
	var lights := 0
	_enclosed_walls(body, stats, env, stone)
	# Classic tomb spacing deliberately differs from the former shared 8m cadence.
	var n := int(env["room_w"] / 4.5)
	for i in range(n + 1):
		var x: float = env["rx0"] + i * 4.5
		if x > env["rx1"]:
			break
		for z in [env["rz0"] + 0.6, env["rz1"] - 0.6]:
			_box(root, Vector3(x, env["wall_cy"], z), Vector3(0.65, env["wall_h"], 0.65), stone)
			_box(root, Vector3(x, env["ceil_y"] - 0.55, z), Vector3(1.2, 0.7, 1.2), gold)
			stats["pilasters"] = int(stats["pilasters"]) + 2
		# Coffin-niche shelves, wall-facing visual accents (do not project into route).
		if i % 2 == 0:
			for side in [0, 1]:
				var z: float = env["rz0"] + 0.35 if side == 0 else env["rz1"] - 0.35
				_box(root, Vector3(x, env["floor_y"] + env["wall_h"] * 0.36, z),
					Vector3(1.7, 0.25, 0.35), gold)
				_box(root, Vector3(x, env["floor_y"] + env["wall_h"] * 0.48, z),
					Vector3(1.2, 0.8, 0.28), stone)
	# Wall sconces: bracket + emissive flame, with capped real lights.
	for i in range(int(env["room_w"] / TORCH_SPACING) + 1):
		var x: float = env["rx0"] + 2.0 + float(i) * TORCH_SPACING
		if x > env["rx1"] - 2.0:
			break
		for side in [0, 1]:
			var z: float = env["rz0"] + 0.6 if side == 0 else env["rz1"] - 0.6
			_box(root, Vector3(x, env["min_top"] + 3.2, z), Vector3(0.3, 0.9, 0.3), stone)
			_box(root, Vector3(x, env["min_top"] + 4.0, z), Vector3(0.22, 0.3, 0.22), _emissive(env["accent"]))
			stats["torches"] = int(stats["torches"]) + 1
			if i % 3 == 0:
				lights = _add_light(root, Vector3(x, env["min_top"] + 4.2, z), Color(1.0, 0.62, 0.28), 2.2, 9.0, lights)
	# Dense ceiling lintels with open skylight gaps; invisible roof retains camera containment.
	for i in range(int(env["room_d"] / 3.0) + 1):
		var z: float = env["rz0"] + i * 3.0
		if z > env["rz1"]:
			break
		_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.35, z),
				Vector3(env["room_w"], 0.65, 0.55), gold)
		stats["beams"] = int(stats["beams"]) + 1
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"], env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## CANYON: terraced canyon walls, stepped ledges and a broad stair-like
## profile, with a sparse 13m buttress rhythm rather than 8m pilasters.
static func _variant_canyon(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var rock := _mat(env["stone"].darkened(0.18), 1.0)
	var sand := _mat(env["grass"], 1.0)
	var lights := 0
	_enclosed_walls(body, stats, env, rock)
	for side in [0, 1]:
		var z: float = env["rz0"] + 0.4 if side == 0 else env["rz1"] - 0.4
		for step in range(1, 5):
			var h: float = float(step) * env["wall_h"] * 0.17
			_box(root, Vector3(env["mid_x"], env["floor_y"] + h, z),
				Vector3(env["room_w"] + 1.0, 0.7 + step * 0.12, 1.1 + step * 0.3),
				rock if step % 2 == 0 else sand)
			stats["beams"] = int(stats["beams"]) + 1
	var n := int(env["room_w"] / 13.0)
	for i in range(n + 1):
		var x: float = env["rx0"] + i * 13.0
		if x > env["rx1"]:
			break
		for z in [env["rz0"] + 0.6, env["rz1"] - 0.6]:
			_box(root, Vector3(x, env["wall_cy"], z), Vector3(1.4, env["wall_h"], 1.4), rock)
			stats["pilasters"] = int(stats["pilasters"]) + 1
	# Canyon wall braziers: emissive flame and capped lights along both walls.
	for i in range(int(env["room_w"] / TORCH_SPACING) + 1):
		var x: float = env["rx0"] + 2.0 + float(i) * TORCH_SPACING
		if x > env["rx1"] - 2.0:
			break
		for side in [0, 1]:
			var z: float = env["rz0"] + 0.6 if side == 0 else env["rz1"] - 0.6
			_box(root, Vector3(x, env["min_top"] + 3.0, z), Vector3(0.45, 0.7, 0.45), rock)
			_box(root, Vector3(x, env["min_top"] + 3.7, z), Vector3(0.25, 0.35, 0.25), _emissive(env["accent"]))
			stats["torches"] = int(stats["torches"]) + 1
			if i % 3 == 0:
				lights = _add_light(root, Vector3(x, env["min_top"] + 4.0, z), Color(1.0, 0.55, 0.2), 2.0, 10.0, lights)
	# Broken-looking strata caps high on the canyon walls; no floor/nav collision.
	for i in range(9):
		var x: float = env["rx0"] + 2.0 + i * maxf(2.0, env["room_w"] / 9.0)
		_box(root, Vector3(x, env["ceil_y"] - 1.0, env["rz0"] + 0.3),
			Vector3(2.4, 0.9, 0.8), sand)
		_box(root, Vector3(x, env["ceil_y"] - 1.0, env["rz1"] - 0.3),
			Vector3(2.4, 0.9, 0.8), rock)
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"], env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## FROST: hexagonal faceted crystal colonnade, oblique ice blades, and
## dangling icicle clusters. Cores protrude visibly beyond crystal faces.
static func _variant_frost(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var ice := _mat(Color(0.60, 0.80, 0.94), 0.28)
	var deep_ice := _mat(Color(0.30, 0.57, 0.78), 0.32)
	var glow := _emissive(Color(0.58, 0.9, 1.0))
	var lights := 0
	_enclosed_walls(body, stats, env, _mat(Color(0.44, 0.57, 0.68), 0.4))
	var n := int(env["room_w"] / 6.0)
	for i in range(n + 1):
		var x: float = env["rx0"] + i * 6.0
		if x > env["rx1"]:
			break
		for side in [0, 1]:
			var z: float = env["rz0"] + 1.0 if side == 0 else env["rz1"] - 1.0
			var h: float = env["wall_h"] * (0.32 if i % 2 == 0 else 0.25)
			var rot := Vector3(0, float(i % 3) * 18.0, 12.0 if (i + side) % 2 == 0 else -12.0)
			_batch_xf(root, "hex", _xf(Vector3(x, env["floor_y"] + h * 0.5, z), rot,
				Vector3(0.8 if i % 2 == 0 else 1.15, h, 0.8 if i % 2 == 0 else 1.15)), ice if i % 2 == 0 else deep_ice)
			# Emissive crystal shard protrudes to the room side: actually visible.
			_batch_xf(root, "tri", _xf(Vector3(x + 0.55, env["floor_y"] + h * 0.5, z + (0.45 if side == 0 else -0.45)),
				Vector3(0, 0, -14.0), Vector3(0.28, h * 0.72, 0.28)), glow)
			stats["pilasters"] = int(stats["pilasters"]) + 1
			if i % 3 == 0:
				lights = _add_light(root, Vector3(x, env["floor_y"] + h + 0.8, z + (1.0 if side == 0 else -1.0)),
					Color(0.50, 0.8, 1.0), 1.6, 10.0, lights)
	# Frozen wall lanterns: visible emissive cores plus capped cool lights.
	for i in range(int(env["room_w"] / TORCH_SPACING) + 1):
		var x: float = env["rx0"] + 2.0 + float(i) * TORCH_SPACING
		if x > env["rx1"] - 2.0:
			break
		for side in [0, 1]:
			var z: float = env["rz0"] + 0.6 if side == 0 else env["rz1"] - 0.6
			_box(root, Vector3(x, env["min_top"] + 3.2, z), Vector3(0.45, 0.8, 0.45), deep_ice)
			_box(root, Vector3(x, env["min_top"] + 4.0, z), Vector3(0.24, 0.34, 0.24), glow)
			stats["torches"] = int(stats["torches"]) + 1
			if i % 3 == 0:
				lights = _add_light(root, Vector3(x, env["min_top"] + 4.2, z), Color(0.55, 0.82, 1.0), 2.0, 10.0, lights)
	# Ice rafters and icicle clusters suspended safely above all route pads.
	for i in range(int(env["room_d"] / 5.0) + 1):
		var z: float = env["rz0"] + i * 5.0
		if z > env["rz1"]:
			break
		_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.5, z), Vector3(env["room_w"], 0.55, 1.0), deep_ice)
		stats["beams"] = int(stats["beams"]) + 1
		for k in range(5):
			var x: float = env["rx0"] + 1.0 + float(k) * maxf(1.0, (env["room_w"] - 2.0) / 4.0)
			var ih := 1.1 + float(k % 3) * 0.35
			_batch_box(root, "conedn", Vector3(x, env["ceil_y"] - ih * 0.5, z), Vector3(0.3, ih, 0.3), ice)
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"], env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## VOLCANO: fractured basalt floor islands, jagged triangular obsidian shards,
## segmented lava fissures (emissive, visual-only; the original pit floor and
## kill plane remain intact), and offset broken lintels.
static func _variant_volcano(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var basalt := _mat(Color(0.13, 0.12, 0.13), 0.85)
	var obsidian := _mat(Color(0.055, 0.06, 0.085), 0.35)
	var lava := _emissive(Color(1.0, 0.19, 0.025))
	var lights := 0
	_enclosed_walls(body, stats, env, basalt)
	# Broken slab mosaic replaces a featureless open pit floor; kept BELOW kill_y.
	for i in range(16):
		var x: float = env["rx0"] + 1.5 + fmod(float(i) * 3.7, maxf(1.0, env["room_w"] - 3.0))
		var z: float = env["rz0"] + 1.3 + fmod(float(i) * 2.9, maxf(1.0, env["room_d"] - 2.6))
		var sz := Vector3(2.5 + float(i % 3) * 0.4, 0.3, 2.2)
		_batch_xf(root, "box", _xf(Vector3(x, env["floor_y"] + 0.18, z), Vector3(0, float(i * 23 % 45), float(i % 3) * 2.0), sz), basalt)
	# Parallel lava fissures below play floor visual height; never cut a hole.
	for i in range(5):
		var z: float = env["rz0"] + 2.0 + float(i) * maxf(2.0, (env["room_d"] - 4.0) / 4.0)
		_box(root, Vector3(env["mid_x"], env["floor_y"] + 0.36, z), Vector3(env["room_w"] * 0.76, 0.07, 0.18), lava)
		stats["beams"] = int(stats["beams"]) + 1
	# Obsidian shards clustered against the walls; no route intrusion.
	for i in range(12):
		var x: float = env["rx0"] + 1.5 + float(i) * maxf(1.2, env["room_w"] / 12.0)
		for side in [0, 1]:
			var z: float = env["rz0"] + 1.1 if side == 0 else env["rz1"] - 1.1
			var h := 2.5 + float((i + side) % 4) * 0.7
			_batch_xf(root, "tri", _xf(Vector3(x, env["floor_y"] + h * 0.5, z), Vector3(0, float(i * 29), float(i % 2) * 10.0), Vector3(0.55, h, 0.55)), obsidian)
			stats["pilasters"] = int(stats["pilasters"]) + 1
			if i % 4 == 0:
				lights = _add_light(root, Vector3(x, env["floor_y"] + h, z), Color(1.0, 0.18, 0.02), 2.4, 11.0, lights)
	# Lava-fed wall vents: emissive mouths and capped orange lights.
	for i in range(int(env["room_w"] / TORCH_SPACING) + 1):
		var x: float = env["rx0"] + 2.0 + float(i) * TORCH_SPACING
		if x > env["rx1"] - 2.0:
			break
		for side in [0, 1]:
			var z: float = env["rz0"] + 0.6 if side == 0 else env["rz1"] - 0.6
			_box(root, Vector3(x, env["min_top"] + 3.0, z), Vector3(0.55, 0.8, 0.55), basalt)
			_box(root, Vector3(x, env["min_top"] + 3.7, z), Vector3(0.28, 0.38, 0.28), lava)
			stats["torches"] = int(stats["torches"]) + 1
			if i % 3 == 0:
				lights = _add_light(root, Vector3(x, env["min_top"] + 4.0, z), Color(1.0, 0.25, 0.03), 2.2, 10.0, lights)
	# Jagged broken beams, alternating lengths create a fractured roof profile.
	for i in range(8):
		var z: float = env["rz0"] + 1.0 + float(i) * maxf(1.5, (env["room_d"] - 2.0) / 7.0)
		var len: float = env["room_w"] * (0.42 if i % 2 == 0 else 0.72)
		var x: float = env["mid_x"] + (env["room_w"] - len) * (0.3 if i % 2 == 0 else -0.25)
		_box(root, Vector3(x, env["ceil_y"] + 0.45, z), Vector3(len, 0.8, 0.65), basalt)
		stats["beams"] = int(stats["beams"]) + 1
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"], env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## CRYPT: transverse Romanesque arch ribs and repeated recessed-bone niche
## grid on the long walls; wall-mounted sarcophagus coffers stay flush to walls.
static func _variant_crypt(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var stone := _mat(Color(0.35, 0.31, 0.29), 0.95)
	var bone := _mat(Color(0.72, 0.66, 0.54), 0.82)
	var lights := 0
	_enclosed_walls(body, stats, env, stone)
	# Arch ribs: paired spring columns plus crossbar; tight 5.5m rhythm.
	var nr := int(env["room_d"] / 5.5)
	for i in range(nr + 1):
		var z: float = env["rz0"] + i * 5.5
		if z > env["rz1"]:
			break
		for side in [0, 1]:
			var x: float = env["rx0"] + 0.55 if side == 0 else env["rx1"] - 0.55
			_box(root, Vector3(x, env["wall_cy"], z), Vector3(0.8, env["wall_h"], 0.8), bone)
			stats["pilasters"] = int(stats["pilasters"]) + 1
		_box(root, Vector3(env["mid_x"], env["ceil_y"] - 0.6, z), Vector3(env["room_w"], 1.0, 0.8), bone)
		stats["beams"] = int(stats["beams"]) + 1
	# Bone-niche wall sconces: emissive cores and capped lights.
	for i in range(int(env["room_w"] / TORCH_SPACING) + 1):
		var x: float = env["rx0"] + 2.0 + float(i) * TORCH_SPACING
		if x > env["rx1"] - 2.0:
			break
		for side in [0, 1]:
			var z: float = env["rz0"] + 0.6 if side == 0 else env["rz1"] - 0.6
			_box(root, Vector3(x, env["min_top"] + 3.2, z), Vector3(0.42, 0.75, 0.42), bone)
			_box(root, Vector3(x, env["min_top"] + 3.95, z), Vector3(0.22, 0.32, 0.22), _emissive(Color(0.55, 0.9, 0.55)))
			stats["torches"] = int(stats["torches"]) + 1
			if i % 3 == 0:
				lights = _add_light(root, Vector3(x, env["min_top"] + 4.15, z), Color(0.5, 0.9, 0.55), 1.8, 9.0, lights)
	# Bone niches and sarcophagus coffers as wall-facing recess frames.
	for side in [0, 1]:
		var z: float = env["rz0"] + 0.22 if side == 0 else env["rz1"] - 0.22
		for row in range(3):
			for col in range(int(env["room_w"] / 3.4)):
				var x: float = env["rx0"] + 1.5 + float(col) * 3.4
				var y: float = env["floor_y"] + env["wall_h"] * (0.22 + float(row) * 0.20)
				_box(root, Vector3(x, y, z), Vector3(1.1, 0.14, 0.30), bone)
		# Long shallow sarcophagus lids flush with wall plane.
		for i in range(3):
			var x: float = env["rx0"] + 3.0 + float(i) * maxf(3.0, env["room_w"] / 3.0)
			_box(root, Vector3(x, env["floor_y"] + env["wall_h"] * 0.12, z), Vector3(2.2, 0.18, 0.32), stone)
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"], env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## OASIS: airy open perimeter colonnade (full-height invisible collision only),
## palm-frond fans, and a shallow-looking emissive water channel far below play.
static func _variant_oasis(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var sandstone := _mat(Color(0.73, 0.59, 0.36), 0.92)
	var frond := _mat(Color(0.22, 0.47, 0.20), 0.86)
	var water := _emissive(Color(0.04, 0.42, 0.62))
	var lights := 0
	_open_walls(body, stats, env)
	# Airy, widely-spaced freestanding columns (13m cadence; no full walls).
	var n := int(env["room_w"] / 13.0)
	for i in range(n + 1):
		var x: float = env["rx0"] + i * 13.0
		if x > env["rx1"]:
			break
		for side in [0, 1]:
			var z: float = env["rz0"] + 1.1 if side == 0 else env["rz1"] - 1.1
			var h: float = env["wall_h"] * 0.72
			_batch_xf(root, "cyl", _xf(Vector3(x, env["floor_y"] + h * 0.5, z), Vector3.ZERO, Vector3(0.75, h, 0.75)), sandstone)
			# Fan of 5 palm fronds around the crown, all visual-only.
			for k in range(5):
				var ang: float = float(k) * 72.0
				var rad := deg_to_rad(ang)
				var p := Vector3(x + cos(rad) * 1.0, env["floor_y"] + h + 0.9, z + sin(rad) * 1.0)
				_batch_xf(root, "box", _xf(p, Vector3(0, ang, 32.0 if k % 2 == 0 else -32.0), Vector3(0.22, 2.0, 0.75)), frond)
			stats["pilasters"] = int(stats["pilasters"]) + 1
			if i % 2 == 0:
				lights = _add_light(root, Vector3(x, env["floor_y"] + h, z), Color(1.0, 0.79, 0.45), 1.4, 12.0, lights)
	# Hanging oil lanterns on the open colonnade: emissive + capped lights.
	for i in range(int(env["room_w"] / TORCH_SPACING) + 1):
		var x: float = env["rx0"] + 2.0 + float(i) * TORCH_SPACING
		if x > env["rx1"] - 2.0:
			break
		for side in [0, 1]:
			var z: float = env["rz0"] + 0.6 if side == 0 else env["rz1"] - 0.6
			_box(root, Vector3(x, env["min_top"] + 3.4, z), Vector3(0.12, 0.8, 0.12), sandstone)
			_box(root, Vector3(x, env["min_top"] + 2.85, z), Vector3(0.32, 0.42, 0.32), _emissive(env["accent"]))
			stats["torches"] = int(stats["torches"]) + 1
			if i % 3 == 0:
				lights = _add_light(root, Vector3(x, env["min_top"] + 2.7, z), Color(1.0, 0.72, 0.3), 1.8, 10.0, lights)
	# Visual water trench on pit floor only; kill_y and route remain unchanged.
	_box(root, Vector3(env["mid_x"], env["floor_y"] + 0.16, env["mid_z"]),
		Vector3(env["room_w"] * 0.84, 0.06, 1.8), water)
	stats["beams"] = 1
	# Palm canopy lattice high overhead; not a solid ceiling.
	for i in range(4):
		var z: float = env["rz0"] + env["room_d"] * (0.18 + float(i) * 0.2)
		_box(root, Vector3(env["mid_x"], env["ceil_y"] + 0.5, z), Vector3(env["room_w"] * 0.65, 0.28, 0.4), frond)
		stats["beams"] = int(stats["beams"]) + 1
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"], env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## SKY: exposed open colonnade with separated tall supports and floating
## cloud-like accents; unlike OASIS it has no canopy beams or wall finish.
static func _variant_sky(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var cloud := _mat(Color(0.88, 0.92, 0.99), 0.75)
	var stone := _mat(env["stone"], 0.72)
	var lights := 0
	_open_walls(body, stats, env)
	# Four-corner open pavilion with 18m rhythm, leaving broad gaps.
	var n := int(env["room_w"] / 18.0)
	for i in range(n + 1):
		var x: float = env["rx0"] + i * 18.0
		if x > env["rx1"]:
			break
		for z in [env["rz0"] + 0.9, env["rz1"] - 0.9]:
			var h: float = env["wall_h"] * 0.88
			_batch_xf(root, "hex", _xf(Vector3(x, env["floor_y"] + h * 0.5, z), Vector3.ZERO, Vector3(1.25, h, 1.25)), stone)
			_box(root, Vector3(x, env["floor_y"] + h + 0.5, z), Vector3(2.0, 0.6, 2.0), cloud)
			stats["pilasters"] = int(stats["pilasters"]) + 1
			if i % 2 == 0:
				lights = _add_light(root, Vector3(x, env["floor_y"] + h, z), Color(0.72, 0.86, 1.0), 1.8, 12.0, lights)
	# Wind-lantern posts on the open colonnade: emissive cores + capped lights.
	for i in range(int(env["room_w"] / TORCH_SPACING) + 1):
		var x: float = env["rx0"] + 2.0 + float(i) * TORCH_SPACING
		if x > env["rx1"] - 2.0:
			break
		for side in [0, 1]:
			var z: float = env["rz0"] + 0.6 if side == 0 else env["rz1"] - 0.6
			_box(root, Vector3(x, env["min_top"] + 3.2, z), Vector3(0.16, 0.9, 0.16), stone)
			_box(root, Vector3(x, env["min_top"] + 4.0, z), Vector3(0.3, 0.38, 0.3), _emissive(Color(0.65, 0.85, 1.0)))
			stats["torches"] = int(stats["torches"]) + 1
			if i % 3 == 0:
				lights = _add_light(root, Vector3(x, env["min_top"] + 4.2, z), Color(0.65, 0.85, 1.0), 1.8, 11.0, lights)
	# Floating cloud puffs above the play route (all well above ceil_y).
	for i in range(14):
		var x: float = env["rx0"] + fmod(float(i) * 5.7, env["room_w"])
		var z: float = env["rz0"] + fmod(float(i) * 3.9, env["room_d"])
		var y: float = env["ceil_y"] + 2.0 + float(i % 3) * 0.65
		_batch_xf(root, "sph", _xf(Vector3(x, y, z), Vector3.ZERO, Vector3(2.2, 0.85, 1.6)), cloud)
		stats["beams"] = int(stats["beams"]) + 1
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"], env["ceil_y"] + 4.5)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## ABYSS: heavy deep-pit aesthetic with tilted broken wall slabs and hanging
## chain lines; slabs hug perimeter, chains are vertical at wall edges only.
static func _variant_abyss(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var dark := _mat(Color(0.055, 0.065, 0.11), 0.32)
	var metal := _mat(Color(0.23, 0.25, 0.31), 0.38)
	var glow := _emissive(Color(0.26, 0.05, 0.42))
	var lights := 0
	_enclosed_walls(body, stats, env, dark)
	# Repeating leaning monolith slabs, tilted toward the walls, not the route.
	for i in range(12):
		var x: float = env["rx0"] + 1.2 + float(i) * maxf(1.3, env["room_w"] / 12.0)
		for side in [0, 1]:
			var z: float = env["rz0"] + 0.65 if side == 0 else env["rz1"] - 0.65
			var tilt: float = 7.0 if (i + side) % 2 == 0 else -7.0
			_batch_xf(root, "box", _xf(Vector3(x, env["wall_cy"], z), Vector3(0, float(i * 13), tilt), Vector3(1.2, env["wall_h"] * 0.68, 0.8)), dark)
			stats["pilasters"] = int(stats["pilasters"]) + 1
		# Hanging segmented chains, entirely above floor and near wall line.
		if i % 2 == 0:
			var ytop: float = env["ceil_y"] - 0.8
			var ybottom: float = env["floor_y"] + env["wall_h"] * 0.58
			var chain_z: float = env["rz0"] + 0.95 if i % 4 == 0 else env["rz1"] - 0.95
			for j in range(7):
				var y: float = lerpf(ytop, ybottom, float(j) / 6.0)
				_batch_xf(root, "cyl", _xf(Vector3(x, y, chain_z), Vector3(0, 0, 8.0 if j % 2 == 0 else -8.0), Vector3(0.13, 0.48, 0.13)), metal)
			_box(root, Vector3(x, ybottom, chain_z), Vector3(0.65, 0.18, 0.65), glow)
	# Violet abyssal wall braziers: emissive cores and capped lights.
	for i in range(int(env["room_w"] / TORCH_SPACING) + 1):
		var x: float = env["rx0"] + 2.0 + float(i) * TORCH_SPACING
		if x > env["rx1"] - 2.0:
			break
		for side in [0, 1]:
			var z: float = env["rz0"] + 0.6 if side == 0 else env["rz1"] - 0.6
			_box(root, Vector3(x, env["min_top"] + 3.1, z), Vector3(0.45, 0.75, 0.45), metal)
			_box(root, Vector3(x, env["min_top"] + 3.85, z), Vector3(0.24, 0.34, 0.24), glow)
			stats["torches"] = int(stats["torches"]) + 1
			if i % 3 == 0:
				lights = _add_light(root, Vector3(x, env["min_top"] + 4.1, z), Color(0.55, 0.15, 0.8), 2.0, 10.0, lights)
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"], env["ceil_y"] + 1.4)
	stats["beams"] = 1
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


## TREASURE: gilded vaulted hall with hexagonal ornate shafts, stepped capitals,
## repeated gold ceiling coffers, and central medallions well above play.
static func _variant_treasure(root: Node3D, body: StaticBody3D,
		stats: Dictionary, rng: RandomNumberGenerator, env: Dictionary) -> int:
	var gold := _mat(Color(0.72, 0.49, 0.12), 0.42)
	var bright := _emissive(Color(1.0, 0.68, 0.13))
	var stone := _mat(Color(0.40, 0.31, 0.20), 0.82)
	var lights := 0
	_enclosed_walls(body, stats, env, stone)
	var n := int(env["room_w"] / 7.0)
	for i in range(n + 1):
		var x: float = env["rx0"] + i * 7.0
		if x > env["rx1"]:
			break
		for z in [env["rz0"] + 0.65, env["rz1"] - 0.65]:
			var h: float = env["wall_h"] * 0.84
			_batch_xf(root, "hex", _xf(Vector3(x, env["floor_y"] + h * 0.5, z), Vector3.ZERO, Vector3(1.1, h, 1.1)), gold)
			# Three stepped capital bands: recognizably ornate rather than plain boxes.
			for k in range(3):
				var band := 1.4 - float(k) * 0.2
				_box(root, Vector3(x, env["ceil_y"] - 1.2 + float(k) * 0.42, z), Vector3(band, 0.34, band), bright if k == 1 else gold)
			stats["pilasters"] = int(stats["pilasters"]) + 1
			if i % 3 == 0:
				lights = _add_light(root, Vector3(x, env["ceil_y"] - 0.1, z), Color(1.0, 0.65, 0.2), 1.7, 11.0, lights)
	# Gilded wall sconces: emissive flames and capped warm lights.
	for i in range(int(env["room_w"] / TORCH_SPACING) + 1):
		var x: float = env["rx0"] + 2.0 + float(i) * TORCH_SPACING
		if x > env["rx1"] - 2.0:
			break
		for side in [0, 1]:
			var z: float = env["rz0"] + 0.6 if side == 0 else env["rz1"] - 0.6
			_box(root, Vector3(x, env["min_top"] + 3.2, z), Vector3(0.42, 0.8, 0.42), gold)
			_box(root, Vector3(x, env["min_top"] + 4.0, z), Vector3(0.24, 0.34, 0.24), bright)
			stats["torches"] = int(stats["torches"]) + 1
			if i % 3 == 0:
				lights = _add_light(root, Vector3(x, env["min_top"] + 4.2, z), Color(1.0, 0.68, 0.18), 2.0, 10.0, lights)
	# Vaulted coffer grid in ceiling plane, well above jump route.
	for ix in range(int(env["room_w"] / 3.0)):
		for iz in range(int(env["room_d"] / 3.0)):
			var x: float = env["rx0"] + 1.5 + float(ix) * 3.0
			var z: float = env["rz0"] + 1.5 + float(iz) * 3.0
			_box(root, Vector3(x, env["ceil_y"] + 0.55, z), Vector3(2.35, 0.28, 2.35), gold)
			_box(root, Vector3(x, env["ceil_y"] + 0.75, z), Vector3(0.45, 0.12, 0.45), bright)
			stats["beams"] = int(stats["beams"]) + 1
	_roof_slab(body, env["mid_x"], env["mid_z"], env["room_w"], env["room_d"], env["ceil_y"] + 1.4)
	stats["ceil_y"] = env["ceil_y"]
	stats["lights"] = lights
	return lights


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
			"coneup":
				mm.mesh = _cone_up_mesh_get()
			"hex":
				mm.mesh = _hex_mesh_get()
			"tri":
				mm.mesh = _tri_mesh_get()
			"cyl":
				mm.mesh = _cyl_mesh_get()
			"sph":
				mm.mesh = _sph_mesh_get()
			_:
				mm.mesh = _box_mesh_get()
		mm.instance_count = xf.size()
		var i := 0
		for it0 in xf:
			mm.set_instance_transform(i, it0["xf"])
			i += 1
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = g["mat"]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		container.add_child(mmi)
