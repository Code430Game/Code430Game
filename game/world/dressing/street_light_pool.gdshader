shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// The pool of light a street lamp casts on the road and sidewalk under it at night
// (add-street-lights-and-signals): one MultiMesh instance per lamp, a flat quad with a soft
// round falloff, faded in by DayNight's `night`. Instance custom data as the lamps' (out,
// flicker, seed).
uniform float night = 0.0;
uniform vec3 tint : source_color = vec3(1.0, 0.86, 0.62);
uniform float strength = 0.32;

varying float lamp_out;
varying float flicker;
varying float seed;

void vertex() {
	lamp_out = INSTANCE_CUSTOM.r;
	flicker = INSTANCE_CUSTOM.g;
	seed = INSTANCE_CUSTOM.b;
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	float fall = 1.0 - smoothstep(0.15, 1.0, r);
	float on = 1.0 - lamp_out;
	if (flicker > 0.5) {
		float n = fract(sin(floor(TIME * 9.0) + seed * 91.7) * 43758.5453);
		on *= n > 0.3 ? 1.0 : 0.1;
	}
	ALBEDO = tint * fall * fall * strength * night * on;
}
