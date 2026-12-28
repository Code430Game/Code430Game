shader_type spatial;
render_mode blend_add, unshaded, cull_front, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// The pool of light a street lamp casts at night (add-street-lights-and-signals): one MultiMesh
// instance per lamp, a box around the ground under its luminaire. Drawn from its back faces
// (so it works with the camera inside), it reads the depth buffer, finds the surface seen at
// each pixel and, when that point lies inside the box, adds a soft round falloff by its distance
// across from the lamp, fading out with height above the lamp's foot. So the pool lies on the
// road, the raised sidewalk and slopes alike. Faded in by DayNight's `night`. Instance custom
// data as the lamps' (out, flicker, seed).
uniform float night = 0.0;
uniform vec3 tint : source_color = vec3(1.0, 0.86, 0.62);
uniform float strength = 0.32;
uniform float fade_from_m = 1.0;  // above the lamp's foot, the pool starts fading here
uniform float fade_to_m = 2.6;  // and is gone here
uniform float below_m = 2.0;  // the box's bottom, below the lamp's foot (POOL_BELOW_M)
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

varying float lamp_out;
varying float flicker;
varying float seed;
varying vec3 centre;
varying vec3 half_size;

void vertex() {
	lamp_out = INSTANCE_CUSTOM.r;
	flicker = INSTANCE_CUSTOM.g;
	seed = INSTANCE_CUSTOM.b;
	centre = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	half_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)) * 0.5;
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	view.xyz /= view.w;
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz, 1.0)).xyz;
	vec3 d = world - centre;
	if (abs(d.y) > half_size.y) {
		discard;
	}
	float r = length(d.xz) / half_size.x;
	if (r >= 1.0) {
		discard;
	}
	float fall = 1.0 - smoothstep(0.0, 1.0, r);  // no flat bright core: a soft spot fading out
	float foot_y = centre.y - half_size.y + below_m;
	float lift = 1.0 - smoothstep(fade_from_m, fade_to_m, world.y - foot_y);
	float on = 1.0 - lamp_out;
	if (flicker > 0.5) {
		float n = fract(sin(floor(TIME * 9.0) + seed * 91.7) * 43758.5453);
		on *= n > 0.3 ? 1.0 : 0.1;
	}
	ALBEDO = tint * fall * fall * lift * strength * night * on;
}
