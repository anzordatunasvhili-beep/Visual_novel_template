// Stylized pixel-art ground, after the "anime grass" look: painterly clumps of
// grass in a few flat cel-shaded tones, dithered between bands, with pixel
// grass blades that sway in the wind, flowers, and dirt roads with organic
// edges and a shadow band where the grass hangs over them. Ponds get rounded,
// wobbly shores, a wet bank, depth, ripples, foam and sparkles. Around building
// footprints the ground gets a gravel apron, contact shading and a cast shadow.
// Weather (global uniforms from the Weather autoload): wet ground darkens and
// grows puddles with rain rings; snow spreads in noise patches that grow and
// join, buries blades and flowers, sparkles; ponds freeze from the shore in.
// Trees cast soft shadows; street lamps pour banded warm light at night.
//
// Everything is computed per art pixel from the tile grid (tile_data), so it
// is fully procedural: no textures, and a different seed gives a different
// field. Palettes and densities come from data/terrain.json (terrain_layer.gd).
shader_type canvas_item;

const int SLOTS = 16;         // kind 0 = not terrain, 1..15 = kinds
const int MAX_BLADE = 8;      // max blade height in art pixels
const int MAX_LEAN = 3;       // max horizontal blade offset in art pixels

uniform sampler2D tile_data : filter_nearest;  // R = kind index, G = flags (1 footprint, 2 near footprint, 4 water, 8 near water)
uniform ivec2 map_size = ivec2(1, 1);
uniform float pixel_size = 2.0;
uniform vec2 tile_size = vec2(64.0, 32.0);
uniform vec2 light_dir = vec2(-1.0, -0.6);     // in tile space
uniform float edge_warp = 0.3;
uniform float clump_scale = 0.55;
uniform float dither = 0.55;
uniform float wind_speed = 1.3;
uniform float wind_strength = 1.0;
uniform float gust_scale = 0.09;
uniform float seed = 0.0;
uniform float max_blades = 0.2;               // highest blade density of any kind
uniform float max_flowers = 0.05;
uniform vec4 palette[96];                      // SLOTS * 6, dark -> light
uniform vec4 kind_a[16];                        // type (1 grass, 2 dirt, 3 water), blades, blade height, flowers
uniform vec4 kind_b[16];                        // wind, pebbles, bank slot (water)
uniform float bank_width = 0.1;
uniform int apron_slot = 0;                    // kind painted in a ring around buildings
uniform float apron = 0.28;                    // ring width in tiles
uniform float ao = 0.3;                        // contact shading at the foot of walls
uniform vec2 shadow_dir = vec2(0.6, -1.0);     // where building shadows fall (tile space)
uniform float shadow_len = 1.5;
uniform float shadow = 0.28;
uniform vec4 lamps[24];                          // x, y (tile space), radius, -
uniform int lamp_count = 0;
uniform vec3 lamp_color = vec3(1.0, 0.78, 0.44);
uniform vec4 snow_pal[6];
uniform vec4 ice_pal[6];
uniform int puddle_slot = 0;                     // water kind used for puddle colours

global uniform float weather_rain;
global uniform float weather_wet;
global uniform float weather_snow;
global uniform float weather_freeze;
global uniform float weather_wind;
global uniform float night_amount;
global uniform vec3 night_tint_comp;
uniform vec4 flower_colors[4];

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

// --- noise -------------------------------------------------------------------
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031 + seed * 0.0137);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Octaves are rotated against each other (and against the tile grid) so the
// value-noise lattice never shows up as streaks along the iso axes.
const mat2 ROT = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));

float fbm(vec2 p) {
	p = ROT * p;
	float a = vnoise(p) * 0.62;
	p = ROT * p * 2.07 + 17.1;
	a += vnoise(p) * 0.28;
	p = ROT * p * 2.01 + 3.7;
	return a + vnoise(p) * 0.10;
}

