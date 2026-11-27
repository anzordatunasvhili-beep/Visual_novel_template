// Screen-space weather in chunky pixels: slanted rain streaks in three depth
// layers, drifting snowflakes, leaves blown by strong wind, lightning flashes.
// Layers scroll with the camera at different speeds for parallax.
shader_type canvas_item;

global uniform float weather_rain;
global uniform float weather_snowfall;
global uniform float weather_wind;
global uniform float weather_flash;

uniform vec2 cam = vec2(0.0);
uniform float px = 2.0;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 sp = floor(FRAGCOORD.xy / px);
	vec4 col = vec4(0.0);
	// Rain
	if (weather_rain > 0.01) {
		for (int l = 0; l < 3; l++) {
			float fl = float(l);
			vec2 p = sp + cam * (0.2 + fl * 0.15) / px;
			float slant = 0.15 + weather_wind * 0.5;
			p.x -= p.y * slant;
			p.y -= TIME * (230.0 + fl * 90.0);
			float cw = 6.0 + fl * 3.0;
			float cx = floor(p.x / cw);
			float h = hash(vec2(cx, fl * 13.1 + 1.0));
			if (h > weather_rain * 0.85 + 0.03) {
				continue;
			}
			float len = 5.0 + fl * 4.0;
			float y = mod(p.y + h * 517.0, 90.0 + h * 70.0);
			float xin = p.x - cx * cw - floor(h * (cw - 1.0));
			if (xin >= 0.0 && xin < 1.0 && y < len) {
				col = vec4(0.78, 0.85, 0.98, 0.28 + fl * 0.14);
			}
		}
	}
	// Snow
	if (weather_snowfall > 0.01) {
		for (int l = 0; l < 3; l++) {
			float fl = float(l);
			float cs = 14.0 + fl * 7.0;
			vec2 p = sp + cam * (0.2 + fl * 0.18) / px;
			p.y -= TIME * (10.0 + fl * 9.0);
			p.x -= TIME * weather_wind * (14.0 + fl * 10.0);
			vec2 cell = floor(p / cs);
			float h = hash(cell + fl * 31.7);
			if (h > weather_snowfall * 0.9) {
				continue;
			}
			vec2 c = (cell + vec2(hash(cell + 3.1), hash(cell + 7.7))) * cs;
			c.x += sin(TIME * (0.8 + h) + h * 30.0) * 3.0;
			vec2 d = abs(p - c);
			float r = fl < 1.5 ? 0.5 : 1.0;
			if (max(d.x, d.y) <= r) {
				col = vec4(1.0, 1.0, 1.0, 0.7 + fl * 0.1);
			}
		}
	}
	// Leaves in strong wind (not while snowing)
	if (weather_wind > 0.55 && weather_snowfall < 0.1) {
		float cs = 46.0;
		vec2 p = sp + cam * 0.3 / px;
		p.x -= TIME * 70.0 * weather_wind;
		p.y += sin(TIME * 2.0 + p.x * 0.05) * 6.0;
		vec2 cell = floor(p / cs);
		float h = hash(cell + 91.0);
		if (h < (weather_wind - 0.55) * 0.5) {
			vec2 c = (cell + vec2(hash(cell + 5.0), hash(cell + 9.0))) * cs;
			vec2 d = p - c;
			if (d.x >= 0.0 && d.x < 2.0 && d.y >= 0.0 && d.y < 1.0) {
				col = h < 0.06 ? vec4(0.85, 0.55, 0.2, 0.9) : vec4(0.45, 0.65, 0.3, 0.9);
			}
		}
	}
	// Lightning
	if (weather_flash > 0.0) {
		col.rgb = mix(col.rgb, vec3(0.92, 0.95, 1.0), weather_flash * 0.8);
		col.a = max(col.a, weather_flash * 0.45);
	}
	COLOR = col;
}
