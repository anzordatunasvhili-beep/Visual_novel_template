extends RefCounted
## Isometric math helpers. Tile (x, y) maps to a 2:1 diamond on screen.

const TILE_W := 64.0
const TILE_H := 32.0


static func to_screen(t: Vector2) -> Vector2:
	return Vector2((t.x - t.y) * TILE_W * 0.5, (t.x + t.y) * TILE_H * 0.5)


static func to_tile(p: Vector2) -> Vector2i:
	var a := p.x / (TILE_W * 0.5)
	var b := p.y / (TILE_H * 0.5)
	return Vector2i(roundi((a + b) * 0.5), roundi((b - a) * 0.5))


static func diamond(center: Vector2, lift := 0.0, scale := 1.0) -> PackedVector2Array:
	var hw := TILE_W * 0.5 * scale
	var hh := TILE_H * 0.5 * scale
	return PackedVector2Array([
		center + Vector2(0, -hh - lift),
		center + Vector2(hw, -lift),
		center + Vector2(0, hh - lift),
		center + Vector2(-hw, -lift),
	])


static func chebyshev(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))
