extends Node
## VisualFx -- shared cheap post-processing pass (bloom + vignette + chromatic
## aberration + grade + grain + impact flash) for every cykgames title.
##
## Autoload it in project.godot:  VisualFx="*res://fx/VisualFx.gd"
## Rendering only. Headless runs are a pure no-op (no nodes are created), so
## every existing headless test keeps its node tree unchanged.
##
## The pass lives on its own CanvasLayer. `post_layer` must sit ABOVE the game
## canvas (layer 0) and BELOW the HUD layer, so UI text stays crisp.
## Adaptive quality: if the device cannot hold `target_fps`, the bloom pass
## degrades to the lite shader (vignette + flash only), then switches off.

const POST_SHADER := "res://fx/post_fx.gdshader"
const LITE_SHADER := "res://fx/post_fx_lite.gdshader"

## CanvasLayer index of the post pass (see note above).
var post_layer := 1
## Below this measured fps the pass steps down one quality level.
var target_fps := 48.0
## Set false to disable the pass entirely for a specific scene.
var enabled := true

var _layer: CanvasLayer
var _rect: ColorRect
var _mat: ShaderMaterial
var _full: Shader
var _lite: Shader
var _quality := 2   # 2 = full bloom, 1 = lite, 0 = off
var _params := {
	"bloom_strength": 0.38,
	"bloom_threshold": 0.72,
	"bloom_radius": 0.007,
	"vignette": 0.30,
	"aberration": 0.0010,
	"grain": 0.018,
	"saturation": 1.05,
	"contrast": 1.05,
}
var _flash := 0.0
var _flash_decay := 4.5
var _flash_color := Color(1, 1, 1)
var _warm_t := 0.0
var _fps_acc := 0.0
var _fps_frames := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	if not ResourceLoader.exists(POST_SHADER):
		set_process(false)
		return
	_full = load(POST_SHADER)
	_lite = load(LITE_SHADER) if ResourceLoader.exists(LITE_SHADER) else _full
	_build()


func _build() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "VisualFxPost"
	_layer.layer = post_layer
	add_child(_layer)
	_rect = ColorRect.new()
	_rect.name = "Post"
	_rect.color = Color(1, 1, 1, 1)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = _full
	for k in _params:
		_mat.set_shader_parameter(k, _params[k])
	_rect.material = _mat
	_layer.add_child(_rect)
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_apply_quality()
	_update_aspect()


func _update_aspect() -> void:
	if _mat == null:
		return
	var vs := Vector2(maxf(1.0, get_viewport().get_visible_rect().size.x),
			maxf(1.0, get_viewport().get_visible_rect().size.y))
	_mat.set_shader_parameter("aspect", Vector2(1.0, vs.y / vs.x))


func _apply_quality() -> void:
	if _rect == null:
		return
	if _quality >= 2:
		_rect.visible = enabled
		if _mat.shader != _full:
			_mat.shader = _full
			for k in _params:
				_mat.set_shader_parameter(k, _params[k])
	elif _quality == 1:
		_rect.visible = enabled
		if _mat.shader != _lite:
			_mat.shader = _lite
			_mat.set_shader_parameter("vignette", float(_params["vignette"]))
	else:
		_rect.visible = false


## Tune the look (any subset of bloom_strength / bloom_threshold / bloom_radius
## / vignette / aberration / grain / saturation / contrast).
func configure(params: Dictionary) -> void:
	for k in params:
		_params[k] = params[k]
		if _mat != null:
			_mat.set_shader_parameter(k, params[k])


## Full-screen colour flash for impacts / damage / pickups (strength 0..1).
func flash(color := Color(1, 1, 1), strength := 0.4, decay := 4.5) -> void:
	if _mat == null or _quality <= 0:
		return
	_flash_color = color
	_flash = clampf(maxf(_flash, strength), 0.0, 1.0)
	_flash_decay = maxf(0.1, decay)
	_mat.set_shader_parameter("flash_color", _flash_color)
	_mat.set_shader_parameter("flash", _flash)


## Current quality level: 2 full, 1 lite, 0 off.
func quality() -> int:
	return _quality


func _process(delta: float) -> void:
	if _rect == null:
		return
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * _flash_decay)
		_mat.set_shader_parameter("flash", _flash)
	_warm_t += delta
	if _warm_t > 2.5 and _quality > 0:
		_fps_acc += delta
		_fps_frames += 1
		if _fps_acc >= 1.5:
			var fps := float(_fps_frames) / _fps_acc
			_fps_acc = 0.0
			_fps_frames = 0
			if fps < target_fps:
				_quality -= 1
				_apply_quality()
