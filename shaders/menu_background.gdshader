shader_type canvas_item;
// Main-menu "press sheet": warm paper with three drifting process-ink discs
// printed as rotated halftone screens (C 15°, M 75°, Y 0° — real press angles).
// Inks mix subtractively by multiplication, so the overlaps read as
// blue / red / green and the triple overlap prints black — the game's rule.

uniform vec4 paper : source_color = vec4(0.949, 0.933, 0.902, 1.0);
uniform vec4 ink_c : source_color = vec4(0.0, 0.639, 0.878, 1.0);
uniform vec4 ink_m : source_color = vec4(0.902, 0.0, 0.494, 1.0);
uniform vec4 ink_y : source_color = vec4(1.0, 0.831, 0.0, 1.0);

// Size of the ColorRect in canvas units (set by script) so dots keep their size.
uniform vec2 resolution = vec2(1152.0, 648.0);
// Mouse position in -1..1 for a gentle parallax.
uniform vec2 pointer = vec2(0.0);
// Per-ink emphasis (0..1) driven by the hovered menu entry.
uniform vec3 emphasis = vec3(0.0);
// 0 → 1 entry animation.
uniform float intro : hint_range(0.0, 1.0) = 1.0;
// Composition anchor (fraction of the screen) and disc radius (fraction of height).
uniform vec2 anchor = vec2(0.73, 0.52);
uniform float radius_frac = 0.28;
uniform float dot_pitch = 8.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Coverage 0..1 of an ink, rendered as an anti-aliased halftone dot screen.
float halftone(vec2 px, float angle_deg, float coverage) {
	float a = radians(angle_deg);
	mat2 rot = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
	vec2 p = rot * px / dot_pitch;
	vec2 cell = fract(p) - 0.5;
	float d = length(cell);
	// sqrt keeps tone perception roughly linear; 0.75 closes the gaps at full cover.
	float r = sqrt(clamp(coverage, 0.0, 1.0)) * 0.75;
	float aa = max(fwidth(d), 0.02);
	return 1.0 - smoothstep(r - aa, r + aa, d);
}

// Solid core that dissolves into a halftone gradient towards the edge.
float disc_cover(vec2 px, vec2 center, float radius) {
	float d = distance(px, center);
	return 1.0 - smoothstep(radius * 0.5, radius * 1.02, d);
}

void fragment() {
	vec2 px = UV * resolution;
	float t = TIME;
	float h = resolution.y;
	float ease_in = 1.0 - pow(1.0 - clamp(intro, 0.0, 1.0), 3.0);

	vec2 base = anchor * resolution + pointer * vec2(-14.0, -10.0);
	float r = h * radius_frac * mix(0.6, 1.0, ease_in);
	float spread = r * 0.58 * mix(1.6, 1.0, ease_in);

	// Classic three-circle overprint, each disc drifting on its own slow orbit.
	vec2 c_pos = base + spread * vec2(-0.866, 0.5)
		+ vec2(sin(t * 0.21), cos(t * 0.17)) * 10.0 + pointer * vec2(-10.0, -6.0);
	vec2 m_pos = base + spread * vec2(0.866, 0.5)
		+ vec2(cos(t * 0.19 + 1.7), sin(t * 0.23 + 0.4)) * 10.0 + pointer * vec2(-18.0, -12.0);
	vec2 y_pos = base + spread * vec2(0.0, -1.0)
		+ vec2(sin(t * 0.16 + 3.1), cos(t * 0.2 + 2.2)) * 10.0 + pointer * vec2(-26.0, -16.0);

	float cov_c = disc_cover(px, c_pos, r * (1.0 + 0.07 * emphasis.x)) * ease_in;
	float cov_m = disc_cover(px, m_pos, r * (1.0 + 0.07 * emphasis.y)) * ease_in;
	float cov_y = disc_cover(px, y_pos, r * (1.0 + 0.07 * emphasis.z)) * ease_in;

	float hc = halftone(px, 15.0, cov_c);
	float hm = halftone(px, 75.0, cov_m);
	float hy = halftone(px, 0.0, cov_y);

	vec3 col = paper.rgb;
	col *= mix(vec3(1.0), ink_c.rgb, hc * 0.92);
	col *= mix(vec3(1.0), ink_m.rgb, hm * 0.92);
	col *= mix(vec3(1.0), ink_y.rgb, hy * 0.95);

	// Uncoated-paper grain and a soft vignette.
	float grain = hash(floor(px * 0.75)) - 0.5;
	col *= 1.0 + grain * 0.02;
	vec2 v = UV - 0.5;
	col *= 1.0 - dot(v, v) * 0.16;

	COLOR = vec4(col, 1.0);
}
