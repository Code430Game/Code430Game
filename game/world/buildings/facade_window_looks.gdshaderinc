// Shared by opaque kit glass and the window pattern on generated walls.
// Profiles 0–6 are the original house treatments and 7–13 are pack facade styles.
const vec3 GLASS[14] = vec3[](
	vec3(0.10, 0.13, 0.18), vec3(0.10, 0.13, 0.18), vec3(0.16, 0.22, 0.30),
	vec3(0.09, 0.10, 0.12), vec3(0.12, 0.14, 0.16), vec3(0.12, 0.16, 0.20),
	vec3(0.14, 0.20, 0.28), vec3(0.10, 0.13, 0.18), vec3(0.09, 0.10, 0.12),
	vec3(0.13, 0.16, 0.19), vec3(0.16, 0.24, 0.34), vec3(0.12, 0.16, 0.20),
	vec3(0.10, 0.14, 0.16), vec3(0.12, 0.16, 0.17)
);

const int WINDOW_SEED_COUNT = 10007;
const int WINDOW_KIND_STRIDE = 16;
const int WINDOW_SHOP = 1;
const int WINDOW_DOOR = 2;

uniform vec4 window_look_cuts[14];
uniform float window_tv_cut[14];
uniform vec3 sky_tint : source_color = vec3(0.56, 0.70, 0.86);
uniform float night = 0.0;
// World direction toward the sun and how strongly it glints (0 at night, overcast or in fog).
uniform vec3 sun_dir = vec3(0.0, 0.7, -0.7);
uniform float sun_glint = 1.0;

float window_roll(uvec3 id) {
	uint key = (id.x * 31337u + id.y * 17431u + id.z * 8791u) & 65535u;
	key = ((key ^ (key >> 8u)) * 40503u) & 65535u;
	key = ((key ^ (key >> 7u)) * 32719u) & 65535u;
	return float(key ^ (key >> 8u)) / 65536.0;
}

int window_look(int profile, float roll) {
	vec4 cuts = window_look_cuts[profile];
	if (roll < cuts.x) { return 0; }
	if (roll < cuts.y) { return 1; }
	if (roll < cuts.z) { return 2; }
	if (roll < cuts.w) { return 3; }
	if (roll < window_tv_cut[profile]) { return 4; }
	return 5;
}

// By day a pane shows the sky, brighter toward the top, and the same curtains, blinds or office
// lights the window has at night. Shops show a warm interior low in the glass where displays
// stand. All of it fades out as night comes on. A soft diagonal reflection streak slides across
// the glass as the view's reflected ray turns, and brightens where that ray meets the sun, so
// upper windows and storefronts on one wall glint together.
const vec3 DAY_FABRIC_A = vec3(0.62, 0.55, 0.45);
const vec3 DAY_FABRIC_B = vec3(0.42, 0.48, 0.58);
const vec3 DAY_SLATS = vec3(0.72, 0.70, 0.64);
const vec3 DAY_SHOP = vec3(0.34, 0.28, 0.22);

const float GLINT_SLIDE = 2.5;
const float GLINT_WIDTH = 0.08;
const float GLINT_SHARPNESS = 24.0;

vec3 window_day(vec3 glass, int profile, int kind, vec2 pane, float roll, float building_tint,
		vec3 reflect_world) {
	float slide = fract(pane.x + pane.y * 0.6 + GLINT_SLIDE * (reflect_world.x + reflect_world.z));
	float streak = smoothstep(GLINT_WIDTH, 0.0, min(slide, 1.0 - slide));
	float sun = pow(max(dot(reflect_world, sun_dir), 0.0), GLINT_SHARPNESS) * sun_glint;
	vec3 c = mix(glass, sky_tint * 0.5, 0.12 + 0.28 * pane.y)
		+ sky_tint * streak * (0.04 + 0.5 * sun) + vec3(0.6) * sun * 0.35;
	if (kind == WINDOW_SHOP) {
		float displays = smoothstep(0.6, 0.15, pane.y);
		return mix(c, DAY_SHOP * mix(0.7, 1.2, building_tint), 0.45 * displays);
	}
	if (kind == WINDOW_DOOR) {
		return c;
	}
	int look = window_look(profile, roll);
	if (look == 2) {
		float side = 1.0 - smoothstep(0.14, 0.30, pane.x) * smoothstep(0.14, 0.30, 1.0 - pane.x);
		c = mix(c, mix(DAY_FABRIC_A, DAY_FABRIC_B, step(0.5, fract(roll * 7.0))), side * 0.9);
	} else if (look == 3) {
		float drawn = 0.3 + 0.55 * fract(roll * 13.0);
		float slat = step(1.0 - drawn, pane.y) * (1.0 - 0.35 * step(0.7, fract(pane.y * 14.0)));
		c = mix(c, DAY_SLATS, slat * 0.85);
	} else if (look == 5) {
		c += vec3(0.10) * step(0.86, pane.y);
	}
	return c;
}

