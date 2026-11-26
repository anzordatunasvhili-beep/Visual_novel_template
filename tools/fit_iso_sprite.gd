extends SceneTree
## Fits an isometric render (transparent background) to the game's scale.
## Crops to the opaque area, scales, optionally mirrors, and prints the anchor:
## the pixel that should sit on the object's tile centre (use it as the map
## object's "asset_anchor").
##
##   godot --headless -s res://tools/fit_iso_sprite.gd -- <src.png> <out.png> <scale> <anchor_x> <anchor_y> [flip]
##
## anchor_x/anchor_y are in source-image pixels. Pick the point that touches the
## ground at the middle of the object, e.g. the centre between a wagon's rails.

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() < 5:
		push_error("usage: -- <src.png> <out.png> <scale> <anchor_x> <anchor_y> [flip]")
		quit(1)
		return
	var src := Image.load_from_file(a[0])
	src.convert(Image.FORMAT_RGBA8)
	var scale := float(a[2])
	var anchor := Vector2(float(a[3]), float(a[4]))
	var flip := a.size() > 5 and a[5] == "flip"

	var used := src.get_used_rect()
	used = used.grow(2).intersection(Rect2i(Vector2i.ZERO, src.get_size()))
	var img := src.get_region(used)
	anchor -= Vector2(used.position)
	# Premultiply so transparent edges don't bleed dark fringes when scaling.
	img.premultiply_alpha()
	var nw := maxi(1, roundi(img.get_width() * scale))
	var nh := maxi(1, roundi(img.get_height() * scale))
	img.resize(nw, nh, Image.INTERPOLATE_LANCZOS)
	anchor *= Vector2(float(nw) / used.size.x, float(nh) / used.size.y)
	# Hard alpha edge for a crisp, pixel-art friendly silhouette.
	for y in nh:
		for x in nw:
			var c := img.get_pixel(x, y)
			if c.a < 0.45:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			else:
				img.set_pixel(x, y, Color(clampf(c.r / c.a, 0, 1), clampf(c.g / c.a, 0, 1), clampf(c.b / c.a, 0, 1), 1.0))
	if flip:
		img.flip_x()
		anchor.x = nw - anchor.x
	img.save_png(a[1])
	print("saved %s (%dx%d), asset_anchor [%d, %d]" % [a[1], nw, nh, roundi(anchor.x), roundi(anchor.y)])
	quit()
