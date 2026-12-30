// Drifting clouds on a dome high over the arena: two layers of a tileable noise texture scrolling at different
// speeds and directions, lit from the sun side (bright edges towards it, darker bellies away), thinning out
// towards the horizon. Unshaded and blended over the sky; a few texture reads per pixel, cheap on phones.
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, shadows_disabled, fog_disabled, blend_mix;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 lit_color : source_color = vec3(1.0, 0.75, 0.6);
uniform vec3 shade_color : source_color = vec3(0.35, 0.3, 0.4);
uniform vec3 sun_dir = vec3(0.4, 0.3, 0.8);     // towards the sun
uniform float cover = 0.5;                       // 0 clear .. 1 overcast
uniform float speed = 1.0;
uniform float opacity = 0.9;

varying vec3 dir;

void vertex() {
	dir = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
}

float dens(vec2 uv, float t) {
	vec2 mass = texture(noise_tex, uv * 0.36 + vec2(t, t * 0.26)).rg;
	vec2 p = uv + (mass - 0.5) * 0.19;
	float billows = texture(noise_tex, p * 1.07 + vec2(1.9, 0.45) * t).g;
	return dot(mass, vec2(0.65, 0.13)) + billows * 0.28;
}

void fragment() {
	vec3 d = normalize(dir);
	vec2 uv = d.xz / (max(d.y, 0.0) + 0.33);
	float t = TIME * 0.0024 * speed;
	float detail = texture(noise_tex, uv * 2.7 + vec2(t * 4.1, t)).r;
	float den = dens(uv, t) + 0.072 * (detail - 0.5);
	float th = mix(0.67, 0.36, cover);
	float body = smoothstep(th - 0.055, th + 0.16, den);
	vec2 off = normalize(sun_dir.xz + vec2(0.0001)) * 0.065;
	float light = smoothstep(-0.13, 0.15, den - dens(uv + off, t));
	float halo = pow(max(dot(d, normalize(sun_dir)), 0.0), 5.0);
	float edge = 1.0 - smoothstep(th, th + 0.19, den);
	ALBEDO = mix(shade_color, lit_color, 0.11 + light * 0.47 + edge * 0.36)
		+ lit_color * halo * (0.16 + edge * 0.98);
	ALPHA = body * opacity * smoothstep(0.015, 0.17, d.y);
}
