shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled;

uniform vec4 beam_color : source_color = vec4(0.0, 1.0, 1.0, 0.22);
uniform float intensity_boost : hint_range(0.0, 2.0) = 1.0;

void fragment() {
	// UV.y runs 0 (nozzle) -> 1 (surface hit) along CylinderMesh sides.
	float along = clamp(UV.y, 0.0, 1.0);
	float fresnel = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 1.25);
	float end_fade = smoothstep(0.0, 0.06, along) * (1.0 - smoothstep(0.85, 1.0, along) * 0.25);
	float alpha = beam_color.a * fresnel * end_fade * intensity_boost;
	ALBEDO = beam_color.rgb;
	ALPHA = clamp(alpha, 0.0, 0.55);
}
