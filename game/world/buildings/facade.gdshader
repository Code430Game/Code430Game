shader_type spatial;
render_mode cull_back;

// Procedural facades. UV is in metres (u along the wall, v up from the ground),
// UV2.x is the profile (+20 for a shopfront; -1 for a roof, -2 for trim).
// UV2.y is the seed (+2 when COLOR supplies an authored wall tint).
// Profiles 0–6 preserve the original wall treatments for houses.
// Both presets select the tint and window parameters per vertex, in the same chunk mesh.

const int BRICK_ROW = 7;
const int INDUSTRIAL = 13;
const float SHOPFRONT_FLAG = 20.0;
const float TINT_FLAG = 2.0;

const vec3 TINTS[7] = vec3[](
	vec3(0.60, 0.36, 0.29),  // brick row
	vec3(0.77, 0.75, 0.69),  // stone heritage
	vec3(0.64, 0.63, 0.60),  // apartment block
	vec3(0.42, 0.53, 0.63),  // office glass
	vec3(0.77, 0.79, 0.78),  // office precast
	vec3(0.77, 0.66, 0.49),  // institutional
	vec3(0.50, 0.53, 0.54)   // industrial
);

// Bay width in metres, window fraction across the bay, bottom and top within the storey.
const vec4 WINDOWS[14] = vec4[](
	vec4(3.0, 0.00, 0.00, 0.00),  // plain
	vec4(3.0, 0.45, 0.30, 0.72),  // punched brick
	vec4(1.6, 0.86, 0.12, 0.92),  // glass grid
	vec4(3.6, 0.34, 0.18, 0.84),  // tall stone windows
	vec4(2.6, 0.36, 0.34, 0.68),  // stucco
	vec4(4.0, 0.80, 0.38, 0.80),  // precast bands
	vec4(1.5, 1.00, 0.00, 1.00),  // curtain wall
	vec4(2.8, 0.44, 0.27, 0.75),  // brick row
	vec4(3.6, 0.31, 0.15, 0.86),  // stone heritage
	vec4(2.9, 0.56, 0.30, 0.73),  // apartment block
	vec4(1.8, 0.97, 0.16, 0.88),  // office glass
	vec4(2.4, 0.68, 0.22, 0.80),  // office precast
	vec4(4.2, 0.40, 0.19, 0.83),  // institutional
	vec4(6.0, 0.50, 0.66, 0.85)   // industrial clerestory
);

const vec3 GLASS[14] = vec3[](
	vec3(0.10, 0.13, 0.18), vec3(0.10, 0.13, 0.18), vec3(0.16, 0.22, 0.30),
	vec3(0.09, 0.10, 0.12), vec3(0.12, 0.14, 0.16), vec3(0.12, 0.16, 0.20),
	vec3(0.14, 0.20, 0.28), vec3(0.10, 0.13, 0.18), vec3(0.09, 0.10, 0.12),
	vec3(0.13, 0.16, 0.19), vec3(0.16, 0.24, 0.34), vec3(0.12, 0.16, 0.20),
	vec3(0.10, 0.14, 0.16), vec3(0.12, 0.16, 0.17)
);

uniform float storey_height_m = 3.2;
uniform float night = 0.0;  // 0 by day, 1 at night: lit windows glow
uniform float snow = 0.0;  // add-weather: roofs and trim whiten
uniform float wetness = 0.0;  // walls darken a little in the rain

varying flat int profile;
varying flat float seed;
varying flat int shopfront;
varying flat vec4 windows;
varying flat vec3 glass_colour;
varying vec3 base_colour;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec3 srgb_to_linear(vec3 c) {
	return pow(c, vec3(2.2));
}

vec3 hue_color(float h) {
	return 0.55 + 0.45 * cos(6.28318 * (vec3(h) + vec3(0.0, 0.33, 0.67)));
}

