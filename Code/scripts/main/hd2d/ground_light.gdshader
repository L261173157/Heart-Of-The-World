shader_type canvas_item;

// Lighting is tied to map coordinates, not the screen or the chunk's UV.
// No screen copy, blur, or per-pixel lights are needed for the daylight pass.
varying vec2 ground_position;
uniform vec4 sun : source_color = vec4(1.0, 0.79, 0.50, 1.0);
uniform vec4 shade : source_color = vec4(0.32, 0.53, 0.71, 1.0);

void vertex() {
	ground_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec2 p = floor(ground_position / 4.0) * 4.0;
	float lane = dot(p, vec2(0.0024, -0.0041));
	float dapple = 0.62 * sin(lane) + 0.26 * sin(dot(p, vec2(0.008, 0.005))) +
		0.12 * cos(dot(p, vec2(0.021, -0.013)));
	float direct = smoothstep(-0.38, 0.53, dapple);
	vec3 base = COLOR.rgb;
	vec3 cool = base * vec3(0.83, 0.88, 0.96) + shade.rgb * 0.025;
	vec3 warm = base * vec3(1.07, 1.035, 0.96) + sun.rgb * 0.036;
	vec3 lit = mix(cool, warm, direct);
	float distance_in_frame = max(abs(SCREEN_UV.x - 0.5), abs(SCREEN_UV.y - 0.5));
	float haze = smoothstep(0.38, 0.52, distance_in_frame) * 0.11;
	COLOR.rgb = mix(lit, lit * vec3(0.79, 0.88, 0.98) + vec3(0.017, 0.030, 0.042), haze);
}