// 4x4 ordered dither in [0, 1)
float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x / 2.0 + a.y * a.y * 0.75);
}
float bayer4(vec2 a) {
	return bayer2(0.5 * a) * 0.25 + bayer2(a);
}

// --- grid ----------------------------------------------------------------------
vec2 to_tile(vec2 s) {
	float a = s.x / (tile_size.x * 0.5);
	float b = s.y / (tile_size.y * 0.5);
	return vec2((a + b) * 0.5, (b - a) * 0.5);
}

bool in_map(ivec2 c) {
	return c.x >= 0 && c.y >= 0 && c.x < map_size.x && c.y < map_size.y;
}

int kind_at_cell(ivec2 c) {
	if (!in_map(c)) {
		return 0;
	}
	return int(texelFetch(tile_data, c, 0).r * 255.0 + 0.5);
}

int flags_at(ivec2 c) {
	if (!in_map(c)) {
		return 0;
	}
	return int(texelFetch(tile_data, c, 0).g * 255.0 + 0.5);
}

ivec2 cell_of(vec2 t) {
	return ivec2(floor(t + 0.5));
}

int ktype(int k) {
	return int(kind_a[k].x + 0.5);
}

// Terrain kind with organic, noise-warped borders. Terrain may creep a little
// over neighbouring non-terrain tiles but never leaves a hole in its own tile.
int raw_kind(vec2 t) {
	vec2 w = vec2(vnoise(t * 1.9 + 3.1), vnoise(t * 1.9 + 41.7)) - 0.5;
	int k = kind_at_cell(ivec2(floor(t + w * 2.0 * edge_warp + 0.5)));
	if (k == 0) {
		k = kind_at_cell(cell_of(t));
	}
	return k;
}

// --- water: a smoothed mask, so ponds get round, wobbly shores ------------------
float wcell(ivec2 c) {
	return (flags_at(c) & 4) != 0 ? 1.0 : 0.0;
}

float water_field(vec2 t) {
	vec2 b = floor(t);
	vec2 f = fract(t);
	f = f * f * (3.0 - 2.0 * f);
	ivec2 i = ivec2(b);
	float v = mix(mix(wcell(i), wcell(i + ivec2(1, 0)), f.x), mix(wcell(i + ivec2(0, 1)), wcell(i + ivec2(1, 1)), f.x), f.y);
	return v + (vnoise(ROT * t * 2.2 + 13.0) - 0.5) * 0.26;
}

int water_kind(vec2 t) {
	ivec2 i = ivec2(floor(t));
	for (int n = 0; n < 4; n++) {
		ivec2 c = i + ivec2(n % 2, n / 2);
		if ((flags_at(c) & 4) != 0) {
			return kind_at_cell(c);
		}
	}
	return 0;
}

// Land kind near water: never water itself (the shore is decided by the field).
int land_kind(vec2 t) {
	int k = raw_kind(t);
	if (k > 0 && ktype(k) == 3) {
		ivec2 c = cell_of(t);
		k = 0;
		for (int n = 0; n < 4; n++) {
			ivec2 o = n == 0 ? ivec2(1, 0) : (n == 1 ? ivec2(-1, 0) : (n == 2 ? ivec2(0, 1) : ivec2(0, -1)));
			int nk = kind_at_cell(c + o);
			if (nk > 0 && ktype(nk) != 3) {
				k = nk;
				break;
			}
		}
	}
	return k;
}

// --- buildings -------------------------------------------------------------------
bool is_fp(vec2 t) {
	return (flags_at(cell_of(t)) & 1) != 0;
}

bool near_fp(vec2 t, float r) {
	if (is_fp(t)) {
		return true;
	}
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.7853982;
		if (is_fp(t + vec2(cos(a), sin(a)) * r)) {
			return true;
		}
	}
	return false;
}

