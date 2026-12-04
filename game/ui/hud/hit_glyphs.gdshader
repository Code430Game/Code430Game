shader_type canvas_item;
render_mode unshaded;

// One draw for the outlined victim chevrons (or diamond) and the shooter cross.
uniform vec2 direction_center;
uniform vec2 outward;
uniform float direction_alpha;
uniform float metric = 1.0;
uniform bool rear = false;
uniform bool unknown = false;
uniform vec2 confirm_center;
uniform float confirm_alpha;
varying vec2 pixel;

float segment(vec2 p, vec2 a, vec2 b) {
	vec2 ab = b - a;
	return length(p - a - ab * clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0));
}

float chevron(vec2 p) {
	return min(segment(p, vec2(-22.0, 12.0), vec2(0.0, -12.0)),
			segment(p, vec2(0.0, -12.0), vec2(22.0, 12.0)));
}

vec4 ink(float d, float fade) {
	float outline = 1.0 - smoothstep(4.75, 6.25, d);
	float fill = 1.0 - smoothstep(1.75, 3.25, d);
	return vec4(mix(vec3(0.025, 0.025, 0.035), vec3(1.0, 0.98, 0.87), fill), outline * fade);
}

void vertex() {
	pixel = VERTEX;
}

void fragment() {
	vec2 delta = (pixel - direction_center) / metric;
	vec2 d = vec2(dot(delta, vec2(-outward.y, outward.x)), -dot(delta, outward));
	float distance_to_cue = chevron(d);
	if (unknown) {
		distance_to_cue = segment(abs(d), vec2(18.0, 0.0), vec2(0.0, 16.0));
	} else if (rear) {
		distance_to_cue = min(distance_to_cue, chevron(d + vec2(0.0, 15.0)));
	}
	vec2 c = abs(pixel - confirm_center) / metric;
	float distance_to_cross = segment(c, vec2(5.0), vec2(12.0));
	vec4 cue = ink(distance_to_cue, direction_alpha);
	vec4 cross = ink(distance_to_cross, confirm_alpha);
	float alpha = cross.a + cue.a * (1.0 - cross.a);
	COLOR = vec4((cross.rgb * cross.a + cue.rgb * cue.a * (1.0 - cross.a)) / max(alpha, 0.0001), alpha);
}
