// One diffuse sample and vertex lighting for the distant ruins. Their softer contrast
// separates the playable area from the skyline without fogging particle cards.
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D facade : source_color, filter_linear_mipmap;
uniform vec3 haze : source_color;
uniform vec3 light : source_color;
uniform vec3 sun_dir;
uniform float energy;
varying vec3 lighting;
varying float mist;

void vertex() {
	vec3 world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	float diffuse = max(dot(world_normal, sun_dir), 0.0);
	lighting = (vec3(0.30, 0.34, 0.41) + light * diffuse * 0.65) * energy;
	float distance_m = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	mist = 0.14 + 0.55 * smoothstep(36.0, 205.0, distance_m);
}

void fragment() {
	ALBEDO = mix(texture(facade, UV).rgb * lighting, haze, mist);
}
