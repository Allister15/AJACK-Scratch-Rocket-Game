shader_type spatial;
// Painted or bare metal rocket skin: panel seams, rivets, scratches, grime and heat tint.
// Works in part pixels (1 unit = 1 sprite pixel), wrapped around the Y axis.

uniform vec3 base : source_color = vec3(0.8);
uniform float metal = 0.0;
uniform float rough = 0.45;
uniform sampler2D livery : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool use_livery = false;
uniform vec2 livery_y = vec2(0.0, 100.0);   // top and bottom, in part space
uniform float planar = 0.0;                 // 0 wraps the livery by angle, 1 projects it flat
uniform float livery_r = 150.0;
uniform float rows[10];
uniform int row_count = 0;
uniform float cols = 0.0;
uniform float ref_r = 150.0;
uniform float rivets = 1.0;
uniform float wear = 0.5;
uniform float brushed = 0.0;
uniform float ribs = 0.0;                   // vertical stringers or cooling tubes around the part
uniform float rib_depth = 1.0;
uniform vec2 rib_y = vec2(-1000.0, 1000.0);
uniform vec2 heat_y = vec2(0.0, 0.0);       // bare metal discoloured by heat between these heights
uniform float weave = 0.0;                  // carbon fibre
uniform float roundness = 1.0;              // how strongly the far side falls into shadow
uniform float glow = 0.0;
uniform vec3 glow_col : source_color = vec3(1.0);
uniform bool flat_part = false;             // fins and plates: seams follow X/Y instead of the angle

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

float h1(float n) { return fract(sin(n * 91.345) * 47453.5453); }
float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	return vn(p) * 0.5 + vn(p * 2.03 + 7.1) * 0.27 + vn(p * 4.1 + 3.7) * 0.15 + vn(p * 8.3) * 0.08;
}

