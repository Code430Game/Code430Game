shader_type spatial;
render_mode cull_back;

#include "res://world/buildings/facade_window_looks.gdshaderinc"

// Houses use UVs scaled to a world-space repeat. Other kit walls use their bay and storey coordinates.
// UV2.x holds a legacy treatment or the tiled wall, trim or projected pane flag.
// Projected panes carry the same seed, floor, bay and profile as the relief pieces.
// Negative profiles identify roofs and trim.
// UV2.y is the seed (+2 when COLOR supplies an authored wall tint).
// Profiles 0–6 preserve the original wall treatments and house window looks.
// Both presets select the tint and window parameters per vertex, in the same chunk mesh.

const int BRICK_ROW = 7;
const int INDUSTRIAL = 13;
const float SHOPFRONT_FLAG = 20.0;
const float TINT_FLAG = 2.0;
const int KIT_WALL_FLAG = 128;
const int KIT_TRIM_FLAG = 144;
const int PANE_FLAG = 256;
const int SLATE_TEXTURE = 5;
const int STUCCO_TEXTURE = 6;
// Plaster-only rows of the kit trim atlas, with room for mipmap filtering.
const vec2 PLASTER_ROWS = vec2(0.06, 0.41);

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

uniform float storey_height_m = 3.2;
uniform float snow = 0.0;  // add-weather: roofs and trim whiten
uniform float wetness = 0.0;  // walls darken a little in the rain

uniform sampler2D kit_albedo_0 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kit_normal_0 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kit_orm_0 : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kit_albedo_1 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kit_albedo_2 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kit_normal_2 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kit_orm_2 : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kit_albedo_3 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kit_normal_3 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kit_orm_3 : filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D kit_albedo_4 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D kit_normal_4 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D kit_orm_4 : filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D kit_albedo_5 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D kit_normal_5 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D kit_orm_5 : filter_linear_mipmap_anisotropic, repeat_enable;

varying flat int kit_texture;
varying flat int kit_trim;
varying flat int pane_kind;
varying flat float pane_roll;
varying flat float pane_tint;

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
	int treatment = int(round(UV2.x));
	kit_texture = -1;
	kit_trim = 0;
	pane_kind = -1;
	if (treatment >= PANE_FLAG) {
		int style_and_kind = treatment - PANE_FLAG;
		profile = style_and_kind % WINDOW_KIND_STRIDE;
		pane_kind = style_and_kind / WINDOW_KIND_STRIDE;
		uvec4 grid = uvec4(round(COLOR * 255.0));
		uint key = uint(round(UV2.y));
		pane_roll = window_roll(uvec3(key, grid.x + 256u * grid.y, grid.z + 256u * grid.w));
		pane_tint = fract(float(key) * 0.618034);
	} else if (treatment >= KIT_WALL_FLAG) {
		kit_trim = int(treatment >= KIT_TRIM_FLAG);
		kit_texture = treatment - (kit_trim > 0 ? KIT_TRIM_FLAG : KIT_WALL_FLAG);
		base_colour = COLOR.rgb;
		seed = UV2.y;
	} else {
		shopfront = int(treatment >= int(SHOPFRONT_FLAG));
		profile = treatment - shopfront * int(SHOPFRONT_FLAG);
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
}

void kit_surface(int family, vec2 uv, vec2 dx, vec2 dy, out vec3 albedo, out vec3 bump, out vec3 orm) {
	if (family == 0 || family == 1) {
		albedo = family == 0 ? textureGrad(kit_albedo_0, uv, dx, dy).rgb : textureGrad(kit_albedo_1, uv, dx, dy).rgb;
		bump = textureGrad(kit_normal_0, uv, dx, dy).rgb;
		orm = textureGrad(kit_orm_0, uv, dx, dy).rgb;
	} else if (family == 2 || family == STUCCO_TEXTURE) {
		bool stucco = family == STUCCO_TEXTURE;
		float phase = fract(uv.y * 0.5);
		bool mirrored = phase > 0.5;
		if (stucco) {
			uv.y = mix(PLASTER_ROWS.x, PLASTER_ROWS.y, 1.0 - abs(phase * 2.0 - 1.0));
			float scale = (PLASTER_ROWS.y - PLASTER_ROWS.x) * (mirrored ? -1.0 : 1.0);
			dx.y *= scale;
			dy.y *= scale;
		}
		albedo = textureGrad(kit_albedo_2, uv, dx, dy).rgb;
		bump = textureGrad(kit_normal_2, uv, dx, dy).rgb;
		orm = textureGrad(kit_orm_2, uv, dx, dy).rgb;
		if (stucco) {
			float neutral = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
			albedo = vec3(clamp(neutral * 1.7, 0.0, 1.0));
			if (mirrored) {
				bump.y = 1.0 - bump.y;
			}
		}
	} else if (family == 3) {
		albedo = textureGrad(kit_albedo_3, uv, dx, dy).rgb;
		bump = textureGrad(kit_normal_3, uv, dx, dy).rgb;
		orm = textureGrad(kit_orm_3, uv, dx, dy).rgb;
	} else if (family == 4) {
		albedo = textureGrad(kit_albedo_4, uv, dx, dy).rgb;
		bump = textureGrad(kit_normal_4, uv, dx, dy).rgb;
		orm = textureGrad(kit_orm_4, uv, dx, dy).rgb;
	} else {
		albedo = textureGrad(kit_albedo_5, uv, dx, dy).rgb;
		bump = textureGrad(kit_normal_5, uv, dx, dy).rgb;
		orm = textureGrad(kit_orm_5, uv, dx, dy).rgb;
	}
}

