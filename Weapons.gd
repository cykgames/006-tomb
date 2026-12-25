extends RefCounted
## W10 weapon table + fire helper. Three weapons: knife (fast melee arc),
## gun (single-target projectile), cannon (slow explosive shell). The HUD
## weapon button cycles them; the attack button calls Player.attack().

const WEAPONS := [
	{"id": "knife",  "glyph": "K",  "cd": 0.30, "melee": true,  "range": 2.8, "dmg": 1},
	{"id": "gun",    "glyph": "G",  "cd": 0.42, "melee": false, "speed": 26.0, "life": 0.9, "dmg": 1, "blast": 0.0},
	{"id": "cannon", "glyph": "C",  "cd": 1.25, "melee": false, "speed": 15.0, "life": 1.3, "dmg": 3, "blast": 3.4},
]


static func fire(level: Node, origin: Vector3, dir: Vector3, w: Dictionary) -> void:
	var p := Area3D.new()
	p.set_script(load("res://Projectile.gd"))
	p.position = origin
	# launch() BEFORE add_child: _ready() picks the mesh from _blast, and
	# add_child fires _ready synchronously.
	p.launch(level, dir, float(w["speed"]), float(w["life"]), int(w["dmg"]), float(w.get("blast", 0.0)))
	level.add_child(p)