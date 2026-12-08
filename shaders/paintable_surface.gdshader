shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

const int MAX_STROKES = 256;
const int MAX_SEGMENTS = 2048;

uniform int face_mode = 0; // 0 = XY wall face (Z thickness), 1 = XZ floor face (Y thickness)
uniform vec2 face_size = vec2(8.0, 6.0);
uniform int stroke_count = 0;
uniform int has_baked = 0;

uniform sampler2D strokes_tex : filter_nearest, repeat_disable;
uniform sampler2D segments_tex : filter_nearest, repeat_disable;
uniform sampler2D baked_cmy_tex : filter_linear, repeat_disable;

// Live broad spotlight previews for up to 2 players
uniform int spot0_active = 0;
uniform vec2 spot0_pos = vec2(0.0);
uniform float spot0_radius = 0.9;
uniform vec3 spot0_cmy = vec3(3.0, 0.0, 0.0);
uniform float spot0_firing = 0.0;

uniform int spot1_active = 0;
uniform vec2 spot1_pos = vec2(0.0);
uniform float spot1_radius = 0.9;
uniform vec3 spot1_cmy = vec3(0.0, 3.0, 0.0);
uniform float spot1_firing = 0.0;

varying vec3 v_local_pos;

void vertex() {
	v_local_pos = VERTEX;
}

float sd_tapered_capsule(vec2 p, vec2 a, vec2 b, float ra, float rb) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float denom = dot(ba, ba);
	float h = denom > 1e-6 ? clamp(dot(pa, ba) / denom, 0.0, 1.0) : 0.0;
	return length(pa - ba * h) - mix(ra, rb, h);
}

vec3 apply_spot_preview(vec2 p, vec3 base_rgb, vec3 base_cmy, int active, vec2 spos, float srad, vec3 scmy, float firing, out float spot_boost) {
	spot_boost = 0.0;
	if (active == 0) {
		return base_rgb;
	}
	float sd = length(p - spos) - srad;
	float aa = max(fwidth(sd), 0.006);

	// Soft circular light disk matching exact paint footprint
	float inside = 1.0 - smoothstep(-aa, aa, sd);
	float radial = clamp(1.0 - length(p - spos) / max(srad, 0.01), 0.0, 1.0);
	vec3 preview_cmy = min(vec3(3.0), max(base_cmy, scmy));
	vec3 preview_rgb = vec3(1.0) - preview_cmy / 3.0;
	vec3 spot_rgb = vec3(1.0) - scmy / 3.0;

	// Crisp circular boundary ring right at the exact paint radius
	float ring_half = mix(0.022, 0.032, firing);
	float ring = 1.0 - smoothstep(ring_half - aa, ring_half + aa, abs(sd));

	float fill_strength = mix(0.24, 0.42, firing) * (0.45 + 0.55 * radial);
	vec3 out_rgb = mix(base_rgb, preview_rgb, inside * fill_strength);

	// Make ring visible against both white and dark/colored surfaces
	float luma = dot(out_rgb, vec3(0.299, 0.587, 0.114));
	vec3 ring_col = luma > 0.72 ? mix(spot_rgb, vec3(0.08), 0.25) : mix(spot_rgb, vec3(1.0), 0.35);
	out_rgb = mix(out_rgb, ring_col, ring * mix(0.75, 0.95, firing));
	spot_boost = inside * mix(0.08, 0.22, firing) + ring * 0.25;
	return out_rgb;
}

void fragment() {
	vec2 p = (face_mode == 0) ? v_local_pos.xy : v_local_pos.xz;

	vec3 cmy = vec3(0.0);
	float paint_mask = 0.0;
	float union_sdf = 1e6;

	if (has_baked == 1) {
		vec2 uv = clamp((p / max(face_size, vec2(0.01))) + vec2(0.5), vec2(0.0), vec2(1.0));
		vec4 baked = texture(baked_cmy_tex, uv);
		cmy = baked.rgb * 3.0;
		paint_mask = baked.a;
	}

	int count = min(stroke_count, MAX_STROKES);
	for (int s = 0; s < count; s++) {
		vec4 bounds = texelFetch(strokes_tex, ivec2(s, 1), 0);
		if (p.x < bounds.x - 0.05 || p.x > bounds.z + 0.05 || p.y < bounds.y - 0.05 || p.y > bounds.w + 0.05) {
			continue;
		}

		vec4 info = texelFetch(strokes_tex, ivec2(s, 0), 0);
		vec4 meta = texelFetch(strokes_tex, ivec2(s, 2), 0);
		int seg_start = int(info.w + 0.5);
		int seg_count = int(meta.x + 0.5);

		float min_d = 1e6;
		for (int i = 0; i < seg_count; i++) {
			int idx = seg_start + i;
			if (idx >= MAX_SEGMENTS) {
				break;
			}
			vec4 ab = texelFetch(segments_tex, ivec2(idx, 0), 0);
			vec4 rr = texelFetch(segments_tex, ivec2(idx, 1), 0);
			float d = sd_tapered_capsule(p, ab.xy, ab.zw, rr.x, rr.y);
			min_d = min(min_d, d);
		}

		union_sdf = min(union_sdf, min_d);
		float aa = max(fwidth(min_d), 0.005);
		float cov = 1.0 - smoothstep(-aa, aa, min_d);
		if (cov > 0.001) {
			cmy = mix(cmy, min(vec3(3.0), max(cmy, info.rgb)), cov);
			paint_mask = max(paint_mask, cov);
		}
	}

	vec3 rgb = clamp(vec3(1.0) - cmy / 3.0, 0.0, 1.0);

	// Subtle crisp contour right along the carved white <-> painted boundary
	if (paint_mask > 0.001 && union_sdf < 1e5) {
		float edge_aa = max(fwidth(union_sdf), 0.006);
		float rim = 1.0 - smoothstep(0.014 - edge_aa, 0.014 + edge_aa, abs(union_sdf));
		rgb = mix(rgb, rgb * 0.72, rim * 0.45);
	}

	float is_black = step(2.97, min(cmy.x, min(cmy.y, cmy.z)));

	float boost0 = 0.0;
	float boost1 = 0.0;
	vec3 final_rgb = apply_spot_preview(p, rgb, cmy, spot0_active, spot0_pos, spot0_radius, spot0_cmy, spot0_firing, boost0);
	final_rgb = apply_spot_preview(p, final_rgb, cmy, spot1_active, spot1_pos, spot1_radius, spot1_cmy, spot1_firing, boost1);

	ALBEDO = final_rgb;
	ROUGHNESS = 0.95;
	METALLIC = 0.0;

	if (is_black > 0.5 && (boost0 + boost1) < 0.01) {
		EMISSION = vec3(0.0);
		ALBEDO = vec3(0.0);
	} else {
		float base_emit = mix(0.32, 0.46, paint_mask) * (1.0 - is_black);
		EMISSION = final_rgb * (base_emit + (boost0 + boost1) * 0.5);
	}
}
