extends Area3D
## W10 chaser enemies: wild animals (wolf / boar), dinosaurs (raptor / trex),
## villains (bandit / mummy) and the mummy-lord boss. Area3D floaters that
## steer toward the player, snap to the floor with a down-ray, and damage on
## contact (Player.hurt guards headless / i-frames). Killed by weapons; may
## drop a health pack. Visuals are blocky creatures built from ONE shared
## unit box mesh (scaled per part) + colour-cached materials, so the unique
## mesh budget stays flat.

const TYPES := {
	"wolf":       {"hp": 1, "speed": 5.4, "dmg": 1, "scale": 0.9, "col": Color(0.36, 0.31, 0.27)},
	"boar":       {"hp": 2, "speed": 4.8, "dmg": 1, "scale": 1.0, "col": Color(0.32, 0.23, 0.16)},
	"raptor":     {"hp": 2, "speed": 5.8, "dmg": 1, "scale": 1.0, "col": Color(0.30, 0.44, 0.22)},
	"trex":       {"hp": 5, "speed": 3.6, "dmg": 1, "scale": 1.9, "col": Color(0.44, 0.27, 0.18)},
	"bandit":     {"hp": 2, "speed": 4.4, "dmg": 1, "scale": 1.0, "col": Color(0.26, 0.23, 0.32)},
	"mummy":      {"hp": 3, "speed": 3.2, "dmg": 1, "scale": 1.1, "col": Color(0.72, 0.66, 0.52)},
	"mummy_lord": {"hp": 8, "speed": 4.0, "dmg": 1, "scale": 2.3, "col": Color(0.66, 0.58, 0.42)},
}

const ACTIVATE_R := 20.0
const BOSS_ACTIVATE_R := 400.0   # boss hunts from across the chamber
const TOUCH_R := 1.35
const KNOCKBACK := 2.6
const ATK_CD := 0.9

var kind := "wolf"
var hp := 1
var speed := 4.0
var dmg := 1
var scale_f := 1.0
var is_boss := false
var active := false
var _dead := false
var _atk_cd := 0.0
var _player: Node3D = null
var _level: Node = null
var _visual: Node3D = null
var _t := 0.0
## W12: pre-activation patrol anchor + predator lunge flag.
var _home := Vector3.ZERO
var _patrol_phase := 0.0
var _is_predator := false

static var _box_mesh: BoxMesh = null
static var _mat_cache := {}


## Factory: create an enemy at `pos` (feet position) under `parent`.
static func spawn(parent: Node3D, kind_id: String, pos: Vector3, boss: bool = false) -> Node3D:
	var e := Area3D.new()
	e.set_script(load("res://Enemies.gd"))
	e.kind = kind_id
	e.is_boss = boss
	e.position = pos
	e.add_to_group("enemy")
	parent.add_child(e)
	return e


func _ready() -> void:
	var t: Dictionary = TYPES.get(kind, TYPES["wolf"])
	hp = int(t["hp"])
	speed = float(t["speed"])
	dmg = int(t["dmg"])
	scale_f = float(t["scale"])
	if is_boss:
		hp = int(hp * 1.5)
		speed += 0.4
		add_to_group("boss")
	_collision = CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.62 * scale_f
	_collision.shape = sh
	_collision.position = Vector3(0, 0.7 * scale_f, 0)
	add_child(_collision)
	_player = get_tree().get_first_node_in_group("player")
	_level = get_parent()
	_home = global_position
	_is_predator = is_boss or kind in ["raptor", "trex"]
	# NOTE: the level's _spawn_enemies_and_packs owns the `enemies` array;
	# do not append here (double-add would double-erase on death).
	body_entered.connect(_on_body_entered)
	_build_visual()
	monitorable = true


var _collision: CollisionShape3D