void fragment() {
	// Derivatives must be evaluated before branching across adjacent surface types.
	vec2 tiled_uv = vec2(UV.x, -UV.y);
	vec2 dx = dFdx(tiled_uv);
	vec2 dy = dFdy(tiled_uv);
	vec3 vx = dFdx(VERTEX);
	vec3 vy = dFdy(VERTEX);
	vec3 reflect_world = normalize((INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz);
	if (pane_kind >= 0) {
		ALBEDO = window_glass(GLASS[profile], pane_tint, pane_roll, NORMAL, VIEW, profile, pane_kind, UV, reflect_world);
		ROUGHNESS = 0.26;
		METALLIC = 0.1;
		EMISSION = window_emission(profile, pane_kind, UV, pane_roll, TIME, pane_tint);
	} else if (kit_texture >= 0) {
		vec3 albedo;
		vec3 bump;
		vec3 orm;
		kit_surface(kit_texture, tiled_uv, dx, dy, albedo, bump, orm);
		if (kit_trim > 0 || seed >= TINT_FLAG) {
			albedo *= srgb_to_linear(base_colour);
		}
		vec3 tangent = normalize(vx * dy.y - vy * dx.y);
		vec3 bitangent = normalize(vy * dx.x - vx * dy.x);
		float handedness = sign(dx.x * dy.y - dy.x * dx.y);
		// Godot may import normal maps as RGTC, with blue reconstructed at sampling time.
		bump.xy = bump.xy * 2.0 - 1.0;
		bump.z = sqrt(max(0.0, 1.0 - dot(bump.xy, bump.xy)));
		NORMAL = normalize(NORMAL * bump.z + handedness * (tangent * bump.x - bitangent * bump.y));
		if (kit_texture == SLATE_TEXTURE) {
			albedo = mix(albedo, vec3(0.88, 0.90, 0.94), snow);
		}
		ALBEDO = albedo * (1.0 - 0.18 * wetness);
		AO = orm.r;
		ROUGHNESS = orm.g;
		METALLIC = orm.b;
	} else {
		vec3 base = srgb_to_linear(base_colour);
		float u = UV.x;
		float v = UV.y;
		vec3 albedo = base;
		float rough = 0.9;
		float metal = 0.0;
		vec3 glow = vec3(0.0);
		if (profile > 0 && v > 0.0) {
			bool kit_grid = profile >= BRICK_ROW;
			float row_v = kit_grid ? v : v / storey_height_m;
			float bay_u = kit_grid ? u : u / windows.x;
			float storey = floor(row_v);
			float sv = fract(row_v);
			float col = floor(bay_u);
			float su = fract(bay_u);
			float in_col = step(abs(su - 0.5), windows.y * 0.5);
			float in_row = step(windows.z, sv) * step(sv, windows.w);
			float is_window = in_col * in_row;
			vec2 pane = clamp(vec2((su - 0.5) / max(windows.y, 0.001) + 0.5,
				(sv - windows.z) / max(windows.w - windows.z, 0.001)), vec2(0.0), vec2(1.0));
			int kind = 0;
			if (storey < 0.5 && (shopfront == 1 || profile == 2)) {
				is_window = step(0.10, sv) * step(sv, 0.88);
				pane = vec2(su, clamp((sv - 0.10) / 0.78, 0.0, 1.0));
				if (shopfront == 1) {
					kind = WINDOW_SHOP;
					// Awnings on the legacy generated storefront treatment.
					float bay = step(abs(su - 0.5), 0.42);
					float awning = step(0.86, sv) * step(sv, 0.98) * bay;
					vec3 awning_col = mix(hue_color(seed + col * 0.17), vec3(0.45), 0.45) * 0.7;
					base = mix(base, srgb_to_linear(awning_col), awning);
					is_window *= bay;
				}
			}
			if (kit_grid) {
				// The kit's local +X runs opposite the outer ring's direction.
				pane.x = 1.0 - pane.x;
			}
			if (is_window > 0.0) {
				uint key = uint(round(seed * float(WINDOW_SEED_COUNT)));
				float roll = window_roll(uvec3(key, uint(storey), uint(max(col, 0.0))));
				float building_tint = fract(float(key) * 0.618034);
				vec3 window = window_glass(glass_colour, building_tint, roll, NORMAL, VIEW, profile, kind, pane, reflect_world);
				if (profile == 6) {
					float mull = step(su, 0.04) + step(0.96, su) + step(sv, 0.03);
					window = mix(window, vec3(0.05), clamp(mull, 0.0, 1.0) * 0.8);
				}
				glow = window_emission(profile, kind, pane, roll, TIME, building_tint) * is_window;
				albedo = mix(base, window, is_window);
				rough = mix(0.9, 0.25, is_window);
				metal = mix(0.0, 0.1, is_window);
			} else {
				albedo = base * (1.0 - 0.10 * step(sv, 0.04));
			}
			albedo *= 0.94 + 0.12 * hash21(vec2(seed, 7.0));
			if (profile == 1 || profile == BRICK_ROW) {
				float metres = kit_grid ? v * storey_height_m : v;
				albedo *= 1.0 - 0.06 * step(fract(metres / 0.3), 0.12) * (1.0 - is_window);
			} else if (profile == INDUSTRIAL) {
				albedo *= 1.0 - 0.12 * step(fract(u * windows.x / 0.32), 0.12) * (1.0 - is_window);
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
		EMISSION = glow;
	}
}
