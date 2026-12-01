// UI icons rendered from the 3D packs (tools/blender/build_icons.py).
// The PNGs already carry the cel shading and ink outline; this adds:
//  * a soft drop shadow so icons sit on the plum panels
//  * hover: a warm pulsing outline and lifted colours (like hovered furniture)
//  * magic: a slow diagonal shimmer for magic / quest items
//  * sparkle: four-point glints twinkling on the bright facets (gems, items with "fx": "sparkle")
//  * dim: greyed out (can't afford, locked)
shader_type canvas_item;

uniform float hover = 0.0;
uniform float magic = 0.0;
uniform float dim = 0.0;
uniform float sparkle = 0.0;
uniform vec3 sparkle_color : source_color = vec3(1.0, 0.98, 0.92);
uniform float sparkle_cell = 20.0;   // texels between glints
uniform vec3 glow_color : source_color = vec3(1.0, 0.86, 0.5);
uniform vec3 shimmer_color : source_color = vec3(0.85, 0.78, 1.0);
uniform vec2 shadow_offset = vec2(1.5, 2.5);   // texels

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec4 c = texture(TEXTURE, UV);
	vec4 res = c;
	// Drop shadow under the silhouette.
	float sh = texture(TEXTURE, UV - shadow_offset * px).a;
	if (c.a < 0.5 && sh > 0.5) {
		res = vec4(0.06, 0.03, 0.09, 0.35);
	}
	// Hover: glowing ring just outside the ink outline.
	if (hover > 0.5) {
		float ring = 0.0;
		for (int i = 0; i < 8; i++) {
			float a = float(i) * 0.785398;
			ring = max(ring, texture(TEXTURE, UV + vec2(cos(a), sin(a)) * px * 2.0).a);
		}
		float pulse = 0.65 + 0.35 * sin(TIME * 5.0);
		if (c.a < 0.5 && ring > 0.5) {
			res = vec4(glow_color, pulse);
		} else if (c.a >= 0.5) {
			res.rgb = mix(res.rgb, res.rgb * 1.15 + glow_color * 0.08, 0.8);
		}
	}
	// Magic: a bright band sweeping across the icon every few seconds.
	if (magic > 0.5 && c.a >= 0.5) {
		float x = UV.x + UV.y * 0.6 - mod(TIME * 0.45, 3.2) + 0.6;
		float band = smoothstep(0.12, 0.0, abs(x));
		res.rgb += shimmer_color * band * 0.45;
	}
	// Sparkle: twinkling glints, one candidate per cell, shown only where the
	// icon is bright and solid, each flashing briefly at its own time.
	if (sparkle > 0.5) {
		vec2 p = UV / px;
		vec2 base = floor(p / sparkle_cell);
		float star = 0.0;
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec2 cell = base + vec2(float(i), float(j));
				float h = hash(cell);
				vec2 centre = floor((cell + vec2(hash(cell + 3.1), hash(cell + 7.7)) * 0.8 + 0.1) * sparkle_cell) + 0.5;
				vec4 s = texture(TEXTURE, centre * px);
				float lum = dot(s.rgb, vec3(0.299, 0.587, 0.114));
				if (s.a < 0.9 || lum < 0.2) {
					continue;
				}
				float t = fract(TIME * 0.3 + h * 7.0);
				float tw = smoothstep(0.0, 0.08, t) * smoothstep(0.3, 0.1, t);
				vec2 d = abs(p - centre);
				float len = 6.0 + 4.0 * h;
				float arms = max((1.0 - d.x / len) * step(d.y, 0.5), (1.0 - d.y / len) * step(d.x, 0.5));
				float diag = (1.0 - (d.x + d.y) / len) * step(abs(d.x - d.y), 0.5) * 0.7;
				float dot_ = step(length(d), 1.2);
				star = max(star, clamp(max(max(arms, diag), dot_), 0.0, 1.0) * tw);
			}
		}
		// A soft halo first so the glint reads on pale facets too.
		res.rgb = mix(res.rgb, sparkle_color, star);
		res.rgb += sparkle_color * star * 0.35;
		res.a = max(res.a, star);
	}
	if (dim > 0.5) {
		float g = dot(res.rgb, vec3(0.299, 0.587, 0.114));
		res.rgb = vec3(g) * 0.55;
		res.a *= 0.8;
	}
	COLOR = res * COLOR;
}
