extends Node
## W4 polish test for 006-tomb (TEST-FIRST RED->GREEN, mirrors 002-obby
## w3_polish_test structure + 001-parkour w2_polish_test SCRIPT_PARSE gate).
##
## Sections:
##   SCRIPT_PARSE    -- all 12 game scripts load() + can_instantiate() (real
##                      parse; a parse error fails here, not string matching)
##   PERF_MULTIMESH  -- build all 30 chambers: MultiMesh batching exists and
##                      unique MeshInstance3D meshes < 2500 (baseline 4047)
##   PARTICLE_BUDGET -- PARTICLE_BUDGET constant exists in the particle-spawning
##                      script; spawned particles per chamber <= budget
##   VISUAL          -- HUD vignette + course-progress element; per-chamber rim
##                      lights + emissive trim on theme props/shell dressing
##   SCENE_VARIETY   -- per-theme prop builders produce DIFFERENT geometry
##                      (distinct batched instance counts across themes)
##   APK_EXCLUDE     -- export_presets.cfg exclude_filter non-empty and covers
##                      tools, docs, tests, build
##
## Run: godot --headless --path . res://tools/w4_polish_test.tscn
## Prints W4_OK/W4_FAIL per assertion, then W4_PASS or W4_FAIL count=N.

const SCRIPTS := [
	"res://Audio.gd", "res://CameraRig.gd", "res://Coin.gd", "res://Game.gd",
	"res://HUD.gd", "res://InteriorShell.gd", "res://Joystick.gd",
	"res://JumpButton.gd", "res://LevelGen.gd", "res://LevelSelect.gd",
	"res://Main.gd", "res://Player.gd",
]
const MESH_MAX := 2500
const LEVEL_COUNT := 30

var _fails := 0

# Per-level runtime tallies (filled by _sec_perf_multimesh).
var _mesh_ids := {}
var _mat_ids := {}
var _node_total := 0
var _mmi_total := 0
var _mmi_inst_total := 0
var _build_ms: Array = []
var _particle_worst := 0
var _particle_worst_lvl := -1
var _rim_levels := 0
var _emissive_dressing_levels := 0
var _mmi_inst_per_level: Array = []


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("W4_OK: ", what)
	else:
		_fails += 1
		print("W4_FAIL: ", what)


