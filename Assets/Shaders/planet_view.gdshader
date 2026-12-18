shader_type canvas_item;
render_mode unshaded, blend_disabled;
// The whole world behind the rocket, from the pad to deep space, in one pass: a sphere traced from a
// perspective camera, with terrain, ocean, distant ridges, a cloud shell and single-scattering atmosphere.
// Lengths are metres. FlightBackdrop feeds it values computed in 64-bit, so it stays stable at any height.

uniform vec2 view_px = vec2(1920.0, 1080.0);
uniform vec2 eye_px = vec2(960.0, 648.0);    // where the camera axis meets the screen
uniform float focal = 1400.0;
uniform float roll = 0.0;
uniform float pitch = 0.0;                   // total tilt below the camera's own horizon
uniform float beta = 0.0;                    // part of that tilt that comes from standing beside the flight plane
uniform float cam_h = 10.0;                  // camera height above the base sphere
uniform float cam_d = 54.0;                  // distance to the flight plane
uniform float radius = 315000.0;
uniform float turn = 0.0;                    // planet angle under the rocket, for far views
uniform float tile_a[5];                     // along-track texture offsets for each detail level
uniform float tile_n[5];                     // tiles around the planet for each detail level
uniform vec3 hill_phase = vec3(0.0);         // the same three sines the landing physics uses
uniform float hill_on = 0.0;
uniform float site_s = 0.0;                  // along-track metres from the landing site to the rocket
uniform float pad_view = 0.0;                // 1 over Earth

uniform int kind = 0;                        // 0 Earth, 1 cratered rock, 2 Mars, 3 Venus, 4 gas giant
uniform vec3 ground_col : source_color = vec3(0.6);
uniform vec2 axis = vec2(0.0, 1.0);          // spin axis inside the flight plane
uniform float ridge_scale = 1.0;

uniform vec3 sun = vec3(0.86, 0.5, 0.45);    // in the flight plane frame, local up = +Y
uniform vec3 scatter = vec3(0.0);            // per metre at sea level
uniform float haze = 0.0;
uniform vec3 air_tint : source_color = vec3(1.0);
uniform float air_h = 5000.0;                // scale height
uniform float air_top = 30000.0;
uniform vec3 sky_glow : source_color = vec3(0.0);
uniform float cloud_h = 0.0;
uniform float cloud_cover = 0.5;
uniform vec3 cloud_col : source_color = vec3(1.0);
uniform float cloud_drift = 0.0;
uniform float clock = 0.0;
uniform float flash = 0.0;

uniform sampler2D terrain : repeat_enable, filter_linear_mipmap;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;

const float E_SUN = 11.0;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float lod_for(float foot, float tiles) {
	return max(0.0, log2(foot * tiles / (TAU * radius) * 512.0));
}

// Texture coordinates of detail level `k` at (along-track, depth) metres.
vec2 tile_uv(int k, float along, float z) {
	float per = tile_n[k] / (TAU * radius);
	return vec2(tile_a[k] + along * per, z * per);
}

float ridge_top(int k, float along, float px) {
	// k: 0 far range, 1 range, 2 hills, 3 tree line / near rocks
	if (k == 0) {
		float r = textureLod(terrain, tile_uv(1, along, 0.31), 0.0).g;
		float d = textureLod(terrain, tile_uv(2, along, 0.71), 0.0).g;
		return (smoothstep(0.30, 0.95, r) * 2300.0 + d * 520.0 + 250.0) * ridge_scale;
	}
	if (k == 1) {
		float r = textureLod(terrain, tile_uv(1, along * 1.7, 0.77), 0.0).g;
		float d = textureLod(terrain, tile_uv(2, along * 1.3, 0.13), 0.0).g;
		return (smoothstep(0.42, 0.98, r) * 1150.0 + d * 230.0 - 60.0) * ridge_scale;
	}
	if (k == 2) {
		float r = textureLod(terrain, tile_uv(2, along * 0.8, 0.45), 0.0).r;
		float d = textureLod(terrain, tile_uv(3, along, 0.2), 0.0).g;
		return (smoothstep(0.30, 0.85, r) * 190.0 + d * 16.0 - 8.0) * ridge_scale;
	}
	float r = textureLod(terrain, tile_uv(3, along * 0.7, 0.6), 0.0).r;
	float d = textureLod(detail, tile_uv(4, along * 0.35, 0.3), px).g;
	return pad_view > 0.5 ? smoothstep(0.30, 0.55, r) * (7.0 + d * 9.0) : (smoothstep(0.35, 0.8, r) * 26.0 + d * 5.0 - 4.0) * ridge_scale;
}

