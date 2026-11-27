// Stylized look for pre-rendered buildings, matched to the pixel-art terrain:
//  * 1 px ink outline around the silhouette, and soft ink on strong inner edges
//  * a rim of light on edges facing the light (top-left)
//  * colour posterized into a few tones with the same ordered dither as the ground
//  * warm window glow at night with a soft bloom halo (also spilling past the
//    silhouette), compensated for the day/night CanvasModulate
//  * contact shading where the walls meet the ground (footprint base line)
//  * hover: the real entrance (door mask) brightens with a pulsing warm rim
//  * fade: see-through when the player walks behind the building
shader_type canvas_item;

uniform sampler2D lights_tex : hint_default_black, filter_nearest;
uniform sampler2D door_tex : hint_default_black, filter_nearest;
uniform sampler2D data_tex : hint_default_black, filter_nearest;   // G = faces pointing up (snow)
global uniform float weather_snow;
global uniform float weather_wet;
uniform float hover = 0.0;
uniform vec3 lamp_warm : source_color = vec3(1.0, 0.78, 0.38);
uniform vec3 lamp_hot : source_color = vec3(1.0, 0.95, 0.74);
uniform float bloom = 1.7;
uniform float bloom_radius = 2.5;   // in sprite pixels
uniform float fade = 1.0;
uniform vec3 door_glow : source_color = vec3(1.0, 0.86, 0.48);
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
float lamp_at(vec2 uv) {
	return texture(lights_tex, uv).r;
}

// Soft halo: average lamp intensity on two rings around the pixel.
float halo_at(vec2 uv, vec2 px) {
	float h = 0.0;
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.7853982 + 0.39;
		vec2 d = vec2(cos(a), sin(a)) * px;
		h += lamp_at(uv + d * bloom_radius) * 0.55 + lamp_at(uv + d * bloom_radius * 2.4) * 0.45;
	}
	return h / 8.0;
}

vec3 lamp_color(float gi) {
	return mix(lamp_warm, lamp_hot, smoothstep(0.65, 1.0, gi)) * (0.8 + 0.3 * gi);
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
		if (n > 0.0) {
			COLOR = vec4(outline_color.rgb, outline_color.a * fade);
		} else if (night > 0.01) {
			// Light spilling past the building's edge.
			float h = halo_at(UV, px);
			COLOR = vec4(lamp_warm * tint_comp, clamp(h * bloom * night * 0.9, 0.0, 0.6) * fade);
		} else {
			COLOR = vec4(0.0);
		}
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
		// Snow settles on roofs, ledges and sills in growing patches; rain darkens walls.
		float up = texture(data_tex, UV).g;
		vec2 sp = floor(UV / px);
		float pn = fract(sin(dot(floor(sp / 6.0), vec2(12.9898, 78.233))) * 43758.5453);
		float sn = up * smoothstep(0.15, 0.5, weather_snow + (pn - 0.5) * 0.3);
		col = mix(col * (1.0 - weather_wet * 0.1), mix(vec3(0.72, 0.8, 0.93), vec3(1.0), smoothstep(0.3, 0.85, l)), sn);
		// Gentle saturation boost, then posterize with ordered dither.
		col = mix(vec3(luma(col)), col, saturation);
		float d = (bayer4(floor(UV / px)) - 0.5) * dither;
		col = clamp(floor(col * levels + d + 0.5) / levels, 0.0, 1.0);
		// Windows light up at night.
		// Lamp colour comes from the intensity: warm amber, hot cores in bright windows.
		float gi = lamp_at(UV);
		if (night > 0.01) {
			float k = clamp(gi * night * 2.2, 0.0, 1.0);
			col = mix(col, lamp_color(gi) * tint_comp, k);
			// Bloom: soft light on the wall around lit windows (additive).
			col += lamp_warm * tint_comp * halo_at(UV, px) * bloom * night * (1.0 - k);
		}
		// Hovered: the entrance lights up and gets a pulsing warm rim.
		if (hover > 0.0) {
			float pulse = 0.65 + 0.35 * sin(TIME * 4.5);
			if (texture(door_tex, UV).r > 0.5) {
				col = mix(col, min(col * 1.3 + door_glow * 0.22, vec3(1.0)), hover * pulse);
			} else {
				float rim_m = 0.0;
				for (int i = 0; i < 8; i++) {
					float a = float(i) * 0.7853982;
					rim_m = max(rim_m, texture(door_tex, UV + vec2(cos(a), sin(a)) * px * 1.5).r);
				}
				if (rim_m > 0.5) {
					col = mix(col, door_glow, hover * (0.55 + 0.45 * pulse));
				}
			}
		}
		COLOR = vec4(col, fade);
	}
}
