shader_type canvas_item;
render_mode unshaded;

// Lightweight fallback post pass (no bloom ring): vignette + flash only.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float vignette : hint_range(0.0, 1.0) = 0.30;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec2 aspect = vec2(1.0, 1.0);

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 col = texture(screen_tex, uv).rgb;
	vec2 d = uv - 0.5;
	float v = smoothstep(0.45, 1.05, length(d * vec2(1.0, aspect.y / aspect.x)) * 1.45);
	col *= 1.0 - v * vignette;
	col = mix(col, flash_color.rgb, flash);
	COLOR = vec4(col, 1.0);
}
