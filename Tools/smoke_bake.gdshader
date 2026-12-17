shader_type canvas_item;
// Raymarches one lit puff of smoke for the smoke atlas.

uniform float seed = 1.0;
uniform bool cover_pass = false;

vec3 g3(vec3 p) {
	uvec3 v = uvec3(ivec3(p) + 1000) * uvec3(1664525u, 22695477u, 214013u) + 1013904223u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	v ^= v >> uvec3(16u);
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	return vec3(v & uvec3(0xffffu)) / 32767.5 - 1.0;
}
// distance to the nearest of one jittered point per cell: gives round, cauliflower lobes
float worley(vec3 p) {
	vec3 i = floor(p);
	float d = 9.0;
	for (int x = -1; x <= 1; x++) { for (int y = -1; y <= 1; y++) { for (int z = -1; z <= 1; z++) {
		vec3 c = i + vec3(float(x), float(y), float(z));
		vec3 q = c + 0.5 + g3(c) * 0.42 - p;
		d = min(d, dot(q, q));
	} } }
	return sqrt(d);
}
float billow(vec3 p) {
	return worley(p) * 0.56 + worley(p * 2.1 + 3.1) * 0.28 + worley(p * 4.3 + 7.7) * 0.14 + worley(p * 8.9 + 1.7) * 0.06;
}
float dens(vec3 p) {
	float r = length(p * vec3(1.0, 1.06, 1.0));
	float n = billow(p * 1.9 + seed);
	return clamp((1.10 - r - n * 0.68) * 5.0, 0.0, 1.0);
}

void fragment() {
	vec2 q = (UV * 2.0 - 1.0) * 1.08;
	q.y = -q.y;
	vec3 L = normalize(vec3(0.74, 0.52, 0.42));
	float tr = 1.0;
	float lit = 0.0;
	float fill = 0.0;
	float thick = 0.0;
	for (int i = 0; i < 44; i++) {
		vec3 p = vec3(q, 1.0 - float(i) / 43.0 * 2.0);
		float d = dens(p);
		if (d > 0.01) {
			float sh = 0.0;
			for (int j = 1; j < 8; j++) { sh += dens(p + L * float(j) * 0.11); }
			float up = dens(p + vec3(0.0, 0.2, 0.1)) + dens(p + vec3(0.0, 0.42, 0.2));
			float a = 1.0 - exp(-d * 0.75);
			lit += tr * a * exp(-sh * 0.62);
			fill += tr * a * exp(-up * 0.75);
			thick += d;
			tr *= 1.0 - a;
		}
	}
	float cover = 1.0 - tr;
	vec3 c = vec3(lit, fill, thick * 0.055) / vec3(max(cover, 0.02), max(cover, 0.02), 1.0);
	COLOR = vec4(cover_pass ? vec3(cover) : clamp(c, 0.0, 1.0), 1.0);
}
