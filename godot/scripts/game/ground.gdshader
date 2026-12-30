// The arena floor (see Arena._ground): tiled dirt broken up by large light and dark patches, a concrete square in
// the middle on some maps, and the arena's baked detail masks: grime (cracks, tyre tracks, old scorches), oil and
// water, and patches of dark trodden mud. The ground itself is matte dirt: only oil and puddles are smooth, so
// only they mirror the sky and catch the searchlights and fires.
shader_type spatial;
render_mode cull_back;

uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grime_map : filter_linear_mipmap, repeat_disable;
uniform sampler2D wet_map : filter_linear_mipmap, repeat_disable;
uniform sampler2D water_map : filter_linear_mipmap, repeat_disable;
uniform vec3 tint : source_color = vec3(0.6, 0.55, 0.5);
uniform float tile = 0.28;
uniform float concrete_half = 0.0;
uniform float arena_half = 66.0;
uniform float safe_radius = -1.0;
uniform float mud = 0.0;   // how much of the floor is dark mud
uniform sampler2D pressure : filter_linear, repeat_disable;
uniform float depth_scale = 1.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 uv = wpos.xz / (arena_half * 2.0) + 0.5;
	float height = (32.0 - textureLod(pressure, uv, 0.0).r * 255.0) / 200.0;
	VERTEX.y += height * depth_scale;
	wpos.y += height * depth_scale;
}

void fragment() {
	vec2 p = wpos.xz;
	// the floor texture, plus a second sample turned and scaled so the repeat doesn't show
	vec2 q = p * tile;
	vec3 dirt = texture(dirt_albedo, q).rgb;
	vec3 dirt2 = texture(dirt_albedo, vec2(q.y, -q.x) * 0.61 + 0.27).rgb;
	// Reuse a single wide sample for surface variation and patches of mud.
	vec3 macro = texture(dirt_albedo, p * 0.013 + 0.5).rgb;
	float blend = smoothstep(0.05, 0.42, macro.g);
	dirt = mix(dirt, dirt2, 0.16 + blend * 0.34) * tint * (0.90 + 0.36 * macro.r);
	// dark trodden mud in broad patches with ragged edges
	float mud_k = mud * smoothstep(0.10, 0.36, macro.g);
	dirt *= mix(vec3(1.0), vec3(0.58, 0.48, 0.37), mud_k);
	vec3 n_t = texture(dirt_normal, p * tile).rgb;
	float edge = max(abs(p.x), abs(p.y));
	float conc = concrete_half > 0.0 ? 1.0 - smoothstep(concrete_half - 0.6, concrete_half + 0.6, edge) : 0.0;
	vec3 concrete = texture(concrete_tex, p / 5.0).rgb * 0.95;
	vec3 col = mix(dirt, concrete, conc);
	vec2 duv = p / (2.0 * arena_half) + 0.5;
	float inside = step(0.0, duv.x) * step(duv.x, 1.0) * step(0.0, duv.y) * step(duv.y, 1.0);
	float grime = texture(grime_map, duv).r * inside;
	float wet = texture(wet_map, duv).r * inside;
	float water = texture(water_map, duv).r * inside;
	col *= 1.0 - 0.55 * grime;
	float oil = smoothstep(0.35, 0.75, wet);   // only the real oil slicks, not the faint edge of the mask
	col = mix(col, vec3(0.025, 0.022, 0.02), oil * 0.85);
	col = mix(col, col * 0.3 + vec3(0.015, 0.02, 0.03), water * 0.9);
	// Fine grooves continue between floor vertices. The larger impacts also move the mesh.
	float sink = (texture(pressure, duv).r * 255.0 - 32.0) * 0.005 * inside;
	float track = smoothstep(0.006, 0.062, sink);
	float earth = smoothstep(0.09, 0.32, sink);
	float lip = smoothstep(0.003, 0.075, -sink);
	col *= 1.0 - track * 0.40 + lip * (0.58 + macro.r);
	col = mix(col, col * vec3(0.59, 0.48, 0.38), earth);
	ALBEDO = col;
	if (safe_radius >= 0.0) {
		float edge_m = length(p) - safe_radius;
		float hazard = smoothstep(-0.1, 0.65, edge_m);
		float aa = clamp(fwidth(edge_m), 0.04, 0.65);
		float stripe = 1.0 - smoothstep(0.10, 0.22 + aa, abs(edge_m));
		float rim = 1.0 - smoothstep(0.0, 2.0, abs(edge_m));
		// Keep the tyre tracks, puddles and shadows readable beyond the boundary.
		ALBEDO *= mix(vec3(1.0), vec3(1.22, 0.57, 0.40), hazard);
		EMISSION = vec3(1.0, 0.19, 0.02) * (stripe * 2.6 + rim * 0.16)
			+ vec3(0.05, 0.003, 0.0) * hazard * (0.52 + macro.r);
	}
	ROUGHNESS = mix(0.92, 0.15, max(oil, water));
	SPECULAR = mix(0.18, 0.5, max(oil, water));
	NORMAL_MAP = mix(n_t, vec3(0.5, 0.5, 1.0), max(conc * 0.6, water));
	vec2 px = vec2(1.0 / 512.0, 0.0);
	vec2 slope = vec2(texture(pressure, duv + px.xy).r - texture(pressure, duv - px.xy).r,
		texture(pressure, duv - px.yx).r - texture(pressure, duv + px.yx).r);
	NORMAL_MAP.xy = clamp(NORMAL_MAP.xy + slope * (115.0 / arena_half) * inside, vec2(0.05), vec2(0.95));
	NORMAL_MAP_DEPTH = 0.55;
}