void fragment() {
	float ang = flat_part ? lp.x / ref_r : atan(lp.x, lp.z);
	float ax = ang * ref_r;
	float y = lp.y;
	vec2 sp = vec2(ax, y);

	// which ring are we in, and how far is the nearest seam
	float row_d = 1e4;
	float ring = 0.0;
	float below = 1e4;
	for (int i = 0; i < row_count; i++) {
		float d = rows[i] - y;
		row_d = min(row_d, abs(d));
		ring += step(0.0, -d);
		if (d > 0.0) { below = min(below, d); }
	}
	float col_d = 1e4;
	float cell = 0.0;
	if (cols > 0.0) {
		float w = TAU * ref_r / cols;
		float c = ax / w + h1(ring + 3.0);
		cell = floor(c);
		col_d = min(fract(c), 1.0 - fract(c)) * w;
	}
	float seam_d = min(row_d, col_d);
	float seam = 1.0 - smoothstep(0.5, 1.5, seam_d);
	vec2 ra = vec2(mod(ax, 11.0) - 5.5, row_d - 6.0);
	vec2 rb = vec2(mod(y, 11.0) - 5.5, col_d - 6.0);
	float rv = max(1.0 - smoothstep(0.9, 1.9, length(ra)), 1.0 - smoothstep(0.9, 1.9, length(rb))) * rivets;

	vec3 col = base;
	float m = metal;
	float r = rough;
	if (use_livery) {
		float u = mix(ang / PI, lp.x / livery_r * 0.5, planar) + 0.5;
		vec4 t = texture(livery, vec2(u, (livery_y.x - y) / (livery_y.x - livery_y.y)));
		if (lp.z < 0.0 && !flat_part) { t.a = 0.0; }
		col = mix(col, t.rgb, t.a);
		m = mix(m, 0.0, t.a);
		r = mix(r, 0.38, t.a);
	}
	// every panel is a slightly different sheet
	float tint = h2(vec2(cell, ring) + 1.7) - 0.5;
	col *= 1.0 + tint * 0.10;
	r += tint * 0.10;

	float big = fbm(sp * 0.018 + 4.0);
	r += (big - 0.5) * 0.35 * mix(0.6, 1.0, m);
	col *= mix(1.0, 0.86 + 0.24 * big, wear);
	if (brushed > 0.0) {
		float br = fbm(vec2(ax * 0.015, y * 1.6));
		col *= mix(1.0, 0.82 + 0.34 * br, brushed);
		r += (br - 0.5) * 0.25 * brushed;
	}
	if (weave > 0.0) {
		vec2 q = floor(sp / 3.0);
		float wv = mod(q.x + q.y, 2.0);
		col *= 1.0 + (wv - 0.5) * 0.5 * weave;
		r += (wv - 0.5) * 0.16 * weave;
	}
	// grime running down from the seams, long fine scratches, chipped paint along edges
	float run = exp(-below / 26.0) * smoothstep(0.45, 0.85, vn(vec2(ax * 0.22, ring)));
	col *= 1.0 - run * 0.30 * wear;
	float scr = smoothstep(0.80, 0.86, vn(vec2(ax * 0.9 + y * 0.12, y * 0.028))) * smoothstep(0.55, 0.75, vn(sp * 0.03 + 9.0));
	float chip = (1.0 - smoothstep(1.0, 4.5, seam_d)) * smoothstep(0.66, 0.74, fbm(sp * 0.22));
	float bare = clamp((scr * 0.55 + chip) * wear, 0.0, 1.0);
	col = mix(col, vec3(0.60, 0.61, 0.63), bare * (1.0 - m) * 0.8);
	m = mix(m, 0.9, bare * 0.8);
	r = mix(r, 0.38, bare * 0.6);

	if (heat_y.x != heat_y.y) {
		float h = clamp((y - heat_y.x) / (heat_y.y - heat_y.x) + (big - 0.5) * 0.25, 0.0, 1.0);
		vec3 ramp = mix(vec3(0.62, 0.60, 0.58), vec3(0.78, 0.60, 0.36), smoothstep(0.05, 0.35, h));
		ramp = mix(ramp, vec3(0.52, 0.30, 0.42), smoothstep(0.35, 0.58, h));
		ramp = mix(ramp, vec3(0.26, 0.33, 0.52), smoothstep(0.58, 0.78, h));
		ramp = mix(ramp, vec3(0.16, 0.15, 0.15), smoothstep(0.82, 1.0, h));
		col = mix(col, col * 0.35 + ramp * 0.65, 0.8);
	}

	float height = -seam * 1.2 + rv * 0.9 + (vn(sp * 0.04) - 0.5) * 0.7 * m;
	if (ribs > 0.0) {
		float in_rib = step(rib_y.x, y) * step(y, rib_y.y);
		float rib = cos(ang * ribs);
		height += rib * rib_depth * in_rib;
		col *= 1.0 - 0.35 * (1.0 - smoothstep(-1.0, -0.2, rib)) * in_rib;
	}
	col *= 1.0 - seam * 0.62;

	// bump mapping from screen-space height differences (part units are 0.01 world units)
	vec3 dpx = dFdx(VERTEX) * 100.0;
	vec3 dpy = dFdy(VERTEX) * 100.0;
	vec3 n = normalize(NORMAL);
	vec3 r1 = cross(dpy, n);
	vec3 r2 = cross(n, dpx);
	float det = dot(dpx, r1);
	vec3 grad = sign(det) * (dFdx(height) * r1 + dFdy(height) * r2);
	NORMAL = normalize(abs(det) * n - grad);

	// deepen the turn away from the key light so round parts read as round
	float form = mix(0.24, 1.0, smoothstep(-1.0, 0.45, n.x)) * mix(0.42, 1.0, smoothstep(1.0, 0.72, n.x));
	form *= mix(0.72, 1.0, smoothstep(-0.6, 0.3, n.y));
	form = mix(1.0, form, roundness);
	col *= mix(form * 0.70, mix(1.0, form, 0.45), m);

	ALBEDO = clamp(col, 0.0, 1.0);
	METALLIC = clamp(m, 0.0, 1.0);
	ROUGHNESS = clamp(r, 0.08, 1.0);
	AO = (1.0 - seam * 0.5) * mix(form, mix(1.0, form, 0.6), m);
	AO_LIGHT_AFFECT = 0.35;
	SPECULAR = 0.35;
	EMISSION = glow_col * glow;
}
