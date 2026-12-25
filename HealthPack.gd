extends Area3D
## W10 health pack: white box with a red cross, bobs and spins. Touching it
## heals the player 1 HP (capped). Enemies have a 35% chance to drop one;
## levels also place a few along the route.

static var _box_mesh: BoxMesh = null
static var _mat_white: StandardMaterial3D = null
static var _mat_red: StandardMaterial3D = null

var _t := randf() * TAU
var _taken := false


static func spawn(parent: Node3D, pos: Vector3) -> void:
	var p := Area3D.new()
	p.set_script(load("res://HealthPack.gd"))
	p.position = pos
	parent.add_child(p)


func _ready() -> void:
	if _box_mesh == null:
		_box_mesh = BoxMesh.new()
		_box_mesh.size = Vector3.ONE
		if _mat_white == null:
			_mat_white = StandardMaterial3D.new()
			_mat_white.albedo_color = Color(0.92, 0.92, 0.90)
			_mat_white.roughness = 0.4
			_mat_white.emission_enabled = true
			_mat_white.emission = Color(0.35, 0.35, 0.35)
			_mat_red = StandardMaterial3D.new()
			_mat_red.albedo_color = Color(0.85, 0.12, 0.12)
			_mat_red.roughness = 0.4
			_mat_red.emission_enabled = true
			_mat_red.emission = Color(0.5, 0.05, 0.05)
	var col := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.7
	col.shape = sh
	add_child(col)
	add_to_group("healthpack")
	var vis := Node3D.new()
	vis.name = "Vis"
	add_child(vis)
	_box(vis, Vector3(0.46, 0.46, 0.46), _mat_white)
	_box(vis, Vector3(0.34, 0.12, 0.48), _mat_red)
	_box(vis, Vector3(0.12, 0.34, 0.48), _mat_red)
	body_entered.connect(_on_body_entered)
	monitoring = true


func _box(parent: Node3D, size: Vector3, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _box_mesh
	mi.scale = size
	mi.material_override = mat
	parent.add_child(mi)


func _process(delta: float) -> void:
	if _taken:
		return
	_t += delta
	rotate_y(delta * 2.0)
	position.y += sin(_t * 2.4) * 0.0025


func _on_body_entered(body: Node3D) -> void:
	if _taken:
		return
	if body.is_in_group("player") and body.has_method("heal"):
		if body.heal(1):
			_taken = true
			visible = false
			set_deferred("monitoring", false)
			set_deferred("monitorable", false)
			queue_free()