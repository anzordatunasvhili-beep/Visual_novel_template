extends SceneTree
## Turns a rendered isometric strip (e.g. a length of railway track on a
## transparent background, drawn in 2:1 iso) into a seamless 64x32 ground tile.
##
##   godot --headless -s res://tools/iso_strip_to_tile.gd -- <src.png> <out.png> [width_frac] [flip]
##
## * The strip's corners are found automatically (left/top/right/bottom extremes).
## * Its repeat period (e.g. railway ties) is measured by autocorrelation, and one
##   tile is made of a whole number of periods so neighbouring tiles join seamlessly.
## * width_frac: how much of the tile the strip spans across (default 0.8).
## * flip: "flip" mirrors it horizontally. The source must rise to the right; that
##   runs along the tile Y axis. The game's tiles run along the X axis
##   (down-right), so pass "flip". ground_layer.gd mirrors the tile back for runs along Y.

const TW := 64
const TH := 32
const PAD := 12      # room above the diamond for raised parts (rails)
const SS := 3        # supersampling


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <src.png> <out.png> [width_frac] [flip]")
		quit(1)
		return
	var src := Image.load_from_file(args[0])
	src.convert(Image.FORMAT_RGBA8)
	var width_frac := float(args[2]) if args.size() > 2 else 0.8
	var flip := args.size() > 3 and args[3] == "flip"

	# Parallelogram corners from the opaque extremes.
	var left := Vector2(INF, 0); var right := Vector2(-INF, 0)
	var top := Vector2(0, INF); var bottom := Vector2(0, -INF)
	for y in src.get_height():
		for x in src.get_width():
			if src.get_pixel(x, y).a < 0.5:
				continue
			var p := Vector2(x + 0.5, y + 0.5)
			if p.x < left.x: left = p
			if p.x > right.x: right = p
			if p.y < top.y: top = p
			if p.y > bottom.y: bottom = p
	var l_vec := top - left       # along the strip
	var w_vec := bottom - left    # across the strip
	if w_vec.length() > l_vec.length():
		var t := l_vec; l_vec = w_vec; w_vec = t
	var origin := left
	print("strip length %.1f px, width %.1f px, slope %.3f" % [l_vec.length(), w_vec.length(), -l_vec.y / l_vec.x])

	# Repeat period along the centre line (alpha autocorrelation).
	var n := 600
	var sig: Array[float] = []
	for i in n:
		var p := origin + l_vec * (float(i) / n) + w_vec * 0.5
		sig.append(src.get_pixelv(Vector2i(p)).a)
	var best_lag := 0
	var best := -INF
	for lag in range(6, n / 4):
		var s := 0.0
		for i in n - lag:
			s += (sig[i] - 0.5) * (sig[i + lag] - 0.5)
		s /= float(n - lag)
		if s > best:
			best = s
			best_lag = lag
	var periods := float(n) / best_lag
	print("period: %d samples (~%.1f repeats along the strip)" % [best_lag, periods])

	# How many periods per tile, keeping the strip's proportions.
	var tile_axis := Vector2(TW * 0.5, TH * 0.5).length()
	var scale := width_frac * tile_axis / w_vec.length()
	var period_px := scale * l_vec.length() * best_lag / n
	var per_tile := maxi(1, roundi(tile_axis / period_px))
	var along := l_vec * (float(best_lag) / n) * per_tile   # source vector for one tile along
	var across := w_vec / width_frac                          # source vector for one tile across
	var centre := origin + l_vec * 0.5 + w_vec * 0.5
	# Snap the centre to the start of a period so the cut falls in a gap.
	var phase_step := l_vec.length() * best_lag / n
	var t_centre := (centre - origin).dot(l_vec.normalized())
	centre += l_vec.normalized() * (roundf(t_centre / phase_step) * phase_step - t_centre)
	print("%d repeats per tile" % per_tile)

	var out := Image.create(TW, TH + PAD, false, Image.FORMAT_RGBA8)
	var dc := Vector2(TW * 0.5, PAD + TH * 0.5)
	for oy in out.get_height():
		for ox in TW:
			var acc := Color(0, 0, 0, 0)
			var cnt := 0
			for sy in SS:
				for sx in SS:
					var q := Vector2(ox + (sx + 0.5) / SS, oy + (sy + 0.5) / SS) - dc
					# Mirroring (not rotating) keeps raised parts pointing up.
					if flip:
						q.x = -q.x
					# In the source frame the strip runs up-right (tile -Y) and
					# across down-right (tile X): q = u * (32, 16) + v * (-32, 16).
					var u := (q.x / (TW * 0.5) + q.y / (TH * 0.5)) * 0.5
					var v := (q.y / (TH * 0.5) - q.x / (TW * 0.5)) * 0.5
					if v < -0.5 or v >= 0.5:
						continue
					var sp := centre + across * u - along * v
					var c := src.get_pixelv(Vector2i(sp)) if Rect2(Vector2.ZERO, src.get_size()).has_point(sp) else Color(0, 0, 0, 0)
					acc += Color(c.r * c.a, c.g * c.a, c.b * c.a, c.a)
					cnt += 1
			if cnt == 0 or acc.a <= 0.0:
				continue
			var a_avg := acc.a / float(SS * SS)
			if a_avg < 0.35:
				continue
			out.set_pixel(ox, oy, Color(acc.r / acc.a, acc.g / acc.a, acc.b / acc.a, 1.0))
	out.save_png(args[1])
	print("saved ", args[1], " (", out.get_size(), ", diamond in the bottom ", TH, " rows)")
	quit()
