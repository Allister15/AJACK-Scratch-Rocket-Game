shader_type spatial;
// LaunchSite turns the APRON line on for the one surface that fades into the terrain. Writing ALPHA anywhere
// would make every surface transparent, and transparent surfaces cast no shadows.
//#define APRON
// Concrete, gravel and painted metal for the launch site. World-space noise, so nothing needs UVs.

uniform vec3 albedo : source_color = vec3(0.5);
uniform float metal = 0.0;
uniform float rough = 0.8;
uniform float stain = 0.5;
uniform float seams = 0.0;          // expansion joints every this many metres, on floors
uniform float fade_radius = 0.0;    // floors dissolve into the terrain beyond this distance
uniform float scorch = 0.0;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D terrain : repeat_enable, filter_linear_mipmap_anisotropic;

uniform vec3 air_col : source_color = vec3(0.55, 0.68, 0.82);
uniform float day = 1.0;

varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 an = abs(wn);
	vec2 uv = an.y > 0.6 ? wp.xz : (an.x > an.z ? wp.zy : wp.xy);
	float g = texture(detail, uv * 0.11).g;
	float big = texture(terrain, uv * 0.017).r;
	float drip = texture(terrain, vec2(uv.x * 0.21, uv.y * 0.02)).g;
	vec3 c = albedo * (0.72 + 0.40 * g) * mix(1.0, 0.70 + 0.60 * big, stain);
	if (an.y < 0.5) { c *= mix(1.0, 0.72 + 0.45 * drip, stain * 0.7); }
	float r = rough + (g - 0.5) * 0.25;
	if (seams > 0.0 && an.y > 0.6) {
		vec2 f = abs(fract(wp.xz / seams + 0.5) - 0.5) * seams;
		float px = max(fwidth(wp.x) + fwidth(wp.z), 0.02);
		c *= 1.0 - 0.45 * (1.0 - smoothstep(0.04, 0.04 + px, min(f.x, f.y))) * smoothstep(0.6, 0.1, px);
		c *= 0.94 + 0.12 * fract(sin(dot(floor(wp.xz / seams + 0.5), vec2(12.98, 78.2))) * 437.5);
	}
	if (scorch > 0.0) {
		float d = length(wp.xz * vec2(0.75, 1.0));
		c *= mix(0.20, 1.0, smoothstep(0.6, 9.0, d + (big - 0.5) * 9.0));
	}
	float air = 1.0 - exp(-length(wp - CAMERA_POSITION_WORLD) / 3200.0);
	ALBEDO = c * (1.0 - air);
	EMISSION = air_col * air * day;
	METALLIC = metal;
	ROUGHNESS = clamp(r, 0.1, 1.0);
#ifdef APRON
	{
		float d = length(wp.xz * vec2(0.8, 1.0)) + (big - 0.5) * 16.0 + (g - 0.5) * 7.0;
		ALPHA = smoothstep(fade_radius, fade_radius * 0.86, d);
	}
#endif
}
