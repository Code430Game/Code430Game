shader_type spatial;
// Signal heads and walk signals (add-street-lights-and-signals): one mesh holds the housing
// and every lens, each lens marked by its id in the vertex colour's red channel (x 10):
// 0 housing, 1 red, 2 amber, 3 green, 4 walk, 5 hand, 7 "whatever is lit" (the far LOD).
// The instance custom data says which lens is lit (r x 10) and whether it flashes (g). The lit
// lens glows in its own colour, brighter after dusk; the others are dark tinted glass.
uniform float day_energy = 0.8;
uniform float night_energy = 3.0;
uniform float night : hint_range(0.0, 1.0) = 0.0;

varying flat int lens;
varying flat int lit;
varying float flash;

void vertex() {
	lens = int(round(COLOR.r * 10.0));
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

void fragment() {
	if (lens == 0) {
		ALBEDO = vec3(0.07, 0.075, 0.08);
		ROUGHNESS = 0.7;
	} else {
		int k = lens == 7 ? lit : lens;
		vec3 c = lens_colour(k);
		bool on = lit > 0 && k == lit;
		float blink = flash > 0.5 ? step(0.5, fract(TIME)) : 1.0;
		ROUGHNESS = 0.25;
		if (on) {
			ALBEDO = c * mix(0.25, 1.0, blink);
			EMISSION = c * mix(day_energy, night_energy, night) * blink;
		} else {
			ALBEDO = c * 0.1 + vec3(0.02);
		}
	}
}