// Signed "landness": above 0 is land. The launch site sits on a long peninsula.
float land_field(vec3 n, vec2 far_uv, float along, float z, float foot, out float broad) {
	float l0 = textureLod(terrain, far_uv, lod_for(foot, tile_n[0])).r;
	float l1 = textureLod(terrain, tile_uv(1, along, z), lod_for(foot, tile_n[1])).r;
	broad = l0;
	float f = (l0 - 0.52) * 2.4 + (l1 - 0.5) * 0.42;
	float x = along + site_s;
	float n2 = textureLod(terrain, tile_uv(2, along, z), lod_for(foot, tile_n[2])).r;
	float shore = -6200.0 - 2600.0 * (l1 - 0.35) + (n2 - 0.5) * 900.0 + x * 0.18;
	float front = 5200.0 + 5200.0 * (l1 - 0.5) + (n2 - 0.5) * 1200.0;
	float local = min(z - shore, front - z) / 5000.0;
	float far_land = (-z - 17000.0 - 9000.0 * l1 - x * 0.10) / 16000.0;
	local = max(local, far_land);
	float w = exp(-(x * x + z * z) / (52000.0 * 52000.0));
	return mix(f, local, w);
}

void fragment() {
	vec2 q = (UV * view_px - eye_px) / focal;
	float cr = cos(roll);
	float sr = sin(roll);
	q = vec2(q.x * cr + q.y * sr, -(-q.x * sr + q.y * cr));
	vec3 v = normalize(vec3(q, -1.0));
	vec2 cp = vec2(cos(pitch), sin(pitch));
	vec3 d = vec3(v.x, v.y * cp.x + v.z * cp.y, -v.y * cp.y + v.z * cp.x);   // camera frame: +Y is straight up
	vec2 cb = vec2(cos(beta), sin(beta));

	// sun in the camera frame
	vec3 L0 = normalize(sun);
	vec3 L = vec3(L0.x, L0.y * cb.x + L0.z * cb.y, -L0.y * cb.y + L0.z * cb.x);

	// ---- extruded hills: each screen column gets the height of the ground under the flight plane
	float H = cam_h;
	float hill = 0.0;
	if (hill_on > 0.5) {
		float s = q.x * cam_d;
		vec3 a = hill_phase - vec3(310.0, 733.0, 1710.0) * s / radius;
		hill = sin(a.x) * 16.0 + sin(a.y) * 7.0 + sin(a.z) * 2.5;
		hill *= smoothstep(1200.0, 3200.0, abs(s + site_s));
		hill *= exp(-max(H - 2000.0, 0.0) / 3000.0);
		H = max(H - hill, 0.6);
	}

	// ---- ground hit
	float b = d.y * (radius + H);
	float c = H * (2.0 * radius + H);
	float disc = b * b - c;
	bool hit = b < 0.0 && disc > 0.0;
	float t = hit ? c / (-b + sqrt(disc)) : 1e12;

	vec3 col = vec3(0.0);
	float airless = step(scatter.r + scatter.b, 0.0);
	float space = 1.0;
	vec3 stars = vec3(0.0);
	float sky_part = 1.0;
	bool ridge_hit = false;

	// ---- distant ridge lines, seen edge-on while we are low
	float low = 1.0 - smoothstep(900.0, 6500.0, cam_h);
	float dz = d.z * cb.x - d.y * cb.y;
	if (low > 0.0 && kind != 4 && dz < -0.02) {
		for (int i = 0; i < 4; i++) {
			float zk = i == 0 ? (pad_view > 0.5 ? 520.0 : 220.0) : (i == 1 ? 2600.0 : (i == 2 ? 15500.0 : 30000.0));
			if (pad_view > 0.5 && i == 1) { zk = 1500.0; }
			float tk = (cam_d + zk) / -dz;
			float along = d.x * tk;
			float yk = H + d.y * tk + (along * along + zk * zk) / (2.0 * radius);
			float fp = tk / focal;
			float top = ridge_top(3 - i, along, lod_for(fp, tile_n[4])) * low;
			if (pad_view > 0.5) {
				float x = along + site_s;
				if (i == 0) { top *= smoothstep(60.0, 190.0, abs(x + 40.0)) * (1.0 - smoothstep(25.0, 110.0, cam_h)); }
				if (i == 1) { top *= smoothstep(-200.0, -2600.0, x); }
				top += i >= 2 ? zk * zk / (2.0 * radius) : 0.0;
			} else {
				top += zk * zk / (2.0 * radius);
			}
			if (yk < top && top > 0.4 && yk > -60.0 && tk < t) {
				float e = fp * 2.0 + 3.0;
				// slopes fan out below each summit like spurs, instead of running straight down
				float down = max(top - yk, 0.0) * 0.55;
				float side = smoothstep(0.40, 0.60, textureLod(terrain, tile_uv(2, along * 0.9, 0.9), 3.0).g);
				float up = mix(ridge_top(3 - i, along - down + e * 8.0, 2.0) - ridge_top(3 - i, along - down - e * 8.0, 2.0),
					ridge_top(3 - i, along + down + e * 8.0, 2.0) - ridge_top(3 - i, along + down - e * 8.0, 2.0), side);
				float tex = textureLod(terrain, tile_uv(i < 2 ? 3 : 2, along * 1.4 + yk * 0.8, yk * 3.4 - along * 0.5), lod_for(fp, tile_n[i < 2 ? 3 : 2] * 3.0)).r;
				tex = tex * 0.6 + 0.4 * textureLod(detail, tile_uv(i < 2 ? 3 : 2, along * 1.2, yk * 5.0), lod_for(fp, tile_n[i < 2 ? 3 : 2] * 5.0)).g;
				vec3 nn = normalize(vec3(-clamp(up / (e * 16.0), -1.2, 1.2) * 0.7 + (tex - 0.5) * 2.2, 0.75, 0.75));
				float dl = max(dot(nn, L0), 0.0);
				vec3 rock;
				if (pad_view > 0.5) {
					float hgt = yk / max(top, 1.0);
					rock = i == 0 ? mix(vec3(0.020, 0.035, 0.014), vec3(0.055, 0.085, 0.030), tex)
						: (i == 1 ? mix(vec3(0.050, 0.080, 0.030), vec3(0.13, 0.13, 0.065), tex) : mix(vec3(0.10, 0.11, 0.09), vec3(0.21, 0.19, 0.17), tex));
					if (i >= 2) { rock = mix(rock, vec3(0.82, 0.86, 0.92), smoothstep(1900.0, 2500.0, yk + tex * 1300.0) * 0.85); }
					rock *= i == 0 ? 0.55 + 0.6 * hgt : 1.0;
				} else {
					rock = ground_col * (0.55 + 0.6 * tex);
				}
				float foot_fade = smoothstep(0.0, 0.35, yk / max(top, 1.0));
				rock = mix(pad_view > 0.5 ? vec3(0.07, 0.085, 0.045) : ground_col * 0.8, rock, i >= 2 ? foot_fade : 1.0);
				col = rock * (dl * 1.25 + 0.16 + sky_glow * 0.35);
				t = tk;
				ridge_hit = true;
				hit = true;
				break;
			}
		}
	}

	// ---- ground shading
	if (hit && !ridge_hit) {
		vec3 p = vec3(d.x * t, d.y * t + H, d.z * t);
		vec3 n = normalize(vec3(p.x, p.y + radius, p.z));
		float yp = (p.y + radius) * cb.x - p.z * cb.y;
		float z = (p.y + radius) * cb.y + p.z * cb.x;
		float along = radius * atan(p.x, yp);
		float graze = max(-dot(d, n), 0.004);
		float foot = t / focal / sqrt(graze);
		vec3 np = vec3(p.x, yp, z) / radius;
		// large maps switch from wrapped to flat projection towards the face of the disc
		float ct = cos(turn);
		float st = sin(turn);
		vec2 face = vec2(np.x * ct + np.y * st, -np.x * st + np.y * ct);
		float cap = smoothstep(0.42, 0.60, abs(np.z));
		vec2 uv0 = cap > 0.5 ? face * tile_n[0] / TAU + 0.37 : tile_uv(0, along, z);
		float lat = dot(face, axis);
		vec2 uv1 = cap > 0.5 ? face * tile_n[1] / TAU + 0.11 : tile_uv(1, along, z);
		float pole_mix = 1.0 - abs(smoothstep(0.30, 0.50, abs(np.z)) - 0.5) * 2.0;

		float near1 = exp(-foot / 60.0);
		float near2 = exp(-foot / 4.0);
		float near3 = exp(-foot / 0.35);
		float lod1 = lod_for(foot, tile_n[1]);
		vec4 m1 = textureLod(terrain, uv1, lod1);
		vec4 m2 = textureLod(terrain, tile_uv(2, along, z), lod_for(foot, tile_n[2]));
		vec4 m3 = textureLod(terrain, tile_uv(3, along, z), lod_for(foot, tile_n[3]));
		vec3 g3 = textureLod(detail, tile_uv(4, along, z), lod_for(foot, tile_n[4])).rgb;

		// light in the surface frame; the sun's own frame already has the planet under the rocket at +Y
		vec3 nw = vec3(np.x, np.y, np.z);
		float mu = dot(nw, L0);
		float day = smoothstep(-0.10, 0.22, mu);
		vec3 sunlight = mix(vec3(1.0, 0.42, 0.18), vec3(1.0, 0.95, 0.88), max(smoothstep(0.0, 0.35, mu), airless)) * day;
		vec3 amb = sky_glow * 0.42 * day + vec3(0.010, 0.012, 0.018);

		vec3 alb;
		float relief = 1.0;
		if (kind == 0) {
			float broad;
			float land = land_field(n, uv0, along, z, foot, broad);
			float w1 = textureLod(terrain, uv1 + vec2(0.012, 0.016), lod1).g;
			float w2 = textureLod(terrain, tile_uv(2, along, z) + vec2(0.010, 0.014), lod_for(foot, tile_n[2])).g;
			relief = 1.0 + (w1 - m1.g) * 2.6 * smoothstep(0.0, 0.25, land) + (w2 - m2.g) * 1.5 * near1;
			float dry = smoothstep(0.42, 0.60, m1.b * 0.55 + broad * 0.5 + (0.12 - abs(abs(lat) - 0.32)) * 0.5);
			vec3 grass = mix(vec3(0.050, 0.082, 0.026), vec3(0.135, 0.150, 0.055), m2.r * 0.6 + m3.r * 0.4);
			grass = mix(grass, vec3(0.030, 0.055, 0.020), smoothstep(0.52, 0.64, m3.b * 0.6 + m2.b * 0.4) * 0.8);
			vec3 sand = mix(vec3(0.36, 0.26, 0.15), vec3(0.50, 0.39, 0.25), m2.r);
			alb = mix(grass, sand, dry * 0.9);
			float high = smoothstep(0.10, 0.5, land) * smoothstep(0.55, 0.85, m1.g);
			alb = mix(alb, mix(vec3(0.12, 0.105, 0.09), vec3(0.22, 0.20, 0.18), m2.g), high * 0.85);
			alb = mix(alb, vec3(0.78, 0.82, 0.88), max(smoothstep(0.80, 0.95, m1.g) * high, smoothstep(0.80, 0.90, abs(lat) + (m1.r - 0.5) * 0.25)));
			alb = mix(alb, vec3(0.45, 0.37, 0.25), smoothstep(0.035, 0.010, land) * 0.85);   // beaches
			vec3 d3 = textureLod(detail, tile_uv(3, along, z) * 1.0, lod_for(foot, tile_n[3])).rgb;
			vec3 d2 = textureLod(detail, tile_uv(2, along, z) * 1.7, lod_for(foot, tile_n[2] * 1.7)).rgb;
			float wood = smoothstep(0.50, 0.60, m2.b * 0.55 + m3.r * 0.45) * (1.0 - dry);
			alb = mix(alb, vec3(0.020, 0.042, 0.014) * (0.6 + 0.9 * d3.g), wood * smoothstep(0.28, 0.66, d3.g) * 0.85 * exp(-foot / 14.0));
			alb *= mix(1.0, 0.60 + 0.80 * d3.g, 0.7 * exp(-foot / 9.0)) * mix(1.0, 0.72 + 0.56 * d2.g, 0.8 * near1);
			alb *= mix(1.0, 0.62 + 0.76 * g3.g, 0.75 * near2 + 0.25 * near3);
			alb *= mix(1.0, 0.75 + 0.5 * m3.g, near1);

			// ocean
			float water = smoothstep(0.004, -0.006, land + (m3.r - 0.5) * 0.02 * near1);
			if (water > 0.0) {
				float shallow = exp(land * 26.0);
				vec3 sea = mix(vec3(0.006, 0.026, 0.060), vec3(0.030, 0.165, 0.170), shallow * 0.75);
				float wt = clock * 0.012;
				vec2 wv = textureLod(detail, tile_uv(4, along, z) * 0.55 + vec2(wt, wt * 0.6), lod_for(foot, tile_n[4])).gb
					+ textureLod(detail, tile_uv(3, along, z) * 1.7 - vec2(wt * 0.2, 0.0), lod_for(foot, tile_n[3])).gb - 1.0;
				vec2 slope = wv * mix(0.05, 0.16, near1);
				vec3 wn = normalize(n + vec3(slope.x, 0.0, slope.y));
				float fres = 0.02 + 0.98 * pow(1.0 - clamp(-dot(d, wn), 0.0, 1.0), 5.0);
				vec3 rf = reflect(d, wn);
				float gl = max(dot(rf, L), 0.0);
				vec3 sky_r = mix(sky_glow * 1.5, sky_glow * 0.7, clamp(rf.y, 0.0, 1.0)) * day;
				vec3 wc = sea * (sunlight * max(mu, 0.0) * 1.4 + amb);
				wc += sky_r * min(fres, 0.65) * 0.8;
				wc += sunlight * (pow(gl, 900.0) * 9.0 + pow(gl, 90.0) * 0.5 + pow(gl, 14.0) * 0.045);
				float foam = smoothstep(-0.020, -0.002, land) * smoothstep(0.46, 0.62, g3.b + 0.12 * sin(land * 900.0 + clock * 0.8)) * near1;
				wc = mix(wc, vec3(0.85) * (sunlight * max(mu, 0.0) + amb), foam * 0.7);
				col = wc;
			}
			float city = smoothstep(0.62, 0.80, m2.b) * smoothstep(0.5, 0.7, m1.r) * (1.0 - day) * smoothstep(0.02, 0.06, land);
			vec3 lc = alb * (sunlight * max(mu * 1.1 + 0.05, 0.0) * 1.35 * clamp(relief, 0.35, 1.8) + amb) + vec3(1.0, 0.62, 0.25) * city * 0.35;
			col = mix(lc, col, water);
		} else if (kind == 4) {
			float wob = textureLod(terrain, uv0, lod_for(foot, tile_n[0])).r - 0.5;
			float wob2 = textureLod(terrain, uv1 * vec2(0.35, 1.0), lod1).r - 0.5;
			float bl = lat * 15.0 + wob * 1.6 + wob2 * 0.9;
			float band = sin(bl) * 0.6 + sin(bl * 2.7 + 1.3) * 0.4;
			alb = mix(ground_col * 0.55, mix(ground_col, vec3(0.85, 0.78, 0.66), 0.45), smoothstep(-0.8, 0.9, band));
			alb *= 0.88 + 0.24 * m1.b;
			col = alb * (sunlight * max(mu, 0.0) * 1.25 + amb);
		} else {
			float l1 = lod1;
			vec3 c1 = textureLod(detail, uv1, l1).rgb;
			vec3 c2 = textureLod(detail, tile_uv(2, along, z), lod_for(foot, tile_n[2])).rgb;
			vec3 c3 = textureLod(detail, tile_uv(3, along, z), lod_for(foot, tile_n[3])).rgb;
			vec2 eo = vec2(0.0042, 0.0034);
			float k1 = textureLod(detail, uv1 + eo, l1).r;
			float k2 = textureLod(detail, tile_uv(2, along, z) + eo, lod_for(foot, tile_n[2])).r;
			float k3 = textureLod(detail, tile_uv(3, along, z) + eo, lod_for(foot, tile_n[3])).r;
			float cr_amt = kind == 1 ? 1.0 : (kind == 2 ? 0.42 : 0.15);
			relief = 1.0 + ((c1.r - k1) * 7.0 + (c2.r - k2) * 7.0 * near1 + (c3.r - k3) * 5.0 * near2) * cr_amt;
			float w1 = textureLod(terrain, uv1 + vec2(0.012, 0.016), lod1).g;
			relief += (w1 - m1.g) * (kind == 1 ? 1.0 : 2.4);
			float broad = textureLod(terrain, uv0, lod_for(foot, tile_n[0])).r;
			float mare = smoothstep(0.50, 0.62, broad * 0.8 + m1.r * 0.2);
			alb = ground_col * mix(1.06, kind == 1 ? 0.52 : 0.62, mare);
			if (kind == 2) {
				alb = mix(alb, vec3(0.50, 0.27, 0.14), smoothstep(0.45, 0.65, m1.b) * 0.55);
				alb = mix(alb, vec3(0.86, 0.85, 0.86), smoothstep(0.86, 0.91, abs(lat) + (m1.r - 0.5) * 0.12));
			}
			alb *= 0.80 + 0.40 * m2.r;
			alb *= mix(1.0, 0.70 + 0.60 * g3.g, 0.6 * near2 + 0.4 * near3);
			alb *= mix(1.0, 0.80 + 0.4 * c3.g, near1);
			col = alb * (sunlight * max(mu * 1.05 + 0.04, 0.0) * 1.45 * clamp(relief, 0.15, 2.2) + amb);
		}
		// thin cloud shadows
		if (cloud_h > 0.0 && kind != 4) {
			float cs = textureLod(terrain, tile_uv(1, along + 900.0 + cloud_drift, z) * vec2(1.6, 1.6), lod1 + 1.0).b * 0.6
				+ textureLod(terrain, tile_uv(2, along + 900.0 + cloud_drift, z) * 0.9, lod_for(foot, tile_n[2]) + 1.0).b * 0.4;
			col *= 1.0 - 0.42 * smoothstep(1.0 - cloud_cover, 1.22 - cloud_cover, cs);
		}
	} else if (!hit) {
		// ---- stars, fixed to the sky
		float ct = cos(turn);
		float st = sin(turn);
		vec3 sd = vec3(d.x * ct + d.y * st, -d.x * st + d.y * ct, d.z);
		// Cube faces, so the sky has no pole for the pattern to converge on.
		vec3 ad = abs(sd);
		vec3 face = ad.x > ad.y && ad.x > ad.z ? vec3(sd.yz / ad.x, sd.x > 0.0 ? 1.0 : 2.0)
				: (ad.y > ad.z ? vec3(sd.xz / ad.y, sd.y > 0.0 ? 3.0 : 4.0) : vec3(sd.xy / ad.z, sd.z > 0.0 ? 5.0 : 6.0));
		vec2 su = face.xy;
		for (int k = 0; k < 2; k++) {
			float sc = k == 0 ? 75.0 : 170.0;
			vec2 g = su * sc;
			vec2 id = floor(g);
			float h = hash(id + float(k) * 37.0 + face.z * 311.0);
			vec2 o = vec2(hash(id + 7.1), hash(id + 3.3)) * 0.7 + 0.15;
			float r = length((fract(g) - o) / sc) * focal;
			float mag = pow(fract(h * 91.7), 9.0) * 2.2 + 0.05;
			float tw = 0.85 + 0.15 * sin(clock * 1.6 + h * 60.0);
			vec3 tint = mix(vec3(1.0, 0.80, 0.62), vec3(0.70, 0.82, 1.0), fract(h * 17.3));
			stars += tint * mag * tw * exp(-r * r * 0.9) * step(k == 0 ? 0.88 : 0.95, h);
		}
		float band = exp(-pow((dot(sd, vec3(0.436, 0.775, 0.457)) + 0.10) / 0.22, 2.0));
		vec3 w3 = ad * ad * ad;
		w3 /= w3.x + w3.y + w3.z;
		float dust = dot(w3, vec3(textureLod(terrain, sd.yz * 0.42, 0.0).r, textureLod(terrain, sd.xz * 0.42, 0.0).r, textureLod(terrain, sd.xy * 0.42, 0.0).r));
		float dust2 = dot(w3, vec3(textureLod(terrain, sd.yz * 1.3, 0.0).g, textureLod(terrain, sd.xz * 1.3, 0.0).g, textureLod(terrain, sd.xy * 1.3, 0.0).g));
		stars += vec3(0.020, 0.022, 0.032) * band * smoothstep(0.35, 0.75, dust) * (1.1 - dust2);
	}

	// ---- clouds
	float tc = -1.0;
	float ca = 0.0;
	float cloudy = 0.0;
	vec3 cc = vec3(0.0);
	if (cloud_h > 0.0) {
		float hc = cam_h - cloud_h;
		float bc = d.y * (radius + cam_h);
		float c2 = hc * (2.0 * radius + cam_h + cloud_h);
		float dc = bc * bc - c2;
		if (dc > 0.0) {
			if (hc < 0.0) { tc = -bc + sqrt(dc); if (bc > 0.0) { tc = -c2 / (bc + sqrt(dc)); } }
			else if (bc < 0.0) { tc = c2 / (-bc + sqrt(dc)); }
		}
		if (tc > 0.0 && tc < t) {
			vec3 p = vec3(d.x * tc, d.y * tc + cam_h, d.z * tc);
			float yp = (p.y + radius) * cb.x - p.z * cb.y;
			float z = (p.y + radius) * cb.y + p.z * cb.x;
			float al = radius * atan(p.x, yp);
			vec3 nw = normalize(vec3(p.x, yp, z));
			float gr = max(abs(dot(d, normalize(vec3(p.x, p.y + radius, p.z)))), 0.02);
			float ft = tc / focal / sqrt(gr);
			float ad = al + cloud_drift;
			float ct = cos(turn);
			float st = sin(turn);
			vec2 face = vec2(nw.x * ct + nw.y * st, -nw.x * st + nw.y * ct);
			bool cap = abs(nw.z) > 0.5;
			vec2 u0 = cap ? face * tile_n[0] * 0.318 : tile_uv(0, ad, z) * 2.0;
			vec2 u1 = cap ? face * tile_n[1] * 0.255 : tile_uv(1, ad, z) * 1.6;
			float c0 = textureLod(terrain, u0 + 0.21, lod_for(ft, tile_n[0] * 2.0)).r;
			float ld = lod_for(ft, tile_n[1] * 1.6);
			float big = textureLod(terrain, u1, ld).b;
			float mid = textureLod(terrain, tile_uv(2, ad, z) * 0.9, lod_for(ft, tile_n[2] * 0.9)).b;
			float fin = textureLod(terrain, tile_uv(2, ad, z) * 4.3, lod_for(ft, tile_n[2] * 4.3)).b;
			float keep = exp(-ft / 40.0);
			float den = big * 0.6 + mix(0.5, mid, keep) * 0.30 + mix(0.5, fin, exp(-ft / 9.0)) * 0.10 + (c0 - 0.5) * 0.55;
			float edge = 1.0 - cloud_cover;
			ca = smoothstep(edge, edge + 0.20, den) * (0.93 - 0.2 * step(hc, 0.0));
			vec2 lo = normalize(L0.xz + 1e-4) * 0.012;
			float sh = textureLod(terrain, u1 + lo, ld).b * 0.6 + textureLod(terrain, tile_uv(2, ad, z) * 0.9 + lo * 2.5, lod_for(ft, tile_n[2] * 0.9)).b * 0.4;
			float lit = clamp(0.72 + (big * 0.6 + mid * 0.4 - sh) * 3.4, 0.30, 1.25);
			float mu = dot(nw, L0);
			vec3 sl = mix(vec3(1.0, 0.40, 0.18), vec3(1.0, 0.96, 0.91), smoothstep(-0.02, 0.32, mu)) * smoothstep(-0.14, 0.18, mu);
			if (hc < 0.0) { lit = mix(lit, 1.05 - 0.55 * smoothstep(edge, edge + 0.32, den), 0.7); }
			cc = cloud_col * (sl * lit * 1.02 + sky_glow * 0.36 * smoothstep(-0.1, 0.2, mu) + 0.006);
			ca *= smoothstep(0.0, 350.0, abs(hc) + 60.0);
			if (tile_n[1] < 2.0) { ca = 0.0; }
		}
	}

	// ---- atmosphere along the ray
	if (air_top > 0.0 && scatter.b + scatter.r > 0.0) {
		float ba = d.y * (radius + cam_h);
		float ht = cam_h - air_top;
		float ct2 = ht * (2.0 * radius + cam_h + air_top);
		float da = ba * ba - ct2;
		if (da > 0.0) {
			float sq = sqrt(da);
			float t0 = ht > 0.0 ? ct2 / (-ba + sq) : 0.0;
			float t1 = -ba + sq;
			if (ba < 0.0 && ht > 0.0 || ht <= 0.0) {
				t1 = min(t1, t);
				vec3 sum = vec3(0.0);
				float msum = 0.0;
				vec3 sum_m = vec3(0.0);
				float od = 0.0;
				float odc = 0.0;
				float len = max(t1 - t0, 0.0);
				float bias = ht > 0.0 ? 1.0 : 2.0;
				float prev = 0.0;
				float jit = hash(FRAGCOORD.xy) - 0.5;
				for (int i = 0; i < 9; i++) {
					float f1 = pow(float(i + 1) / 9.0, bias);
					float ds = (f1 - prev) * len;
					float s = t0 + (mix(prev, f1, 0.5 + jit * 0.35)) * len;
					float s0 = t0 + prev * len;
					prev = f1;
					float y = d.y * s;
					float al = cam_h + y + (s * s - y * y) / (2.0 * (radius + cam_h + y));
					float den = exp(-max(al, 0.0) / air_h) * smoothstep(air_top, air_top * 0.7, al);
					float seg = den * ds;
					od += seg * 0.5;
					odc += seg * clamp((tc - s0) / max(ds, 1e-3), 0.0, 1.0);
					vec3 pn = normalize(vec3(d.x * s, d.y * s + radius + cam_h, d.z * s));
					float mus = dot(pn, L);
					float path = air_h * den / (max(mus, 0.0) + 0.14 * exp(-max(mus, 0.0) * 5.0) + 0.02);
					vec3 sunT = exp(-(scatter + haze * 0.35) * path) * smoothstep(-0.20, 0.10, mus);
					vec3 vt = exp(-(scatter + haze) * od);
					sum += sunT * vt * seg;
					sum_m += sunT * vt * seg;
					od += seg * 0.5;
				}
				float cs = dot(d, L);
				float ph = 0.0597 * (1.0 + cs * cs) + 0.018;
				float g = 0.74;
				float phm = 0.0796 * (1.0 - g * g) / pow(1.0 + g * g - 2.0 * g * cs, 1.5);
				vec3 ins = E_SUN * (sum * scatter * ph + sum_m * haze * (phm + 0.012)) * air_tint;
				vec3 T = exp(-(scatter + haze) * od);
				if (tc > 0.0 && ca > 0.0) {
					vec3 Tc = exp(-(scatter + haze) * odc);
					vec3 part = clamp((1.0 - Tc) / max(1.0 - T, vec3(1e-4)), 0.0, 1.0);
					col = mix(col * T + ins, cc * Tc + ins * part, ca);
				} else {
					col = col * T + ins;
				}
				cloudy = ca;
				ca = 0.0;
				space = exp(-dot(ins, vec3(22.0)));
			}
		}
	}
	if (ca > 0.0) { col = mix(col, cc, ca); cloudy = ca; }

	col += stars * space * (1.0 - cloudy);

	// white-out while crossing the cloud deck
	if (cloud_h > 0.0) {
		float inside = exp(-pow((cam_h - cloud_h) / (cloud_h * 0.07), 2.0)) * 0.55;
		col = mix(col, cloud_col * 0.75 * smoothstep(-0.1, 0.3, L0.y), inside * (0.6 + 0.4 * textureLod(terrain, UV * 0.6 + clock * 0.03, 0.0).b));
	}

	col = 1.0 - exp(-col * 1.35);
	col = mix(vec3(dot(col, vec3(0.2126, 0.7152, 0.0722))), col, 1.06);
	col = pow(max(col, 0.0), vec3(1.0 / 2.2));
	vec2 vg = UV - 0.5;
	col *= 1.0 - dot(vg, vg) * 0.34;
	col += (hash(FRAGCOORD.xy + 0.5) - 0.5) / 255.0;   // dither, so smooth skies do not band
	COLOR = vec4(col + flash * vec3(1.0, 0.75, 0.45), 1.0);
}
