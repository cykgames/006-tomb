extends Area3D
## W10 projectile for gun / cannon weapons. Flies straight, checks enemies
## by distance each physics frame. Cannon (blast > 0) explodes on first hit
## or at end of life, damaging every enemy inside the blast radius.

var _dir := Vector3.ZERO
var _speed := 20.0
var _life := 1.0
var _dmg := 1
var _blast := 0.0
var _level: Node = null
var _dead := false
var _t := 0.0


func launch(level: Node, dir: Vector3, speed: float, life: float, dmg: int, blast: float) -> void:
	_level = level
	_dir = dir.normalized()
	_speed = speed
	_life = life
	_dmg = dmg
	_blast = blast


func _ready() -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.16 if _blast <= 0.0 else 0.3
	sm.height = sm.radius * 2.0
	sm.radial_segments = 8
	sm.rings = 6
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	if _blast <= 0.0:
		mat.albedo_color = Color(1.0, 0.9, 0.4)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.8, 0.3)
		mat.emission_energy_multiplier = 2.0
	else:
		mat.albedo_color = Color(0.2, 0.2, 0.22)
		mat.emission_enabled = true
		mat.emission = Color(0.9, 0.35, 0.1)
		mat.emission_energy_multiplier = 1.2
	mi.material_override = mat
	add_child(mi)
	var col := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.3
	col.shape = sh
	add_child(col)
	look_at(global_position + _dir, Vector3.UP)


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_t += delta
	_life -= delta
	if _life <= 0.0:
		_explode()
		return
	global_position += _dir * _speed * delta
	if _level == null or not is_instance_valid(_level):
		_explode()
		return
	var enemies: Array = _level.get("enemies")
	if enemies != null:
		for e in enemies:
			if not is_instance_valid(e):
				continue
			var r := 0.75 + 0.5 * float(e.get("scale_f"))
			if global_position.distance_to(e.global_position + Vector3(0, 0.7 * float(e.get("scale_f")), 0)) < r:
				e.hurt(_dmg, global_position)
				if _blast > 0.0:
					_explode()
				else:
					_dead = true
					queue_free()
				return


func _explode() -> void:
	if _dead:
		return
	_dead = true
	if _blast > 0.0 and _level != null and is_instance_valid(_level):
		var enemies: Array = _level.get("enemies")
		if enemies != null:
			for e in enemies:
				if not is_instance_valid(e):
					continue
				if global_position.distance_to(e.global_position) < _blast:
					e.hurt(_dmg, global_position)
		# Burst visual.
		var GlowFx := load("res://fx/glow_fx.gd")
		if GlowFx != null and GlowFx.has_method("particle3d_mat"):
			var p := CPUParticles3D.new()
			p.emitting = false
			p.one_shot = true
			p.amount = 18
			p.lifetime = 0.45
			p.explosiveness = 1.0
			p.direction = Vector3(0, 1, 0)
			p.spread = 180.0
			p.initial_velocity_min = 2.5
			p.initial_velocity_max = 6.0
			p.gravity = Vector3(0, -6, 0)
			p.scale_amount_min = 0.2
			p.scale_amount_max = 0.45
			p.mesh = GlowFx.quad_mesh()
			p.material_override = GlowFx.particle3d_mat(Color(1.0, 0.55, 0.15))
			add_child(p)
			p.restart()
			var tw := get_tree().create_timer(0.5)
			tw.timeout.connect(func() -> void: queue_free())
			return
	queue_free()