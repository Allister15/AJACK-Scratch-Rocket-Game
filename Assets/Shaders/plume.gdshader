shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;
// Engine exhaust for one nozzle. UV.y runs downstream, UV.x across.
// Vertex colour: r exit half-width / quad half-width, g ground cut-off along the plume (1 = none), b seed.

uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
uniform vec3 core : source_color = vec3(1.0, 0.95, 0.85);
uniform vec3 edge : source_color = vec3(1.0, 0.45, 0.12);
uniform vec3 thin : source_color = vec3(0.45, 0.60, 1.0);
uniform float level = 1.0;
uniform float vacuum = 0.0;
uniform float diamonds = 1.0;

varying flat vec4 info;

void vertex() {
	info = COLOR;
}

void fragment() {
	float y = UV.y;
	float x = (UV.x - 0.5) * 2.0;
	float w0 = info.r;
	float t = TIME * 1.0 + info.b * 7.0;
	float n1 = texture(detail, vec2(x * 0.16 + info.b, y * 0.55 - t * 2.1)).g;
	float n2 = texture(detail, vec2(x * 0.40 - info.b, y * 1.5 - t * 4.3)).g;
	float turb = (n1 * 0.65 + n2 * 0.35 - 0.5);

	// sea level: a tight jet that tapers and breaks up. vacuum: a wide, thin bell.
	float w_air = w0 * (1.0 + 0.35 * sqrt(y)) * mix(1.0, 0.42, smoothstep(0.2, 1.0, y));
	float w_vac = mix(w0, 0.96, pow(y, 0.55));
	float w = mix(w_air, w_vac, vacuum);
	float r = abs(x + turb * 0.30 * y * (1.0 - vacuum)) / max(w, 0.001);
	r += turb * 0.75 * smoothstep(0.05, 0.6, y) * (1.0 - vacuum * 0.7);

	float body = exp(-r * r * 2.2) * smoothstep(1.35, 0.75, r);
	float inner = exp(-r * r * 9.0);
	float fade = pow(1.0 - smoothstep(0.0, 1.0, y), mix(0.8, 1.8, vacuum));
	float lick = smoothstep(0.0, 0.28, 1.0 - y + turb * 1.1);

	// shock diamonds, strongest near the nozzle
	float d = fract(y * 9.0 * (1.0 - 0.15 * y) - 0.15);
	float dia = exp(-pow((d - 0.5) / 0.16, 2.0)) * exp(-pow(x / (w0 * 0.55), 2.0) * 3.0) * exp(-y * 5.0) * diamonds * (1.0 - vacuum);

	float air = 1.0 - vacuum;
	vec3 c = edge * body * fade * lick * 1.9 * air;
	c += core * inner * fade * (1.15 + dia * 1.1) * mix(exp(-y * 1.9) * 1.6, exp(-y * 9.0) * 1.1, vacuum);
	c += core * dia * 0.9;
	c += thin * body * fade * 0.42 * vacuum;
	c += thin * exp(-pow((r - 0.92) / 0.10, 2.0)) * fade * 0.10 * vacuum;
	float a = clamp(body * fade * lick * 1.25 * air + inner * exp(-y * 4.0) * 0.5, 0.0, 1.0);

	float cut = smoothstep(info.g + 0.012, info.g - 0.02, y);
	float k = level * cut * smoothstep(0.0, 0.004, y);
	COLOR = vec4(c * k, a * k);
}
