shader_type spatial;
render_mode cull_back;

#include "res://world/buildings/facade_window_looks.gdshaderinc"

// Standalone pieces such as room exits use the same material as the street MultiMeshes.
instance uniform vec4 door_window = vec4(0.0, 0.0, 0.0, 39.0);

varying flat int profile;
varying flat int kind;
varying flat float roll;
varying flat float building_tint;

void vertex() {
	vec4 window = INSTANCE_CUSTOM.w > 0.0 ? INSTANCE_CUSTOM : door_window;
	int style_and_kind = int(window.w);
	profile = style_and_kind % WINDOW_KIND_STRIDE;
	kind = style_and_kind / WINDOW_KIND_STRIDE;
	roll = window_roll(uvec3(window.xyz));
	building_tint = fract(window.x * 0.618034);
}

void fragment() {
	vec3 reflect_world = normalize((INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz);
	ALBEDO = window_glass(GLASS[profile], building_tint, roll, NORMAL, VIEW, profile, kind, UV, reflect_world);
	ROUGHNESS = 0.26;
	METALLIC = 0.1;
	EMISSION = window_emission(profile, kind, UV, roll, TIME, building_tint);
}