vec3 window_glass(vec3 tint, float building_tint, float roll, vec3 normal, vec3 view_dir,
		int profile, int kind, vec2 pane, vec3 reflect_world) {
	float grazing = 1.0 - abs(dot(normal, view_dir));
	vec3 glass = tint * mix(0.84, 1.16, building_tint) * mix(0.92, 1.08, roll);
	glass = mix(window_day(glass, profile, kind, pane, roll, building_tint, reflect_world), glass, night);
	return mix(glass, sky_tint, grazing * grazing * mix(0.30, 0.08, night));
}

// Shops by night: most are open and lit, warm or (for some) cool fluorescent, brightest in the
// middle of the pane; the rest are closed with a faint security light. Chosen per building from
// its tint so a shop's windows agree, near and far. Nothing glows by day: the glass stays dark.
const float SHOP_OPEN_SHARE = 0.7;
const float SHOP_COOL_SHARE = 0.2;

vec3 shop_emission(vec2 pane, float building_tint) {
	if (night <= 0.0) {
		return vec3(0.0);
	}
	if (building_tint >= SHOP_OPEN_SHARE) {
		return vec3(0.35, 0.45, 0.6) * 0.05 * night;
	}
	float middle = 1.0 - abs(pane.x - 0.5) * 2.0;
	vec3 light = building_tint < SHOP_COOL_SHARE ? vec3(0.78, 0.9, 1.0) : vec3(1.0, 0.72, 0.42);
	return light * (0.3 + 0.25 * middle) * night;
}

vec3 window_emission(int profile, int kind, vec2 pane, float roll, float clock_s, float building_tint) {
	if (kind == WINDOW_SHOP) {
		return shop_emission(pane, building_tint);
	}
	if (kind == WINDOW_DOOR || night <= 0.0) {
		return vec3(0.0);
	}
	int look = window_look(profile, roll);
	vec3 warm = vec3(1.0, 0.74, 0.39);
	if (look == 1) {  // Lamp in a seeded corner of the room.
		vec2 corner = vec2(roll < window_look_cuts[profile].x + 0.04 ? 0.22 : 0.78, 0.34);
		vec2 delta = pane - corner;
		return warm * (0.32 + 0.63 * exp(-6.0 * dot(delta, delta))) * night;
	}
	if (look == 2) {  // Curtains on both sides of a softly lit pane.
		float opening = smoothstep(0.15, 0.33, pane.x) * smoothstep(0.15, 0.33, 1.0 - pane.x);
		return warm * mix(0.18, 0.69, opening) * night;
	}
	if (look == 3) {  // Horizontal slats.
		float gap = smoothstep(0.42, 0.60, fract(pane.y * 7.0));
		return warm * mix(0.16, 0.73, gap) * night;
	}
	if (look == 4) {  // The television changes brightness slowly and independently per pane.
		float flicker = sin(clock_s * 1.7 + roll * 91.0) * sin(clock_s * 2.3 + roll * 197.0);
		return vec3(0.29, 0.52, 1.0) * (0.48 + 0.17 * flicker) * night;
	}
	if (look == 5) {
		return vec3(0.73, 0.87, 1.0) * 0.74 * night;
	}
	return vec3(0.0);
}