// Darkening of the ground by nearby buildings: contact shading and cast shadow.
float building_shade(vec2 t) {
	if ((flags_at(cell_of(t)) & 2) == 0) {
		return 0.0;
	}
	float s = 0.0;
	float wob = (vnoise(t * 3.3 + 51.0) - 0.5) * 0.08;
	if (near_fp(t, 0.14 + wob)) {
		s = ao;
	} else if (near_fp(t, 0.3 + wob)) {
		s = ao * 0.5;
	}
	vec2 sd = normalize(shadow_dir);
	for (int i = 1; i <= 6; i++) {
		if (is_fp(t - sd * (float(i) / 6.0) * (shadow_len + wob * 3.0))) {
			s = max(s, shadow);
			break;
		}
	}
	return s;
}

// The kind painted at a point: water by the smoothed field, a wet bank around
// it, a gravel apron around buildings, otherwise the (warped) tile kind.
int kind_at(vec2 t) {
	int fl = flags_at(cell_of(t));
	int k;
	if ((fl & 12) != 0) {
		float wf = water_field(t);
		int wk = water_kind(t);
		if (wf > 0.5 && wk > 0) {
			return wk;
		}
		k = land_kind(t);
		int bank = wk > 0 ? int(kind_b[wk].z + 0.5) : 0;
		if (bank > 0 && k > 0 && wf > 0.5 - bank_width) {
			return bank;
		}
	} else {
		k = raw_kind(t);
	}
	if ((fl & 2) != 0 && apron_slot > 0 && k > 0 && ktype(k) != 3) {
		if (near_fp(t, apron + (vnoise(t * 3.1 + 9.0) - 0.5) * 0.18)) {
			return apron_slot;
		}
	}
	return k;
}

vec2 art_to_tile(vec2 ap) {
	return to_tile((ap + 0.5) * pixel_size);
}

float wind_at(vec2 world) {
	float wave = sin(TIME * wind_speed * 2.0 - (world.x * 0.011 + world.y * 0.023));
	float gust = vnoise(world * gust_scale * 0.05 - vec2(TIME * wind_speed * 0.35, TIME * wind_speed * 0.12));
	return (wave * 0.35 + (gust - 0.35) * 1.4) * wind_strength * (0.55 + weather_wind * 1.6);
}

// --- shading -------------------------------------------------------------------
float clump(vec2 t) {
	vec2 q = ROT * ROT * t * clump_scale;
	q += (vec2(vnoise(q * 0.9 + 5.0), vnoise(q * 0.9 + 9.0)) - 0.5) * 1.3;
	return fbm(q);
}

// Continuous brightness of the grass ground; banded later into palette tones.
float grass_value(vec2 t, vec2 world) {
	vec2 ld = normalize(light_dir);
	float c = clump(t);
	float lit = (c - clump(t + ld * 0.3)) * 3.2;        // slope facing the light
	float tone = vnoise(ROT * t * 0.11 + 31.0);                // big yellow/teal patches
	float v = 0.42 + (c - 0.5) * 0.85 + lit + (tone - 0.5) * 0.35;
	float g = wind_at(world);
	v += smoothstep(0.55, 0.95, g) * 0.13;               // light sweeping over the meadow
	return v;
}

int band(float v, vec2 ap, int top) {
	float d = (bayer4(ap) - 0.5) * dither;
	return clamp(int(floor(v * 6.0 + d)), 0, top);
}

vec4 pal(int k, int i) {
	return palette[k * 6 + clamp(i, 0, 5)];
}

// --- weather helpers ---------------------------------------------------------------
// Snow lies where a slow noise field is below the cover amount, so it starts as
// scattered patches that grow and join. Roads (dirt) hold a bit less.
float snow_field(vec2 t) {
	return fbm(ROT * t * 0.32 + 100.0) * 0.75 + vnoise(t * 1.7 + 40.0) * 0.25;
}
float snow_cover(vec2 t, int k) {
	float cover = weather_snow * 1.2 - 0.1 - (ktype(k) == 2 ? 0.12 : 0.0);
	return cover - snow_field(t);              // > 0: covered (value = depth into the patch)
}

