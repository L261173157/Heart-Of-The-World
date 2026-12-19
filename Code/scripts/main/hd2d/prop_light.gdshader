shader_type canvas_item;

// Local pixel shading only. Sprite alpha and the original depth-sort anchor survive.
varying float local_y;

void vertex() {
	local_y = VERTEX.y;
}

void fragment() {
	vec4 art = COLOR;
	float upper_left = smoothstep(0.12, 0.94, 1.0 - smoothstep(-64.0, 4.0, local_y));
	float value = max(max(art.r, art.g), art.b);
	vec3 cool = art.rgb * vec3(0.82, 0.89, 1.02);
	vec3 warm = art.rgb * vec3(1.09, 1.045, 0.94) + vec3(0.044, 0.025, 0.009) * value;
	COLOR = vec4(mix(cool, warm, upper_left), art.a);
}