func _on_body_entered(body: Node3D) -> void:
	if _dead or _atk_cd > 0.0:
		return
	if body.is_in_group("player") and body.has_method("hurt"):
		_atk_cd = ATK_CD
		body.hurt(dmg, global_position)
		# Recoil: hop backwards so one touch is not a grind.
		if _player != null:
			var away := global_position - _player.global_position
			away.y = 0.0
			if away.length() > 0.1:
				global_position += away.normalized() * KNOCKBACK


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_t += delta
	_atk_cd = maxf(0.0, _atk_cd - delta)
	if _player == null or not is_instance_valid(_player):
		return
	var tp: Vector3 = _player.global_position
	var to := tp - global_position
	var flat := Vector2(to.x, to.z).length()
	if not active:
		var ar := BOSS_ACTIVATE_R if is_boss else ACTIVATE_R
		if flat < ar and absf(to.y) < 14.0:
			active = true
		else:
			# W12: idle patrol -- slow circle around the spawn anchor so
			# creatures read as alive before they engage (visual only;
			# activation radius / chase behaviour unchanged).
			_patrol_phase += delta * 0.9
			var target := _home + Vector3(cos(_patrol_phase) * 1.4, 0.0,
					sin(_patrol_phase) * 1.4)
			var d := Vector3(target.x - global_position.x, 0.0,
					target.z - global_position.z)
			if d.length() > 0.05:
				global_position += d.normalized() * minf(d.length(), 1.2 * delta)
			_snap_floor(delta)
			if _visual != null:
				_visual.position.y = absf(sin(_t * 9.0)) * 0.08 * scale_f
			return
	# Chase: steer straight at the player on XZ. W12: predators lunge
	# (1.45x) inside 6 m so close-range encounters feel dangerous.
	var spd := speed
	if _is_predator and flat < 6.0 and flat > TOUCH_R * 0.7:
		spd *= 1.45
	if flat > TOUCH_R * 0.7:
		var dir := Vector3(to.x, 0.0, to.z).normalized()
		global_position += dir * spd * delta
		if _visual != null:
			_visual.rotation.y = atan2(dir.x, dir.z) + PI
	_snap_floor(delta)
	# Gallop bob so creatures read as alive.
	if _visual != null:
		_visual.position.y = absf(sin(_t * 9.0)) * 0.08 * scale_f


## Floor snap: ray down, follow the pad surface (hover over small gaps).
func _snap_floor(delta: float) -> void:
	var sp := get_world_3d().direct_space_state
	var from := global_position + Vector3(0, 2.0, 0)
	var hit := sp.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -9.0, 0)))
	var want_y := global_position.y
	if not hit.is_empty():
		want_y = float(hit.position.y)
	global_position.y = move_toward(global_position.y, want_y, 10.0 * delta)


func hurt(d: int, _from: Vector3 = Vector3.ZERO) -> void:
	if _dead:
		return
	hp -= d
	# Death check FIRST: the cosmetic hit flash below must never be able to
	# abort it (a bad flash used to skip _die() -> unkillable enemy).
	if hp <= 0:
		_die()
		return
	# Hit flash: brief scale pulse. Part materials are shared/cached, so a
	# per-enemy tint would need material clones; a pulse reads just as well.
	_flash_t = 0.12


var _flash_t := 0.0


func _process(delta: float) -> void:
	if _flash_t > 0.0:
		_flash_t -= delta
		if _visual != null and is_instance_valid(_visual):
			var s := 1.0 + 0.18 * maxf(0.0, _flash_t / 0.12)
			_visual.scale = Vector3.ONE * scale_f * s
			if _flash_t <= 0.0:
				_visual.scale = Vector3.ONE * scale_f