// Expanding rain rings (ellipses on the iso ground), in art pixels.
float rain_ring(vec2 ap) {
	vec2 cell = floor(ap / 9.0);
	float h = hash12(cell + 61.0);
	if (h > weather_rain) {
		return 0.0;
	}
	vec2 c = (cell + vec2(hash12(cell + 2.0), hash12(cell + 5.0))) * 9.0;
	float ph = fract(TIME * 1.1 + h * 7.0);
	float d = length((ap - c) * vec2(1.0, 2.0));
	return (abs(d - ph * 6.0) < 0.75 && ph < 0.8) ? 1.0 : 0.0;
}

bool tree_at(ivec2 c) {
	return (flags_at(c) & 16) != 0;
}
vec2 tree_jitter(ivec2 c) {
	int bj = int(texelFetch(tile_data, c, 0).b * 255.0 + 0.5);
	return (vec2(float(bj % 16), float(bj / 16)) / 15.0 - 0.5) * 0.6;
}
// Soft shadow blob cast by a tree, plus a dark ring around the trunk.
float tree_shade(vec2 t) {
	if ((flags_at(cell_of(t)) & 32) == 0) {
		return 0.0;
	}
	float s = 0.0;
	vec2 sd = normalize(shadow_dir);
	vec2 tc = t - sd * 0.45;
	for (int n = 0; n < 4; n++) {
		ivec2 c = ivec2(floor(tc)) + ivec2(n % 2, n / 2);
		if (tree_at(c)) {
			vec2 ctr = vec2(c) + tree_jitter(c);
			float r = 0.42 + (vnoise(t * 3.0 + 3.0) - 0.5) * 0.12;
			if (length(tc - ctr) < r) {
				s = max(s, shadow * 0.85);
			}
			if (length(t - ctr) < 0.16) {
				s = max(s, ao);
			}
		}
	}
	return s;
}

