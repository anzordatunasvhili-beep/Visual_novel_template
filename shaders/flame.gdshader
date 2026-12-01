// Candle flames and lantern / crystal glows on pre-rendered furniture
// (lights in data/interior_pack.json, drawn by map_object.gd).
// Each light is one or two quads drawn with this material; the quad's colour
// carries the light colour, and its alpha the mode and a per-light seed:
//   alpha 0.00 .. 0.33  soft halo (glow or the light a flame throws)
//   alpha 0.34 .. 0.66  flame core: a crisp pixel teardrop that flickers and sways
// Added on top of the scene, so the halo brightens whatever is around it.
shader_type canvas_item;
render_mode blend_add, unshaded;

uniform float strength = 1.0;
uniform vec2 core_px = vec2(4.0, 7.0);   // art pixels across a flame core quad (map_object.gd FLAME_SIZE)

float hash(float n) {
	return fract(sin(n * 127.1) * 43758.5453);
}

void fragment() {
	float a = COLOR.a;
	bool core = a > 0.335;
	float seed = fract((core ? a - 0.34 : a) * 3.0) * 37.0;
	float t = TIME;
	float flick = 0.8 + 0.12 * sin(t * 8.7 + seed * 3.1) + 0.08 * sin(t * 21.3 + seed * 7.7)
		+ 0.06 * step(0.93, hash(floor(t * 12.0) + seed));
	vec2 uv = UV * 2.0 - 1.0;               // -1..1, y down
	vec3 col = vec3(0.0);
	if (core) {
		// Quantize to the art pixel grid so the flame stays crisp.
		vec2 q = (floor(UV * core_px) + 0.5) / core_px * 2.0 - 1.0;
		float h = (1.0 - q.y) * 0.5;        // 0 at the bottom, 1 at the tip
		float sway = sin(t * 6.3 + seed) * 0.22 * h * h;
		float wdt = (0.95 - 0.8 * h) * (0.85 + 0.15 * flick);
		float x = q.x - sway;
		float inside = step(abs(x), wdt) * step(h, 0.92 + 0.08 * sin(t * 11.0 + seed));
		float hot = step(abs(x), wdt * 0.45) * step(h, 0.55);
		col = mix(COLOR.rgb * vec3(1.0, 0.75, 0.45), vec3(1.0, 0.97, 0.85), hot) * inside;
	} else {
		float d = length(uv);
		float halo = pow(max(1.0 - d, 0.0), 2.4) * flick;
		col = COLOR.rgb * halo * 0.6;
	}
	COLOR = vec4(col * strength, 1.0);
}
