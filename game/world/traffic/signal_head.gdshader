shader_type spatial;
// Signal heads and walk signals (add-street-lights-and-signals): one mesh holds the housing
// and every lens, each lens marked by its id in the vertex colour's red channel (x 10):
// 0 dark trim, 1 red, 2 amber, 3 green, 4 walk, 5 hand, 7 "whatever is lit" (the far LOD),
// 8 the painted body.
// The vertex colour's green channel marks the modern style: a lighter housing, and lenses drawn
// as an LED dot grid with the green lens an arrow. Walk lenses show the hand and the walking
// figure in both styles (drawn from distance functions over the lens UVs).
// The instance custom data says which lens is lit (r x 10) and whether it flashes (g). The lit
// lens glows in its own colour, brighter after dusk; the others are dark tinted glass.
uniform float day_energy = 0.8;
uniform float night_energy = 3.0;
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float led_cells = 11.0;
uniform vec3 body : source_color = vec3(0.93, 0.66, 0.06);  // school-bus yellow

varying flat int lens;
varying flat int lit;
varying float flash;
varying float modern;

void vertex() {
	lens = int(round(COLOR.r * 10.0));
	modern = COLOR.g;
	lit = int(round(INSTANCE_CUSTOM.r * 10.0));
	flash = INSTANCE_CUSTOM.g;
}

vec3 lens_colour(int k) {
	if (k == 1) return vec3(1.0, 0.12, 0.08);
	if (k == 2) return vec3(1.0, 0.62, 0.08);
	if (k == 3) return vec3(0.15, 1.0, 0.5);
	if (k == 4) return vec3(0.95, 0.95, 0.9);
	if (k == 5) return vec3(1.0, 0.45, 0.1);
	return vec3(0.0);
}

float sd_box(vec2 p, vec2 b) {
	vec2 d = abs(p) - b;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

float sd_capsule(vec2 p, vec2 a, vec2 b, float r) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h) - r;
}

// Distance to lens k's symbol at p (-1..1, y up); negative inside.
float sd_symbol(int k, vec2 p) {
	if (k == 5) {  // the raised hand
		float d = sd_box(p - vec2(0.03, -0.3), vec2(0.3, 0.28)) - 0.06;
		d = min(d, sd_capsule(p, vec2(-0.22, -0.05), vec2(-0.24, 0.5), 0.075));
		d = min(d, sd_capsule(p, vec2(-0.06, -0.05), vec2(-0.07, 0.66), 0.075));
		d = min(d, sd_capsule(p, vec2(0.1, -0.05), vec2(0.11, 0.62), 0.075));
		d = min(d, sd_capsule(p, vec2(0.26, -0.05), vec2(0.28, 0.45), 0.07));
		return min(d, sd_capsule(p, vec2(-0.3, -0.35), vec2(-0.58, 0.0), 0.075));
	}
	if (k == 4) {  // the walking figure
		float d = length(p - vec2(0.06, 0.62)) - 0.14;
		d = min(d, sd_capsule(p, vec2(0.02, 0.38), vec2(-0.04, -0.12), 0.1));
		d = min(d, sd_capsule(p, vec2(-0.04, -0.12), vec2(-0.32, -0.78), 0.08));
		d = min(d, sd_capsule(p, vec2(-0.04, -0.12), vec2(0.26, -0.78), 0.08));
		d = min(d, sd_capsule(p, vec2(0.02, 0.32), vec2(-0.32, -0.02), 0.07));
		return min(d, sd_capsule(p, vec2(0.02, 0.32), vec2(0.34, 0.04), 0.07));
	}
	if (k == 3 && modern > 0.5) {  // straight ahead
		float shaft = sd_box(p - vec2(0.0, -0.3), vec2(0.14, 0.42));
		float head = max(p.y * 0.62 + abs(p.x) * 0.78 - 0.48, -p.y + 0.05);
		return min(shaft, head);
	}
	return sd_box(p, vec2(0.72)) - 0.12;  // a full lens
}

// How much of the lens at uv shows its symbol (1 lit area, 0 dark): smooth on the classic
// heads, a grid of LED dots on the modern ones.
float symbol_mask(int k, vec2 uv) {
	if (modern > 0.5) {
		vec2 cell = floor(uv * led_cells) + 0.5;
		vec2 c = cell / led_cells;
		float dot_in = 1.0 - smoothstep(0.26, 0.4, length(uv * led_cells - cell));
		// Once a dot is smaller than about a pixel the grid would alias into stripes: blend to
		// the symbol's smooth shape at the dots' average brightness instead.
		float px = max(fwidth(uv.x), fwidth(uv.y)) * led_cells;
		float far_mix = smoothstep(0.35, 0.8, px);
		float grid = step(sd_symbol(k, vec2(c.x * 2.0 - 1.0, 1.0 - c.y * 2.0)), 0.0) * dot_in;
		float smooth_shape = (1.0 - smoothstep(-0.04, 0.04, sd_symbol(k, vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0)))) * 0.75;
		return mix(grid, smooth_shape, far_mix);
	}
	if (k == 4 || k == 5) {
		float d = sd_symbol(k, vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0));
		return 1.0 - smoothstep(-0.03, 0.03, d);
	}
	return 1.0;
}

void fragment() {
	if (lens == 0 || lens == 8) {
		vec3 classic = lens == 8 ? body : vec3(0.07, 0.075, 0.08);
		ALBEDO = modern > 0.5 ? vec3(0.3, 0.31, 0.33) : classic;
		ROUGHNESS = modern > 0.5 ? 0.45 : 0.7;
		METALLIC = modern > 0.5 ? 0.5 : 0.0;
	} else {
		int k = lens == 7 ? lit : lens;
		vec3 c = lens_colour(k);
		bool on = lit > 0 && k == lit;
		float blink = flash > 0.5 ? step(0.5, fract(TIME)) : 1.0;
		float m = lens == 7 ? 1.0 : symbol_mask(k, UV);
		ROUGHNESS = 0.25;
		if (on) {
			// Its own light, not the sun's: a dark albedo so a visor's shade cannot dim it.
			ALBEDO = mix(vec3(0.03), c * 0.15, m);
			EMISSION = c * mix(day_energy, night_energy, night) * blink * m;
		} else {
			ALBEDO = c * (0.04 + 0.06 * m) + vec3(0.02);
		}
	}
}
