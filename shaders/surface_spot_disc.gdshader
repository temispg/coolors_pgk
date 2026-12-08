shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled;

uniform vec4 spot_color : source_color = vec4(0.0, 1.0, 1.0, 0.35);
uniform float firing : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 centered = UV * 2.0 - vec2(1.0);
	float dist = length(centered);
	if (dist > 1.0) {
		discard;
	}
	float aa = max(fwidth(dist), 0.02);
	float fill = (1.0 - smoothstep(1.0 - aa, 1.0, dist)) * (0.35 + 0.65 * (1.0 - dist));
	float ring = 1.0 - smoothstep(0.035 - aa, 0.035 + aa, abs(dist - 0.96));
	float alpha = fill * mix(0.18, 0.36, firing) + ring * mix(0.55, 0.85, firing);
	ALBEDO = spot_color.rgb;
	ALPHA = clamp(alpha, 0.0, 0.85);
}