func _src(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


func _ready() -> void:
	Game.test_no_save = true
	_sec_script_parse()
	await _sec_perf_multimesh()
	_sec_particle_budget()
	_sec_visual()
	_sec_scene_variety()
	_sec_apk_exclude()
	if _fails == 0:
		print("W4_PASS")
	else:
		print("W4_FAIL count=%d" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)


## ---------------------------------------------------------- SCRIPT_PARSE ----

func _sec_script_parse() -> void:
	for path in SCRIPTS:
		var sc: Script = load(path)
		_expect(sc != null and sc.can_instantiate(),
			"SCRIPT_PARSE %s parses (can_instantiate)" % path.get_file())


## -------------------------------------------------------- PERF_MULTIMESH ----

func _under_dressing(n: Node) -> bool:
	var p := n.get_parent()
	while p != null:
		var pn := String(p.name)
		if pn == "ThemeProps" or pn == "ShellDressing" or pn == "ShellBatch":
			return true
		p = p.get_parent()
	return false


func _sec_perf_multimesh() -> void:
	var lg_script: Script = load("res://LevelGen.gd")
	var total_ms := 0.0
	var worst_ms := 0.0
	for lvl in range(LEVEL_COUNT):
		Game.level_index = lvl
		var lg := Node3D.new()
		lg.set_script(lg_script)
		var t0 := Time.get_ticks_usec()
		add_child(lg)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		await get_tree().process_frame
		_build_ms.append(ms)
		total_ms += ms
		worst_ms = maxf(worst_ms, ms)
		# Walk the tree: nodes, unique meshes, materials, MultiMesh, particles,
		# rim lights, emissive dressing.
		var stack: Array[Node] = [lg]
		var lvl_meshes := {}
		var lvl_mmi := 0
		var lvl_mmi_inst := 0
		var lvl_particles := 0
		var lvl_nodes := 0
		var lvl_rim := 0
		var lvl_emissive := 0
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			lvl_nodes += 1
			if n is MeshInstance3D:
				var mi := n as MeshInstance3D
				if mi.mesh != null:
					lvl_meshes[mi.mesh.get_instance_id()] = true
				var mo: Material = mi.material_override
				if mo is StandardMaterial3D and (mo as StandardMaterial3D).emission_enabled \
						and _under_dressing(n):
					lvl_emissive += 1
			elif n is MultiMeshInstance3D:
				var mmi := n as MultiMeshInstance3D
				lvl_mmi += 1
				if mmi.multimesh != null:
					lvl_mmi_inst += mmi.multimesh.instance_count
					if mmi.multimesh.mesh != null:
						lvl_meshes[mmi.multimesh.mesh.get_instance_id()] = true
				var mo2: Material = mmi.material_override
				if mo2 is StandardMaterial3D and (mo2 as StandardMaterial3D).emission_enabled \
						and _under_dressing(n):
					lvl_emissive += 1
			elif n is OmniLight3D or n is SpotLight3D:
				if n.name.begins_with("RimLight"):
					lvl_rim += 1
			elif n is GPUParticles3D:
				lvl_particles += (n as GPUParticles3D).amount
			elif n is CPUParticles3D:
				lvl_particles += (n as CPUParticles3D).amount
			for c in n.get_children():
				stack.push_back(c)
		# Materials: overrides + ArrayMesh surface materials (report only).
		var mstack: Array[Node] = [lg]
		while not mstack.is_empty():
			var mn: Node = mstack.pop_back()
			if mn is MeshInstance3D:
				var mmi2 := mn as MeshInstance3D
				if mmi2.material_override != null:
					_mat_ids[mmi2.material_override.get_instance_id()] = true
				if mmi2.mesh is ArrayMesh:
					var smat := (mmi2.mesh as ArrayMesh).surface_get_material(0)
					if smat != null:
						_mat_ids[smat.get_instance_id()] = true
			for c in mn.get_children():
				mstack.push_back(c)
		for k in lvl_meshes:
			_mesh_ids[k] = true
		_node_total += lvl_nodes
		_mmi_total += lvl_mmi
		_mmi_inst_total += lvl_mmi_inst
		_mmi_inst_per_level.append(lvl_mmi_inst)
		if lvl_particles > _particle_worst:
			_particle_worst = lvl_particles
			_particle_worst_lvl = lvl
		if lvl_rim > 0:
			_rim_levels += 1
		if lvl_emissive > 0:
			_emissive_dressing_levels += 1
		remove_child(lg)
		lg.free()
	_expect(_mmi_total > 0,
		"PERF_MULTIMESH MultiMesh batching exists (MMI=%d instances=%d)"
		% [_mmi_total, _mmi_inst_total])
	_expect(_mesh_ids.size() < MESH_MAX,
		"PERF_MULTIMESH unique MESHES < %d (got %d)" % [MESH_MAX, _mesh_ids.size()])
	var avg_ms := total_ms / float(LEVEL_COUNT)
	print("PROBE NODES=%d MESHES=%d MATS=%d MULTIMESH=%d BUILDMS_AVG=%.2fms WORST=%.2fms (%d chambers)"
		% [_node_total, _mesh_ids.size(), _mat_ids.size(), _mmi_total,
		avg_ms, worst_ms, LEVEL_COUNT])


## ------------------------------------------------------- PARTICLE_BUDGET ----

func _sec_particle_budget() -> void:
	var lg_script: Script = load("res://LevelGen.gd")
	var budget_var: Variant = lg_script.get("PARTICLE_BUDGET")
	_expect(budget_var != null, "PARTICLE_BUDGET constant exists in LevelGen.gd")
	if budget_var == null:
		return
	var budget := int(budget_var)
	_expect(_particle_worst <= budget,
		"PARTICLE_BUDGET spawned particles <= %d (worst L%d: %d)"
		% [budget, _particle_worst_lvl, _particle_worst])


## ---------------------------------------------------------------- VISUAL ----

func _sec_visual() -> void:
	var hud := _src("res://HUD.gd")
	_expect(hud.contains("_vignette") and hud.contains("GradientTexture2D"),
		"VISUAL HUD radial vignette (GradientTexture2D) exists")
	_expect(hud.contains("_progress"),
		"VISUAL HUD course-progress element exists")
	_expect(_rim_levels >= LEVEL_COUNT,
		"VISUAL rim lights in every chamber (got %d/%d)" % [_rim_levels, LEVEL_COUNT])
	_expect(_emissive_dressing_levels >= 10,
		"VISUAL emissive trim on theme props/shell dressing (levels=%d)"
		% _emissive_dressing_levels)


## --------------------------------------------------------- SCENE_VARIETY ----

func _sec_scene_variety() -> void:
	var lg := _src("res://LevelGen.gd")
	var builders := ["_pillar", "_rubble", "_cactus", "_rock", "_ice", "_obsidian",
			"_lavarock", "_bones", "_coffin", "_urn", "_palm", "_reed",
			"_cloudpillar", "_floatingrock", "_crystal", "_spire"]
	var found := 0
	for b in builders:
		if lg.contains("func " + b + "("):
			found += 1
	_expect(found >= 12,
		"SCENE_VARIETY >= 12 theme prop builders (got %d)" % found)
	var distinct := {}
	for v in _mmi_inst_per_level:
		distinct[v] = true
	_expect(distinct.size() >= 3,
		"SCENE_VARIETY per-theme geometry differs (distinct batch sizes=%d)"
		% distinct.size())


## ----------------------------------------------------------- APK_EXCLUDE ----

func _sec_apk_exclude() -> void:
	var cfg := _src("res://export_presets.cfg")
	var val := ""
	for l in cfg.split("\n"):
		var ls := String(l).strip_edges()
		if ls.begins_with("exclude_filter="):
			val = ls.trim_prefix("exclude_filter=").trim_prefix('"').trim_suffix('"')
			break
	_expect(val != "", "APK_EXCLUDE exclude_filter non-empty")
	for need in ["tools/*", "docs/*", "tests/*", "build/*"]:
		_expect(val.contains(need), "APK_EXCLUDE exclude_filter covers %s" % need)