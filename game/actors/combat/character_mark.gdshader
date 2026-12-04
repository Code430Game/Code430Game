shader_type spatial;
render_mode depth_draw_never, shadows_disabled;

uniform sampler2D outline : source_color, filter_linear, repeat_disable;
instance uniform vec4 mark_color : source_color = vec4(1.0);

const float DEPTH_BIAS_M = 0.002;

void vertex() {
	// Bias coplanar clothing depth by the same small distance at any camera range.
	vec4 view_position = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	view_position.z += DEPTH_BIAS_M;
	POSITION = PROJECTION_MATRIX * view_position;
}

void fragment() {
	ALBEDO = mark_color.rgb;
	ROUGHNESS = 1.0;
	ALPHA = texture(outline, UV).a * mark_color.a;
}
