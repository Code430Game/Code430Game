shader_type spatial;
render_mode depth_draw_never, shadows_disabled;

uniform sampler2D outline : source_color, filter_linear, repeat_disable;
instance uniform vec4 mark_color : source_color = vec4(1.0);

void vertex() {
	// Keep the geometry on the clothing. A tiny reverse-Z bias resolves coplanar depth.
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.z += 0.000002 * POSITION.w;
}

void fragment() {
	ALBEDO = mark_color.rgb;
	ROUGHNESS = 1.0;
	ALPHA = texture(outline, UV).a * mark_color.a;
}