float luma_of(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

float lamp_light(vec2 t) {
	float l = 0.0;
	for (int i = 0; i < 24; i++) {
		if (i >= lamp_count) {
			break;
		}
		float d = length(t - lamps[i].xy) / lamps[i].z;
		l += pow(clamp(1.0 - d, 0.0, 1.0), 1.6);
	}
	return min(l, 1.2);
}

void fragment() {
	vec2 ap = floor(local_pos / pixel_size);
	vec2 t = art_to_tile(ap);
	vec2 world = (ap + 0.5) * pixel_size;
	int k = kind_at(t);
	vec4 col = vec4(0.0);
	float bs = max(building_shade(t), tree_shade(t));
	float scov = (k > 0 && weather_snow > 0.01) ? snow_cover(t, k) : -1.0;
	bool snowy = scov > 0.0;

	if (k > 0) {
		if (ktype(k) == 3) {
			// Water: darker in the middle, drifting ripple lines, shade under the
			// bank facing the light, a breathing foam line and sparkles.
			float wf = water_field(t);
			float deep = 0.25 * (water_field(t + vec2(0.7, 0.0)) + water_field(t - vec2(0.7, 0.0))
				+ water_field(t + vec2(0.0, 0.7)) + water_field(t - vec2(0.0, 0.7)));
			float v = 0.64 - smoothstep(0.55, 1.0, deep) * 0.42 - bs;
			float rp = sin(world.x * 0.045 - world.y * 0.11 + TIME * 1.1 + vnoise(t * 1.4 + TIME * 0.12) * 5.0);
			v += step(0.9, rp) * 0.18;
			vec2 ld = normalize(light_dir);
			if (water_field(t + ld * 0.2) < 0.5) {
				v -= 0.24;
			}
			int idx = band(v, ap, 4);
			if (wf < 0.555 + sin(TIME * 1.6 + vnoise(t * 3.0) * 6.0) * 0.025) {
				idx = 4;
			}
			if (hash12(ap * 0.91 + floor(TIME * 2.5)) < 0.004) {
				idx = 5;
			}
			if (rain_ring(ap) > 0.5) {
				idx = min(idx + 2, 5);
			}
			col = pal(k, idx);
			// Ice grows from the shore inward as it gets cold.
			float inland = (wf - 0.5) * 2.2 + (vnoise(t * 2.1 + 8.0) - 0.5) * 0.25;
			if (inland < weather_freeze * 1.6 - 0.1) {
				float iv = 0.62 + (fbm(t * 1.3 + 4.0) - 0.5) * 0.5 - bs;
				int ii = band(iv, ap, 5);
				if (abs(vnoise(ROT * t * 2.6 + 19.0) - 0.5) < 0.018) {
					ii = max(ii - 2, 0);           // cracks
				}
				col = ice_pal[clamp(ii, 0, 5)];
				if (snowy) {
					col = snow_pal[clamp(band(0.7 - bs, ap, 5), 2, 5)];
				}
			}
		} else if (ktype(k) == 2) {
			// Dirt: soft variation, pebbles, and shadow under overhanging grass.
			float n = fbm(t * 0.9 + 11.0);
			float v = 0.52 + (n - 0.5) * 0.55 - bs - weather_wet * 0.14;
			vec2 ld = normalize(light_dir);
			int near = kind_at(t + ld * 0.16);
			int far = kind_at(t + ld * 0.34);
			if (ktype(near) == 1) {
				v -= 0.42;
			} else if (ktype(far) == 1) {
				v -= 0.2;
			}
			int behind = kind_at(t - ld * 0.14);
			if (ktype(behind) == 1) {
				v -= 0.12;
			}
			float h = hash12(ap * 1.17 + 5.3);
			if (h < kind_b[k].y) {
				v += h < kind_b[k].y * 0.5 ? 0.2 : -0.22;
			}
			col = pal(k, band(v, ap, 5));
		} else {
			col = pal(k, band(grass_value(t, world) - bs - weather_wet * 0.07, ap, 4));
		}
		// Puddles: on roads and in hollows of the meadow, after rain.
		if (ktype(k) != 3 && weather_wet > 0.02 && puddle_slot > 0) {
			float pf = fbm(ROT * t * 0.8 + 77.0) * 0.7 + vnoise(t * 2.6 + 3.0) * 0.3;
			float need = 1.0 - weather_wet * (ktype(k) == 2 ? 0.3 : 0.15);
			if (pf > need) {
				int pi = pf < need + 0.025 ? 4 : 2 + int(hash12(floor(ap / 3.0)) < 0.15);
				if (rain_ring(ap) > 0.5) {
					pi = 5;
				}
				col = pal(puddle_slot, pi);
				if (weather_freeze > 0.5) {
					col = ice_pal[clamp(pi + 1, 0, 5)];
				}
			}
		}
		// Snow on land.
		if (ktype(k) != 3) {
			if (snowy) {
				float sv = 0.62 + (fbm(t * 1.1 + 9.0) - 0.5) * 0.5 - bs;
				int si = band(sv, ap, 5);
				if (scov < 0.035) {
					si = max(si - 1, 1);          // soft blue edge of a patch
				}
				if (hash12(ap * 1.7 + floor(TIME * 1.5)) < 0.006) {
					si = 5;                        // sparkle
				}
				col = snow_pal[clamp(si, 1, 5)];
			} else if (weather_snow > 0.01 && hash12(ap * 1.31 + 4.0) < weather_snow * 0.1) {
				col = snow_pal[4];                 // first flakes settling
			}
		}
	}

	// Snow also covers non-terrain ground (cobbles, platforms), not buildings.
	if (k == 0 && weather_snow > 0.01 && in_map(cell_of(t)) && (flags_at(cell_of(t)) & 1) == 0) {
		float cv = weather_snow * 1.2 - 0.22 - snow_field(t);
		if (cv > 0.0) {
			int si = band(0.62 + (fbm(t * 1.1 + 9.0) - 0.5) * 0.5 - bs, ap, 5);
			col = snow_pal[clamp(cv < 0.035 ? si - 1 : si, 1, 5)];
			snowy = true;
		}
	}

	// Flowers: small plus shapes on flowery grass.
	if (max_flowers > 0.0 && !snowy) {
		for (int i = 0; i < 5; i++) {
			vec2 o = i == 0 ? vec2(0.0) : (i == 1 ? vec2(1.0, 0.0) : (i == 2 ? vec2(-1.0, 0.0) : (i == 3 ? vec2(0.0, 1.0) : vec2(0.0, -1.0))));
			vec2 c = ap + o;
			float h = hash12(c * 0.71 + 91.0);
			if (h >= max_flowers) {
				continue;
			}
			int fk = kind_at(art_to_tile(c));
			if (ktype(fk) != 1 || h >= kind_a[fk].w) {
				continue;
			}
			int ci = int(floor(hash12(c + 13.0) * 4.0));
			vec4 petal = flower_colors[clamp(ci, 0, 3)];
			col = i == 0 ? (ci == 0 ? vec4(1.0, 1.0, 0.92, 1.0) : vec4(0.96, 0.84, 0.43, 1.0)) : petal;
			break;
		}
	}

	// Grass blades: look down for blade roots whose (leaning, wind-blown)
	// blade passes through this pixel. Roots further down are in front.
	bool hit = false;
	vec2 hit_root = vec2(0.0);
	int hit_k = 0;
	int hit_kind = 0;
	int hit_h = 0;
	for (int dy = 0; dy < MAX_BLADE; dy++) {
		for (int dx = -MAX_LEAN; dx <= MAX_LEAN; dx++) {
			vec2 root = ap + vec2(float(-dx), float(dy));
			float hr = hash12(root * 1.37 + 7.0);
			if (hr >= max_blades) {
				continue;
			}
			vec2 rt = art_to_tile(root);
			int rk = kind_at(rt);
			if (ktype(rk) != 1) {
				continue;
			}
			if (weather_snow > 0.01 && snow_cover(rt, rk) > -0.02) {
				continue;                          // buried in snow
			}
			float dens = kind_a[rk].y * (0.35 + 1.3 * vnoise(rt * 1.3 + 77.0));
			if (hr >= dens) {
				continue;
			}
			int bh = 2 + int(floor(hash12(root + 3.3) * max(kind_a[rk].z - 1.0, 1.0)));
			if (dy >= bh) {
				continue;
			}
			float lean = (hash12(root + 8.8) - 0.5) * 2.2;
			float w = wind_at((root + 0.5) * pixel_size) * kind_b[rk].x;
			float tip = clamp(lean + w * 2.2, -float(MAX_LEAN), float(MAX_LEAN));
			float f = float(dy) / float(max(bh - 1, 1));
			int off = int(round(tip * f * f));
			if (off != dx) {
				continue;
			}
			hit = true;
			hit_root = root;
			hit_k = dy;
			hit_kind = rk;
			hit_h = bh;
		}
	}
	if (hit) {
		vec2 rt = art_to_tile(hit_root);
		int base = band(grass_value(rt, (hit_root + 0.5) * pixel_size) - building_shade(rt), hit_root, 4);
		int shade = base + (hash12(hit_root + 21.0) < 0.3 ? -1 : 1);
		if (hit_k == hit_h - 1) {
			shade += 1;
		} else if (hit_k == 0) {
			shade = base - 1;
		}
		col = pal(hit_kind, shade);
	}

	// Street lamps: banded pools of warm light at night.
	if (col.a > 0.0 && lamp_count > 0 && night_amount > 0.01) {
		float L = lamp_light(t) * night_amount;
		float Lq = clamp(floor(L * 3.0 + bayer4(ap) * 0.9 - 0.2) / 3.0, 0.0, 1.0);
		vec3 lit = (col.rgb * 0.6 + vec3(luma_of(col.rgb)) * 0.4) * lamp_color * 2.3 * night_tint_comp + lamp_color * 0.08;
		col.rgb = mix(col.rgb, lit, Lq * 0.85);
	}
	COLOR = col;
}
