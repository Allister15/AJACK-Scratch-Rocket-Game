shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;
// Lit smoke, steam, dust and fire puffs from the baked smoke atlas. Drawn as one MultiMesh per layer.
// INSTANCE_CUSTOM: heat, atlas cell, erosion, light from the engine.

uniform sampler2D atlas : filter_linear_mipmap;
uniform vec3 sun_light : source_color = vec3(1.0, 0.95, 0.88);
uniform vec3 sky_light : source_color = vec3(0.55, 0.66, 0.80);

varying flat vec4 info;
varying flat vec4 tint;

void vertex() {
	info = INSTANCE_CUSTOM;
	tint = COLOR;
}

void fragment() {
	vec2 cell = vec2(mod(info.g, 2.0), floor(info.g * 0.5));
	vec4 s = texture(atlas, (clamp(UV, 0.01, 0.99) + cell) * 0.5);
	float a = smoothstep(info.b, info.b + 0.70, s.a) * tint.a;
	vec3 col = tint.rgb * (sun_light * s.r * 0.92 + sky_light * s.g * 0.55 + 0.03);
	col += vec3(1.0, 0.46, 0.14) * info.a * (0.35 + 0.65 * s.b) * tint.rgb;
	// burning gas: hottest where the puff is thickest
	float t = info.r * (0.30 + 1.1 * s.b) * (0.75 + 0.5 * s.g);
	vec3 fire = vec3(1.15, 0.36, 0.05) * smoothstep(0.05, 0.55, t) + vec3(0.3, 0.46, 0.10) * smoothstep(0.45, 1.15, t) + vec3(0.1, 0.25, 0.40) * smoothstep(1.0, 1.8, t);
	float hot = smoothstep(0.05, 0.45, t);
	col = mix(col, col * 0.15 + fire, hot);
	COLOR = vec4(min(col, vec3(1.6)) * a, a * (1.0 - hot * 0.45));
}
