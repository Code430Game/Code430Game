shader_type spatial;
// Terrain: grass, or worn pavement where the vertex colour says city ground, darkened while wet and whitened under snow (add-weather). The weather
// controller writes `wetness` and `snow` on the shared material once per frame.
render_mode cull_back;

uniform vec3 base_color : source_color = vec3(0.30, 0.36, 0.26);
uniform vec3 bank_color : source_color = vec3(0.50, 0.48, 0.44);
uniform vec3 asphalt_color : source_color = vec3(0.36, 0.36, 0.35);
uniform vec3 concrete_color : source_color = vec3(0.50, 0.49, 0.46);
uniform float patch_m = 14.0; // size of the patches of asphalt and concrete
uniform float wear_m = 2.5; // size of the stains and the ragged edge against grass
uniform vec3 snow_color : source_color = vec3(0.88, 0.90, 0.94);
uniform float wetness = 0.0;
uniform float snow = 0.0;

varying vec2 ground_at;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// Smooth noise, 0 to 1, one bump per unit.
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	ground_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec3 ground = base_color;
	float city = 1.0 - COLOR.g;
	if (city > 0.0) {
		float wear = noise(ground_at / wear_m);
		float patches = smoothstep(0.42, 0.58, noise(ground_at / patch_m));
		vec3 paving = mix(asphalt_color, concrete_color, patches) * (0.92 + 0.14 * wear);
		ground = mix(base_color, paving, smoothstep(0.35, 0.65, city + (wear - 0.5) * 0.4 * (1.0 - city)));
	}
	vec3 a = mix(bank_color, ground, COLOR.r) * (1.0 - 0.28 * wetness);
	ALBEDO = mix(a, snow_color, snow);
	ROUGHNESS = mix(1.0, 0.8, snow);
	SPECULAR = mix(0.3, 0.45, wetness);
}
