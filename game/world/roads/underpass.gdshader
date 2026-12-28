shader_type spatial;
// Passages (UnderpassBuilder, RoadTunnelBuilder). Vertex colours are linear; the inside glows a
// little so it reads in the roof's shadow. The lid on top carries alpha 0 and is ground: the
// terrain's colour, wetness and snow (terrain.gdshader), without the glow.
render_mode cull_back;

uniform vec3 ground_color : source_color = vec3(0.30, 0.36, 0.26);
uniform vec3 snow_color : source_color = vec3(0.88, 0.90, 0.94);
uniform vec3 glow = vec3(0.16, 0.16, 0.15);
uniform float wetness = 0.0;
uniform float snow = 0.0;

void fragment() {
	float inside = step(0.5, COLOR.a);
	vec3 ground = mix(ground_color * (1.0 - 0.28 * wetness), snow_color, snow);
	ALBEDO = mix(ground, COLOR.rgb, inside);
	EMISSION = glow * inside;
	ROUGHNESS = mix(mix(1.0, 0.8, snow), 0.95, inside);
	SPECULAR = mix(mix(0.3, 0.45, wetness), 0.5, inside);
}
