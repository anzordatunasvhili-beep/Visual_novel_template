// Stylized trees and street lamps (pre-rendered sprites + data image:
// R canopy, G up-facing, B lamp glass), matched to buildings and terrain:
//  * ink outline, ink on strong inner edges, rim light, posterize + dither
//  * canopy tinted per tree with gentle colour variation, optional fruit dots
//  * wind sway: rows above the base shift sideways, more in windy weather
//  * snow settles on up-facing leaves and branches as the ground gets covered
//  * lantern glass glows at night with a bloom halo
//  * a tuft of grass blades in front of the base so it sits in the meadow
shader_type canvas_item;

global uniform float weather_wind;
global uniform float weather_snow;
global uniform float weather_wet;
global uniform float night_amount;
global uniform vec3 night_tint_comp;

uniform sampler2D data_tex : hint_default_black, filter_nearest;
uniform vec3 canopy_tint = vec3(0.37, 0.62, 0.27);
uniform float fruit = 0.0;
uniform vec4 fruit_color : source_color = vec4(0.85, 0.26, 0.23, 1.0);
uniform float seed = 0.0;
uniform vec2 base_uv = vec2(0.5, 0.9);
uniform float sway_amp = 2.5;
uniform float grass_on = 1.0;
uniform vec4 grass[4];
uniform vec4 outline_color : source_color = vec4(0.10, 0.08, 0.12, 1.0);
uniform float levels = 9.0;
uniform float dither = 0.7;
uniform vec3 lamp_hot : source_color = vec3(1.0, 0.93, 0.7);
uniform vec3 lamp_warm : source_color = vec3(1.0, 0.76, 0.36);
// Furniture and doors: hover glow (warm pulsing rim, lifted colours) and
// overall opacity (doors are half see-through until hovered).
uniform float hover = 0.0;
uniform float alpha = 1.0;
uniform vec3 hover_color : source_color = vec3(1.0, 0.86, 0.5);

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031 + seed * 0.37);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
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
	vec2 p = floor(UV / px);
	vec2 b = floor(base_uv / px);
	// Wind sway: the higher the row, the further it leans.
	float h01 = clamp((base_uv.y - UV.y) / max(base_uv.y, 1e-4), 0.0, 1.0);
	float sway = (sin(TIME * 1.6 + seed * 6.3) * 0.65 + sin(TIME * 2.7 + seed * 3.1) * 0.35) * (0.3 + weather_wind * 1.9) * sway_amp;
	float off = round(sway * h01 * h01);
	vec2 uv = UV - vec2(off * px.x, 0.0);
	vec4 c = texture(TEXTURE, uv);
	vec4 d = texture(data_tex, uv);
	vec4 res = vec4(0.0);

	if (c.a < 0.5) {
		float n = texture(TEXTURE, uv + vec2(px.x, 0.0)).a + texture(TEXTURE, uv - vec2(px.x, 0.0)).a
			+ texture(TEXTURE, uv + vec2(0.0, px.y)).a + texture(TEXTURE, uv - vec2(0.0, px.y)).a;
		if (n > 0.0) {
			res = outline_color;
		}
		// Lantern bloom outside the silhouette.
		float halo = 0.0;
		for (int i = 0; i < 8; i++) {
			float a = float(i) * 0.785398 + 0.4;
			halo += texture(data_tex, uv + vec2(cos(a), sin(a)) * px * 3.0).b;
		}
		if (night_amount > 0.01 && halo > 0.0 && res.a == 0.0) {
			res = vec4(lamp_warm * night_tint_comp, clamp(halo / 8.0 * night_amount * 1.6, 0.0, 0.6));
		}
	} else {
		vec3 col = c.rgb;
		// Canopy colour with soft variation across the crown.
		vec3 tint = canopy_tint * (0.9 + 0.2 * vnoise(p * 0.08 + seed * 17.0));
		col = mix(col, col * tint * 1.08, d.r);
		if (fruit > 0.5 && d.r > 0.5 && hash(floor(p / 2.0)) < 0.05) {
			col = fruit_color.rgb * (0.75 + 0.35 * luma(c.rgb));
		}
		// Snow on up-facing surfaces, in patches that grow with the cover.
		float sn = d.g * smoothstep(0.18, 0.55, weather_snow + (vnoise(p * 0.12 + seed * 5.0) - 0.5) * 0.35);
		col = mix(col, mix(vec3(0.74, 0.82, 0.94), vec3(1.0), smoothstep(0.35, 0.85, luma(c.rgb))), sn);
		col *= 1.0 - weather_wet * 0.08 * (1.0 - sn);
		// Ink on strong edges and a rim of light facing the light.
		float l = luma(col);
		float lr = luma(texture(TEXTURE, uv + vec2(px.x, 0.0)).rgb);
		float ld = luma(texture(TEXTURE, uv + vec2(0.0, px.y)).rgb);
		float jump = max(lr, ld) - luma(c.rgb);
		col *= 1.0 - smoothstep(0.18, 0.4, jump) * 0.35;
		float open = (1.0 - texture(TEXTURE, uv - vec2(0.0, px.y)).a) + (1.0 - texture(TEXTURE, uv - vec2(px.x, 0.0)).a);
		col += 0.1 * min(open, 1.0);
		float dd = (bayer4(p) - 0.5) * dither;
		col = clamp(floor(col * levels + dd + 0.5) / levels, 0.0, 1.0);
		// Lantern glass glows at night.
		if (d.b > 0.3 && night_amount > 0.01) {
			col = mix(col, mix(lamp_warm, lamp_hot, d.b) * night_tint_comp, clamp(d.b * night_amount * 1.8, 0.0, 1.0));
		}
		res = vec4(col, 1.0);
	}

	// Grass blades in front of the base (they overlap the trunk a little).
	if (grass_on > 0.5) {
		float dx = p.x - b.x;
		float dy = b.y - p.y;              // pixels above the ground point
		float col_id = floor(p.x / 2.0);
		float hc = hash(vec2(col_id, 7.0));
		float bh = 2.0 + floor(hc * 4.0) * 2.0;
		float width = 11.0 - max(dy, 0.0) * 0.6;
		if (abs(dx) < width && dy >= -2.0 && dy < bh && hc < 0.78) {
			int gi = clamp(int(floor((dy + 2.0) / (bh + 2.0) * 3.0)) + (hash(vec2(col_id, 3.0)) < 0.3 ? 0 : 1), 0, 3);
			vec3 gcol = grass[gi].rgb;
			if (weather_snow > 0.45) {
				gcol = mix(gcol, vec3(0.86, 0.92, 1.0), 0.7);
			}
			res = vec4(gcol, 1.0);
		}
	}
	if (hover > 0.5) {
		float pulse = 0.65 + 0.35 * sin(TIME * 5.0);
		if (c.a < 0.5 && res.a > 0.0) {
			res = vec4(hover_color, pulse);           // glowing outline
		} else if (c.a >= 0.5) {
			res.rgb = mix(res.rgb, res.rgb * 1.18 + hover_color * 0.06, 0.8);
		}
	}
	res.a *= alpha;
	COLOR = res;
}
