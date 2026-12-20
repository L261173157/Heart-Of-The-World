shader_type canvas_item;

// Liquid class/shore strength share a nearest-filtered, R8-only texture.
// Keep wave phase continuous across separately loaded 512 px chunks.
varying vec2 world_position;
uniform float preview_time = -1.0;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	float mask_code = floor(texture(TEXTURE, UV).r * 255.0 + 0.5);
	float lava = step(128.0, mask_code);
	float strength = clamp((mask_code - 128.0 * lava) / 127.0, 0.0, 1.0);
	float phase = preview_time < 0.0 ? TIME : preview_time;
	vec2 p = floor(world_position * 0.25) * 4.0;
	float drift = p.y * 0.139 + sin(p.x * 0.035 - phase * 0.46) * 0.81;
	float sheen = smoothstep(0.72, 0.97, sin(drift - phase * 1.44));
	float clusters = smoothstep(0.12, 0.83, sin(p.x * 0.047 + p.y * 0.018 - phase * 0.70));
	float glow = smoothstep(0.4, 0.91, sin(drift * 0.63 + phase * 0.76));
	vec3 water_tone = vec3(0.69, 0.88, 0.78);
	vec3 lava_tone = mix(vec3(0.95, 0.42, 0.12), vec3(1.0, 0.73, 0.26), sheen);
	COLOR = vec4(mix(water_tone, lava_tone, lava), strength * mix(0.25 * sheen * clusters, 0.22 * glow, lava));
}
