shader_type canvas_item;
render_mode unshaded;

uniform vec4 edge_color : source_color;
uniform float strength = 0.0;

void fragment() {
	vec2 edge = abs(UV * 2.0 - 1.0);
	float fade = smoothstep(0.59, 1.0, max(edge.x, edge.y));
	COLOR = vec4(edge_color.rgb, strength * fade * 0.72);
}
