shader_type spatial;
render_mode specular_disabled;
// Finish platform: a slowly flowing rainbow. Purely decorative — the finish is
// neutral (solid for everyone, never lethal) even though it looks colourful.

uniform float speed = 0.1;
uniform float band_scale = 0.16;
uniform float saturation : hint_range(0.0, 1.0) = 0.6;
uniform float glow = 0.45;

varying vec3 world_pos;

vec3 hsv2rgb(vec3 c) {
	vec4 k = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + k.xyz) * 6.0 - k.www);
	return c.z * mix(k.xxx, clamp(p - k.xxx, 0.0, 1.0), c.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float h = fract((world_pos.x + world_pos.z) * band_scale + world_pos.y * 0.3 + TIME * speed);
	vec3 col = hsv2rgb(vec3(h, saturation, 1.0));
	ALBEDO = col;
	EMISSION = col * glow;
	ROUGHNESS = 0.55;
}