func _die() -> void:
	_dead = true
	if _level != null and _level.get("enemies") != null:
		_level.enemies.erase(self)
	# Death burst (shared glow quad, additive).
	var GlowFx := load("res://fx/glow_fx.gd")
	if GlowFx != null and GlowFx.has_method("particle3d_mat"):
		var p := CPUParticles3D.new()
		p.emitting = false
		p.one_shot = true
		p.amount = 14
		p.lifetime = 0.5
		p.explosiveness = 1.0
		p.direction = Vector3(0, 1, 0)
		p.spread = 180.0
		p.initial_velocity_min = 1.5
		p.initial_velocity_max = 3.5
		p.gravity = Vector3(0, -5, 0)
		p.scale_amount_min = 0.14
		p.scale_amount_max = 0.3
		p.mesh = GlowFx.quad_mesh()
		p.material_override = GlowFx.particle3d_mat(Color(1.0, 0.5, 0.3))
		p.position = Vector3(0, 0.7 * scale_f, 0)
		add_child(p)
		p.restart()
	# 35% chance to drop a health pack where it fell.
	if randf() < 0.35 and _level != null:
		var HP := load("res://HealthPack.gd")
		if HP != null:
			HP.spawn(_level as Node3D, global_position + Vector3(0, 0.5, 0))
	var tw := get_tree().create_timer(0.55)
	tw.timeout.connect(func() -> void: queue_free())


