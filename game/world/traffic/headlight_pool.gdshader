shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// The patch of road a traffic car's headlights light at night: one MultiMesh instance per car,
// a quad fitted to the road ahead of it. Each lamp casts a widening beam, and DayNight
// fades both beams in after dusk.
uniform float night = 0.0;
uniform vec3 tint : source_color = vec3(1.0, 0.92, 0.75);
uniform float strength = 0.5;

varying float lamp_offset;

void vertex() {
	lamp_offset = INSTANCE_CUSTOM.r;
}

float beam(float across, float half_width) {
	return 1.0 - smoothstep(half_width * 0.25, half_width, abs(across));
}

void fragment() {
	float across = UV.x * 2.0 - 1.0;
	float forward = 1.0 - UV.y;
	float center = min(lamp_offset + 0.08 * forward, 0.85);
	float half_width = mix(0.12, 1.0 - center, forward);
	float left = beam(across + center, half_width);
	float right = beam(across - center, half_width);
	float overlap = left + right - left * right;
	float fade = smoothstep(0.0, 0.08, forward) * (1.0 - smoothstep(0.1, 1.0, forward));
	ALBEDO = tint * overlap * fade * strength * night;
}
