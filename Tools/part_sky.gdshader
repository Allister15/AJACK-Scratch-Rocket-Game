shader_type sky;
// Lighting studio for part renders: cool sky, warm ground bounce, tall soft boxes for clean metal highlights.

float box(float a, float c, float w, float s) {
	return smoothstep(w + s, w, abs(a - c));
}

void sky() {
	vec3 d = EYEDIR;
	float up = d.y * 0.5 + 0.5;
	vec3 c = mix(vec3(0.10, 0.095, 0.09), vec3(0.22, 0.25, 0.30), smoothstep(0.35, 0.60, up));
	c = mix(c, vec3(0.42, 0.50, 0.62), smoothstep(0.55, 1.0, up));
	float a = atan(d.x, d.z);
	float v = smoothstep(-0.75, -0.2, d.y) * smoothstep(1.0, 0.6, d.y);
	c += vec3(3.6, 3.45, 3.2) * box(a, 1.15, 0.22, 0.10) * v;
	c += vec3(0.75, 0.9, 1.15) * box(a, -1.75, 0.22, 0.16) * v;
	c += vec3(0.35) * box(a, 0.0, 0.10, 0.5) * v;
	COLOR = c;
}
