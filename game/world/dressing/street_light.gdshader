shader_type spatial;
// Street lamps (add-street-lights-and-signals): the pole, arm and luminaire are dull aluminium;
// the luminaire's underside (vertex colour red 0.1) glows warm after dusk. Instance custom
// data: r 1 = this lamp is out, g 1 = it flickers, b = a per-lamp seed for the flicker.
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform vec3 glow : source_color = vec3(1.0, 0.86, 0.62);
uniform float glow_energy = 7.0;

varying float is_lens;
varying float lamp_out;
varying float flicker;
varying float seed;

void vertex() {
	is_lens = COLOR.r;
	lamp_out = INSTANCE_CUSTOM.r;
	flicker = INSTANCE_CUSTOM.g;
	seed = INSTANCE_CUSTOM.b;
}

void fragment() {
	if (is_lens < 0.05) {
		ALBEDO = vec3(0.27, 0.285, 0.295);  // dull aluminium (linear)
		ROUGHNESS = 0.65;
		METALLIC = 0.3;
	} else {
		float on = 1.0 - lamp_out;
		if (flicker > 0.5) {
			float n = fract(sin(floor(TIME * 9.0) + seed * 91.7) * 43758.5453);
			on *= n > 0.3 ? 1.0 : 0.1;
		}
		ALBEDO = mix(vec3(0.35), glow, 0.5);
		ROUGHNESS = 0.3;
		EMISSION = glow * glow_energy * night * on;
	}
}
