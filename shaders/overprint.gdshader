shader_type canvas_item;
render_mode blend_mul;
// Prints whatever the CanvasItem draws as a transparent ink layer: each draw
// call multiplies the colours beneath it, so overlapping C/M/Y layers mix
// subtractively (C×M = blue, M×Y = red, C×Y = green, C×M×Y = black).

void fragment() {
	// COLOR already holds draw colour × texture (glyph coverage in alpha).
	COLOR = vec4(mix(vec3(1.0), COLOR.rgb, COLOR.a), 1.0);
}
