extends RefCounted
## GlowFx -- shared VFX kit helpers (additive halos, soft particles, PBR-ish
## material detailing). Everything is cached and shared: no per-call textures,
## meshes or materials beyond a handful of colour-keyed entries.
##
## Usage:  const GlowFx = preload("res://fx/glow_fx.gd")

const GLOW_TEX := "res://fx/glow.png"
const DETAIL_TEX := "res://fx/detail_noise.png"
const DETAIL_NORMAL := "res://fx/detail_normal.png"

static var _cache: Dictionary = {}
static var _quad: QuadMesh = null
static var _mat2d: CanvasItemMaterial = null


static func _tex(path: String) -> Texture2D:
	if not _cache.has(path):
		_cache[path] = load(path) if ResourceLoader.exists(path) else null
	return _cache[path]


static func glow_texture() -> Texture2D:
	return _tex(GLOW_TEX)


static func detail_texture() -> Texture2D:
	return _tex(DETAIL_TEX)


static func detail_normal() -> Texture2D:
	return _tex(DETAIL_NORMAL)


## 1x1 quad shared by every 3D halo / soft particle.
static func quad_mesh() -> QuadMesh:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2(1, 1)
	return _quad


## Unshaded additive billboard material tinted `color` (3D halos).
static func halo3d_mat(color: Color) -> StandardMaterial3D:
	var k := "h3d|" + str(color)
	if _cache.has(k):
		return _cache[k]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = glow_texture()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.disable_receive_shadows = true
	m.vertex_color_use_as_albedo = false
	_cache[k] = m
	return m


## 3D glow halo quad (billboard, additive) spanning `size` metres.
static func halo3d(pos: Vector3, color: Color, size: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Halo"
	mi.mesh = quad_mesh()
	mi.material_override = halo3d_mat(color)
	mi.position = pos
	mi.scale = Vector3(size, size, 1.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = size
	return mi


## Soft round billboard particle material (additive) for CPUParticles3D /
## GPUParticles3D: `mesh = GlowFx.quad_mesh()`, `material_override = this`.
static func particle3d_mat(color: Color) -> StandardMaterial3D:
	var k := "p3d|" + str(color)
	if _cache.has(k):
		return _cache[k]
	var m := halo3d_mat(color).duplicate() as StandardMaterial3D
	_cache[k] = m
	return m


## Soft round opaque-ish dust / debris particle (alpha blend, not additive).
static func dust3d_mat(color: Color) -> StandardMaterial3D:
	var k := "d3d|" + str(color)
	if _cache.has(k):
		return _cache[k]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = glow_texture()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.disable_receive_shadows = true
	_cache[k] = m
	return m


static func _mat2d_get() -> CanvasItemMaterial:
	if _mat2d == null:
		_mat2d = CanvasItemMaterial.new()
		_mat2d.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return _mat2d


## 2D additive glow sprite (soft halo) of `size_px` pixels.
static func halo2d(color: Color, size_px: float) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = glow_texture()
	s.material = _mat2d_get()
	s.modulate = color
	var side := size_px / maxf(1.0, float(glow_texture().get_width()) if glow_texture() != null else 128.0)
	s.scale = Vector2(side, side)
	s.z_index = 20
	return s


## Adds procedural surface detail (world-triplanar mottled albedo + bump
## normal) and rim lighting to an existing StandardMaterial3D, in place.
## `detail` = triplanar scale (tiles per metre-ish), `normal_scale` = bump.
static func decorate(mat: BaseMaterial3D, detail := 0.55, rim := 0.28, normal_scale := 0.65) -> void:
	if mat == null or not (mat is StandardMaterial3D):
		return
	var s := mat as StandardMaterial3D
	var dt := detail_texture()
	if dt != null and s.albedo_texture == null:
		s.albedo_texture = dt
		s.uv1_triplanar = true
		s.uv1_world_triplanar = true
		s.uv1_scale = Vector3(detail, detail, detail)
		s.uv1_triplanar_sharpness = 2.0
	var dn := detail_normal()
	if dn != null and s.normal_texture == null and s.albedo_texture == dt:
		s.normal_enabled = true
		s.normal_texture = dn
		s.normal_scale = normal_scale
	if rim > 0.0:
		s.rim_enabled = true
		s.rim = rim
		s.rim_tint = 0.55
