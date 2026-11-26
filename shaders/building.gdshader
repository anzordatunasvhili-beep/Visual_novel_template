// Stylized look for pre-rendered buildings, matched to the pixel-art terrain:
//  * 1 px ink outline around the silhouette, and soft ink on strong inner edges
//  * a rim of light on edges facing the light (top-left)
//  * colour posterized into a few tones with the same ordered dither as the ground
//  * warm window glow at night, compensated for the day/night CanvasModulate
//  * contact shading where the walls meet the ground (footprint base line)
shader_type canvas_item;

uniform sampler2D lights_tex : filter_nearest;
uniform float night = 0.0;
uniform vec3 tint_comp = vec3(1.0);          // 1 / CanvasModulate colour
uniform vec4 outline_color : source_color = vec4(0.10, 0.08, 0.12, 1.0);
uniform float levels = 9.0;
uniform float dither = 0.7;
uniform float ink = 0.45;
uniform float rim = 0.12;
uniform float saturation = 1.12;
// Footprint ground corners in UV (left, bottom/front, right) and base shading.
uniform vec2 base_l = vec2(0.0, 1.0);
uniform vec2 base_b = vec2(0.5, 1.0);
uniform vec2 base_r = vec2(1.0, 1.0);
uniform float base_shade = 0.38;
uniform float base_px = 10.0;

float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x / 2.0 + a.y * a.y * 0.75);
}
float bayer4(vec2 a) {
	return bayer2(0.5 * a) * 0.25 + bayer2(a);
}
float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec4 c = texture(TEXTURE, UV);
	if (c.a < 0.5) {
		float n = texture(TEXTURE, UV + vec2(px.x, 0.0)).a + texture(TEXTURE, UV - vec2(px.x, 0.0)).a
			+ texture(TEXTURE, UV + vec2(0.0, px.y)).a + texture(TEXTURE, UV - vec2(0.0, px.y)).a;
		COLOR = n > 0.0 ? outline_color : vec4(0.0);
	} else {
		vec3 col = c.rgb;
		float l = luma(col);
		// Inner ink: darken the darker side of strong tonal edges.
		float lr = luma(texture(TEXTURE, UV + vec2(px.x, 0.0)).rgb);
		float ld = luma(texture(TEXTURE, UV + vec2(0.0, px.y)).rgb);
		float lu = luma(texture(TEXTURE, UV - vec2(0.0, px.y)).rgb);
		float ll = luma(texture(TEXTURE, UV - vec2(px.x, 0.0)).rgb);
		float jump = max(max(lr, ld), max(lu, ll)) - l;
		col *= 1.0 - smoothstep(0.16, 0.38, jump) * ink;
		// Rim light where the silhouette faces the light.
		float open = (1.0 - texture(TEXTURE, UV - vec2(0.0, px.y)).a) + (1.0 - texture(TEXTURE, UV - vec2(px.x, 0.0)).a);
		col += rim * min(open, 1.0);
		// Darken the foot of the walls so the building sits in the ground.
		float by = UV.x < base_b.x
			? mix(base_l.y, base_b.y, clamp((UV.x - base_l.x) / max(base_b.x - base_l.x, 1e-5), 0.0, 1.0))
			: mix(base_b.y, base_r.y, clamp((UV.x - base_b.x) / max(base_r.x - base_b.x, 1e-5), 0.0, 1.0));
		float above = (by - UV.y) / px.y;
		col *= 1.0 - base_shade * (1.0 - smoothstep(0.0, base_px, above)) * step(-2.0, above);
		// Gentle saturation boost, then posterize with ordered dither.
		col = mix(vec3(luma(col)), col, saturation);
		float d = (bayer4(floor(UV / px)) - 0.5) * dither;
		col = clamp(floor(col * levels + d + 0.5) / levels, 0.0, 1.0);
		// Windows light up at night.
		vec3 glow = texture(lights_tex, UV).rgb;
		col = mix(col, glow * tint_comp * 1.15, clamp(luma(glow) * night * 1.4, 0.0, 1.0));
		COLOR = vec4(col, 1.0);
	}
}
