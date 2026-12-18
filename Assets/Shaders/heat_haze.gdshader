shader_type canvas_item;
render_mode unshaded;
// Shimmer behind a hot engine: bends what is already on screen. Strength fades to the edges of the quad.

uniform sampler2D screen : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
uniform float strength = 1.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float m = smoothstep(1.0, 0.2, abs(p.x)) * smoothstep(0.0, 0.12, UV.y) * smoothstep(1.0, 0.35, UV.y);
	vec2 n = texture(detail, UV * vec2(0.30, 0.45) - vec2(0.0, TIME * 0.9)).rg
		+ texture(detail, UV * vec2(0.7, 0.9) + vec2(0.3, -TIME * 1.7)).gr - 1.0;
	vec2 off = n * SCREEN_PIXEL_SIZE * 13.0 * m * strength;
	COLOR = vec4(textureLod(screen, SCREEN_UV + off, 0.0).rgb, m);
}