## Blocky creature built from one shared unit box mesh, scaled per part.
func _build_visual() -> void:
	if _box_mesh == null:
		_box_mesh = BoxMesh.new()
		_box_mesh.size = Vector3.ONE
	_visual = Node3D.new()
	_visual.scale = Vector3.ONE * scale_f
	add_child(_visual)
	var col: Color = TYPES[kind]["col"]
	match kind:
		"wolf", "boar":
			_part(Vector3(0, 0.62, 0), Vector3(0.42, 0.40, 0.95), col)
			_part(Vector3(0, 0.78, -0.62), Vector3(0.30, 0.30, 0.34), col.darkened(0.15))
			_part(Vector3(0, 0.72, -0.86), Vector3(0.16, 0.14, 0.20), col.darkened(0.35))   # snout
			_part(Vector3(-0.16, 0.94, -0.56), Vector3(0.08, 0.16, 0.06), col.darkened(0.1)) # ear
			_part(Vector3(0.16, 0.94, -0.56), Vector3(0.08, 0.16, 0.06), col.darkened(0.1))
			_part(Vector3(0, 0.70, 0.58), Vector3(0.10, 0.10, 0.30), col.darkened(0.2))     # tail
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					_part(Vector3(0.24 * sx, 0.22, 0.32 * sz), Vector3(0.13, 0.44, 0.13), col.darkened(0.3))
			if kind == "boar":
				_part(Vector3(-0.12, 0.70, -0.94), Vector3(0.05, 0.16, 0.05), Color(0.9, 0.88, 0.8))
				_part(Vector3(0.12, 0.70, -0.94), Vector3(0.05, 0.16, 0.05), Color(0.9, 0.88, 0.8))
		"raptor", "trex":
			_part(Vector3(0, 0.85, 0.1), Vector3(0.40, 0.44, 0.85), col)
			_part(Vector3(0, 1.18, -0.42), Vector3(0.24, 0.26, 0.55), col)                  # neck
			_part(Vector3(0, 1.30, -0.78), Vector3(0.30, 0.30, 0.52), col.darkened(0.1))    # head
			_part(Vector3(0, 1.22, -1.08), Vector3(0.22, 0.14, 0.16), col.darkened(0.3))    # jaw
			_part(Vector3(0, 0.80, 0.78), Vector3(0.14, 0.14, 0.75), col.darkened(0.15))    # tail
			_part(Vector3(-0.10, 1.38, -0.98), Vector3(0.06, 0.06, 0.06), Color(0.95, 0.85, 0.2))
			_part(Vector3(0.10, 1.38, -0.98), Vector3(0.06, 0.06, 0.06), Color(0.95, 0.85, 0.2))
			for sx in [-1.0, 1.0]:
				_part(Vector3(0.22 * sx, 0.42, 0.12), Vector3(0.16, 0.85, 0.20), col.darkened(0.25))  # leg
				_part(Vector3(0.22 * sx, 0.06, -0.02), Vector3(0.18, 0.12, 0.42), col.darkened(0.35)) # foot
				_part(Vector3(0.26 * sx, 0.95, -0.18), Vector3(0.08, 0.30, 0.08), col.darkened(0.3))  # arm
		"bandit":
			_part(Vector3(0, 1.05, 0), Vector3(0.44, 0.62, 0.26), col)                       # torso
			_part(Vector3(0, 1.52, 0), Vector3(0.30, 0.30, 0.28), Color(0.62, 0.45, 0.32))   # head
			_part(Vector3(0, 1.62, -0.02), Vector3(0.32, 0.12, 0.30), Color(0.65, 0.12, 0.12)) # bandana
			_part(Vector3(-0.30, 1.02, 0), Vector3(0.12, 0.55, 0.12), col.darkened(0.2))
			_part(Vector3(0.30, 1.02, 0), Vector3(0.12, 0.55, 0.12), col.darkened(0.2))
			_part(Vector3(-0.12, 0.37, 0), Vector3(0.14, 0.74, 0.16), Color(0.15, 0.14, 0.18))
			_part(Vector3(0.12, 0.37, 0), Vector3(0.14, 0.74, 0.16), Color(0.15, 0.14, 0.18))
			_part(Vector3(0.34, 0.85, -0.18), Vector3(0.06, 0.06, 0.34), Color(0.5, 0.52, 0.55))  # blade
		"mummy", "mummy_lord":
			_part(Vector3(0, 1.05, 0), Vector3(0.44, 0.62, 0.26), col)
			_part(Vector3(0, 1.52, 0), Vector3(0.30, 0.30, 0.28), col.lightened(0.08))
			_part(Vector3(0, 1.05, 0), Vector3(0.46, 0.10, 0.28), col.darkened(0.18))        # wrap stripe
			_part(Vector3(0, 1.30, 0), Vector3(0.46, 0.08, 0.28), col.darkened(0.18))
			_part(Vector3(-0.30, 1.02, 0), Vector3(0.12, 0.55, 0.12), col.darkened(0.1))
			_part(Vector3(0.30, 1.02, 0), Vector3(0.12, 0.55, 0.12), col.darkened(0.1))
			_part(Vector3(-0.12, 0.37, 0), Vector3(0.14, 0.74, 0.16), col.darkened(0.12))
			_part(Vector3(0.12, 0.37, 0), Vector3(0.14, 0.74, 0.16), col.darkened(0.12))
			_part(Vector3(-0.07, 1.55, -0.15), Vector3(0.06, 0.05, 0.03), Color(0.9, 0.2, 0.1), 0.5, true)
			_part(Vector3(0.07, 1.55, -0.15), Vector3(0.06, 0.05, 0.03), Color(0.9, 0.2, 0.1), 0.5, true)
			if kind == "mummy_lord":
				_part(Vector3(0, 1.74, 0), Vector3(0.34, 0.12, 0.32), Color(0.85, 0.68, 0.2), 0.35, false, 0.6)
				_part(Vector3(0, 1.86, -0.10), Vector3(0.08, 0.16, 0.08), Color(0.85, 0.68, 0.2), 0.35, false, 0.6)


func _part(pos: Vector3, size: Vector3, col: Color, rough := 0.85, emis := false, emis_mult := 1.0) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _box_mesh
	mi.position = pos
	mi.scale = size
	mi.material_override = _emat(col, rough, emis, emis_mult)
	_visual.add_child(mi)


static func _emat(col: Color, rough: float, emis: bool, emis_mult: float) -> StandardMaterial3D:
	var k := "%s|%s|%s|%s" % [col, rough, emis, emis_mult]
	if _mat_cache.has(k):
		return _mat_cache[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if emis:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emis_mult
	_mat_cache[k] = m
	return m