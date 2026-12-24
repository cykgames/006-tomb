shader_type canvas_item;
render_mode unshaded;

// Cheap full-screen post pass shared by all cykgames titles (gl_compatibility).
// bloom = 8-tap ring around the pixel, only the bright part is added back.
// Cost: 19 texture fetches per screen pixel at the game's base viewport size.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;

uniform float bloom_strength : hint_range(0.0, 2.0) = 0.55;
uniform float bloom_threshold : hint_range(0.0, 1.5) = 0.55;
uniform float bloom_radius : hint_range(0.0, 0.05) = 0.010;
uniform float vignette : hint_range(0.0, 1.0) = 0.32;
uniform float aberration : hint_range(0.0, 0.02) = 0.0012;
uniform float grain : hint_range(0.0, 0.2) = 0.022;
uniform float saturation : hint_range(0.0, 2.0) = 1.06;
uniform float contrast : hint_range(0.5, 2.0) = 1.04;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec2 aspect = vec2(1.0, 1.0);

vec3 bright(vec3 c) {
	return max(c - vec3(bloom_threshold), vec3(0.0));
}

float hash12(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - 0.5;

	// Chromatic aberration grows toward the screen edges (center stays sharp).
	vec2 off = d * aberration * (0.5 + dot(d, d) * 3.0);
	vec3 col;
	col.r = texture(screen_tex, uv + off).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - off).b;

	// Soft bloom: two rings (near + far), bright pixels only.
	vec3 b = vec3(0.0);
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.78539816;
		vec2 o = vec2(cos(a), sin(a));
		b += bright(texture(screen_tex, uv + o * vec2(bloom_radius / aspect.x, bloom_radius / aspect.y)).rgb);
		b += bright(texture(screen_tex, uv + o * vec2(bloom_radius * 2.1 / aspect.x, bloom_radius * 2.1 / aspect.y)).rgb) * 0.7;
	}
	b *= 0.0588235; // 1 / 17
	col += b * bloom_strength;

	// Grade: contrast + saturation around mid grey.
	col = (col - 0.5) * contrast + 0.5;
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(luma), col, saturation);

	// Vignette (elliptical, screen aspect aware).
	float v = smoothstep(0.45, 1.05, length(d * vec2(1.0, aspect.y / aspect.x)) * 1.45);
	col *= 1.0 - v * vignette;

	// Film grain (cheap hash; animated at ~30 Hz).
	col += (hash12(FRAGCOORD.xy + floor(TIME * 30.0)) - 0.5) * grain;

	// Impact flash.
	col = mix(col, flash_color.rgb, flash);

	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
