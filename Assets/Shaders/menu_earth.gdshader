shader_type canvas_item;
// Real-time 3D rotating Earth overlaid cleanly onto menu_bg.png's exact sphere coordinates
// (cx = 1500, cy = 2010, R = 1250 on 1920x1080), keeping the starfield, nebula, and outer halo intact.

uniform float spin_speed : hint_range(0.0, 0.3) = 0.045;
uniform float cloud_speed : hint_range(0.0, 0.3) = 0.062;
uniform float axial_tilt_deg : hint_range(-45.0, 45.0) = 15.0;

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);

	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));

	float nx00 = mix(n000, n100, u.x);
	float nx10 = mix(n010, n110, u.x);
	float nx01 = mix(n001, n101, u.x);
	float nx11 = mix(n011, n111, u.x);
	return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm5(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * noise3(p);
		p = p * 2.03 + vec3(17.1, 31.7, 11.3);
		a *= 0.52;
	}
	return v;
}

float fbm4(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise3(p);
		p = p * 2.07 + vec3(9.4, 23.1, 15.7);
		a *= 0.55;
	}
	return v;
}

vec3 rot_y(vec3 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
}

vec3 rot_z(vec3 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(c * p.x - s * p.y, s * p.x + c * p.y, p.z);
}

void fragment() {
	vec4 bg = texture(TEXTURE, UV);
	vec2 px = UV * vec2(1920.0, 1080.0);
	const vec2 center = vec2(1500.0, 2010.0);
	const float radius = 1250.0;

	vec2 d = (px - center) / radius;
	float r = length(d);
	if (r >= 1.003) {
		COLOR = bg;
	} else {
		float disc = clamp((1.0 - r) * radius + 0.5, 0.0, 1.0);
		float nz = sqrt(max(0.0, 1.0 - r * r));
		vec3 n = vec3(d.x, d.y, nz);
		vec3 sun = normalize(vec3(0.66, -0.66, 0.36));
		float day = dot(n, sun);

		// Tilt Earth slightly and rotate continuously in 3D (zero longitude seam!)
		vec3 tilted = rot_z(n, radians(axial_tilt_deg));
		vec3 p_surf = rot_y(tilted, TIME * spin_speed + 0.9);
		vec3 p_cloud = rot_y(tilted, TIME * cloud_speed + 2.4);

		// Continents, coastlines, arid belts & terrain relief
		float elev = fbm5(p_surf * 3.1 + vec3(4.2, -1.7, 2.8));
		float rough = fbm4(p_surf * 14.0 + vec3(12.0, 5.0, 8.0));
		float land = smoothstep(0.51, 0.56, elev);
		float coast = smoothstep(0.45, 0.52, elev) * (1.0 - land);

		vec3 deep_ocean = vec3(0.042, 0.140, 0.285);
		vec3 shallow_ocean = vec3(0.070, 0.240, 0.380);
		vec3 ocean = mix(deep_ocean, shallow_ocean, coast * 0.75);

		float arid = smoothstep(0.46, 0.72, fbm4(p_surf * 4.5 + vec3(21.0, 3.0, 14.0)));
		vec3 forest = vec3(0.185, 0.255, 0.170);
		vec3 desert = vec3(0.390, 0.355, 0.255);
		vec3 ground = mix(forest, desert, arid * 0.65) * (0.68 + 0.62 * rough);
		vec3 mountain = vec3(0.62, 0.65, 0.68);
		ground = mix(ground, mountain, smoothstep(0.69, 0.80, elev) * 0.55);

		vec3 surf = mix(ocean, ground, land);

		// Swirling weather cloud bands + subtle cloud drop shadows
		vec3 warp = vec3(
			fbm4(p_cloud * 3.6 + vec3(3.1, 7.2, 1.4)),
			fbm4(p_cloud * 3.6 + vec3(14.2, 2.5, 9.8)),
			fbm4(p_cloud * 3.6 + vec3(6.7, 19.1, 4.3))
		) - 0.5;
		float c_raw = fbm5(p_cloud * vec3(5.2, 9.4, 5.2) + warp * 1.35 + vec3(31.0, 11.0, 7.0));
		float cloud = pow(clamp((c_raw - 0.48) * 3.5, 0.0, 1.0), 1.25);

		// Soft cloud shadow offset slightly away from Sun
		float c_sh_raw = fbm4((p_cloud - sun * 0.012) * vec3(5.2, 9.4, 5.2) + warp * 1.35 + vec3(31.0, 11.0, 7.0));
		float c_shadow = pow(clamp((c_sh_raw - 0.50) * 3.2, 0.0, 1.0), 1.3) * 0.32 * (1.0 - cloud * 0.7);
		surf *= (1.0 - c_shadow);

		// Ocean specular glint from the Sun
		vec3 half_v = normalize(sun + vec3(0.0, 0.0, 1.0));
		float spec = pow(max(dot(n, half_v), 0.0), 36.0) * (1.0 - land) * (1.0 - cloud) * 0.30;

		surf = mix(surf, vec3(0.87, 0.90, 0.94), cloud * 0.82);

		// Day/night terminator lighting matching menu_bg.png
		float lum = pow(clamp(day + 0.02, 0.0, 1.0), 1.25);
		vec3 col = surf * lum + vec3(0.85, 0.90, 0.98) * spec * smoothstep(0.0, 0.25, day);

		// Atmospheric Fresnel rim scattering along Earth's horizon
		float fres = pow(1.0 - nz, 3.2);
		col += fres * vec3(0.275, 0.550, 0.845) * clamp(day + 0.30, 0.0, 1.0);

		// Warm golden city lights on the clear nightside continents
		float city_n = noise3(p_surf * 48.0);
		float city = smoothstep(0.76, 0.88, city_n) * land * (1.0 - cloud) * clamp(0.02 - day, 0.0, 0.12) * 7.5;
		col += city * vec3(0.86, 0.62, 0.32);

		// Match menu_bg.png's off-screen Sun flare + left-side calm menu vignette so r=1.0 is seamless
		float sd = length(px - vec2(1960.0, 560.0));
		col += (exp(-sd / 170.0) * (105.0 / 255.0) + exp(-sd / 620.0) * (30.0 / 255.0)) * vec3(1.0, 0.86, 0.68);
		float vig = 1.0 - 0.62 * pow(clamp(1.0 - px.x / 900.0, 0.0, 1.0), 1.1);
		col *= vig;

		COLOR = vec4(mix(bg.rgb, col, disc), 1.0);
	}
}
