shader_type spatial;
// The horizon past the map's edge (add-map-horizon): flat grass, darker with distance, fading
// into the sky's horizon colour (`sky_tint`, set by DayNight) between fade_start and fade_end
// metres from the camera, so it ends before the far plane without a seam.
render_mode cull_back, diffuse_lambert, specular_disabled;

uniform vec3 grass : source_color = vec3(0.30, 0.36, 0.26);
uniform vec3 sky_tint : source_color = vec3(0.70, 0.76, 0.84);
uniform float night = 0.0;  // set with the other sky shaders; unused here
uniform float fade_start = 2500.0;
uniform float fade_end = 7600.0;
// Set with the other sky shaders; unused here.
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float sun_glint = 0.0;

void fragment() {
	float fade = smoothstep(fade_start, fade_end, length(VERTEX));  // VERTEX is view space here
	vec3 ground = grass * mix(1.0, 0.7, fade);
	ALBEDO = ground * (1.0 - fade);
	EMISSION = sky_tint * fade;  // sky_tint is already the night sky's colour at night
	ROUGHNESS = 1.0;
}
