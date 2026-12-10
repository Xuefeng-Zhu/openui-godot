shader_type canvas_item;
render_mode unshaded;

void fragment() {
	float sweep = fract(TIME * 0.65) * 1.8 - 0.4;
	float highlight = 1.0 - smoothstep(0.0, 0.35, abs(UV.x - sweep));
	COLOR.rgb = mix(COLOR.rgb, vec3(1.0), highlight * 0.21);
}