void vertex() {
	shopfront = UV2.x >= SHOPFRONT_FLAG ? 1 : 0;
	profile = int(round(UV2.x - float(shopfront) * SHOPFRONT_FLAG));
	bool tagged = UV2.y >= TINT_FLAG;
	seed = UV2.y - (tagged ? TINT_FLAG : 0.0);
	base_colour = COLOR.rgb;
	if (profile >= BRICK_ROW && !tagged) {
		base_colour = TINTS[profile - BRICK_ROW] * mix(0.96, 1.04, seed);
	}
	int pattern = max(profile, 0);
	windows = WINDOWS[pattern];
	glass_colour = GLASS[pattern];
	if (profile == 6) {
		glass_colour = mix(glass_colour, vec3(0.20, 0.24, 0.26), seed);
	}
}

void fragment() {
	vec3 base = srgb_to_linear(base_colour);
	float u = UV.x;
	float v = UV.y;
	vec3 albedo = base;
	float rough = 0.9;
	float metal = 0.0;
	vec3 glow = vec3(0.0);
	if (profile > 0 && v > 0.0) {
		float storey = floor(v / storey_height_m);
		float sv = fract(v / storey_height_m);           // 0..1 within the storey
		float bay_u = u / windows.x;
		float col = floor(bay_u);
		float su = fract(bay_u);
		float in_col = step(abs(su - 0.5), windows.y * 0.5);
		float in_row = step(windows.z, sv) * step(sv, windows.w);
		float lit = step(0.72, hash21(vec2(col + seed * 97.0, storey + seed * 31.0)));
		vec3 window = glass_colour + vec3(0.55, 0.45, 0.25) * lit * 0.6;
		float is_window = in_col * in_row;
		if (profile == 6) {
			float mull = step(su, 0.04) + step(0.96, su) + step(sv, 0.03);
			window = mix(window, vec3(0.05), clamp(mull, 0.0, 1.0) * 0.8);
		}
		if (storey < 0.5 && (shopfront == 1 || profile == 2)) {
			is_window = step(0.10, sv) * step(sv, 0.88);
			if (shopfront == 1) {
				// awnings over the shop bays only, in a muted seeded colour
				float bay = step(abs(fract(u / 4.0) - 0.5), 0.42);
				float awning = step(0.86, sv) * step(sv, 0.98) * bay;
				vec3 awning_col = mix(hue_color(seed + floor(u / 4.0) * 0.17), vec3(0.45), 0.45) * 0.7;
				base = mix(base, srgb_to_linear(awning_col), awning);
				is_window *= bay;
				window = mix(vec3(0.08, 0.10, 0.12), vec3(0.25, 0.22, 0.16), lit * 0.5);
			}
		}
		albedo = mix(base, window, is_window);
		glow = vec3(1.0, 0.82, 0.55) * lit * is_window * 1.0;
		rough = mix(0.9, 0.25, is_window);
		metal = mix(0.0, 0.1, is_window);
		albedo *= 1.0 - 0.10 * step(sv, 0.04) * (1.0 - is_window);
		albedo *= 0.94 + 0.12 * hash21(vec2(seed, 7.0));
		if (profile == 1 || profile == BRICK_ROW) {
			albedo *= 1.0 - 0.06 * step(fract(v / 0.3), 0.12) * (1.0 - is_window);
		} else if (profile == INDUSTRIAL) {
			albedo *= 1.0 - 0.12 * step(fract(u / 0.32), 0.25) * (1.0 - is_window);
		}
	} else if (profile == -2) {
		albedo = mix(base * 0.75, vec3(0.86, 0.88, 0.92), snow * 0.6);  // trim
		rough = 0.8;
	} else if (profile == -1) {
		albedo = mix(base * 0.85, vec3(0.88, 0.90, 0.94), snow);       // roof
		rough = mix(rough, 0.8, snow);
	}
	albedo *= 1.0 - 0.18 * wetness;
	ALBEDO = albedo;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = glow * night;
}
