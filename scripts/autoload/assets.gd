extends Node
## Single point of contact for visual assets. Every asset reference in the data
## is a path relative to res://assets/. If the file does not exist yet, a
## placeholder is returned instead, so gameplay never depends on finished art.
##
## Supported real assets:
##   images (.png/.webp/.jpg)  -> backgrounds, portraits, clothing layers, icons, tiles
##   video  (.ogv)             -> dance previews (Godot plays Theora natively)
## GIFs are not supported by Godot; convert them to .ogv or a .png still.

const ROOT := "res://assets/"
const PlaceholderArt = preload("res://scripts/ui/placeholder_art.gd")

var _cache: Dictionary = {}
var _placeholder_icon: Texture2D


func resolve(path: String) -> String:
	if path == "":
		return ""
	return path if path.begins_with("res://") else ROOT + path


func exists(path: String) -> bool:
	var full := resolve(path)
	return full != "" and ResourceLoader.exists(full)


func load_resource(path: String) -> Resource:
	if not exists(path):
		return null
	var full := resolve(path)
	if not _cache.has(full):
		_cache[full] = load(full)
	return _cache[full]


## Returns the texture or null if the asset does not exist yet.
func texture(path: String) -> Texture2D:
	var res := load_resource(path)
	return res as Texture2D


## Returns the texture or a generated gray "image" icon.
func icon(path: String) -> Texture2D:
	var t := texture(path)
	return t if t != null else placeholder_icon()


func placeholder_icon() -> Texture2D:
	if _placeholder_icon != null:
		return _placeholder_icon
	var s := 48
	var img := Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.45, 0.45, 0.48))
	var fg := Color(0.82, 0.82, 0.85)
	img.fill_rect(Rect2i(8, 12, 32, 2), fg)
	img.fill_rect(Rect2i(8, 35, 32, 2), fg)
	img.fill_rect(Rect2i(8, 12, 2, 25), fg)
	img.fill_rect(Rect2i(38, 12, 2, 25), fg)
	for x in range(26, 36):
		for y in range(15, 24):
			if Vector2(x - 31, y - 19).length() <= 2.8:
				img.set_pixel(x, y, fg)
	for y in range(20, 35):
		var half := int((y - 20) * 0.75)
		for x in range(19 - half, 20 + half):
			if x > 9 and x < 38:
				img.set_pixel(x, y, fg)
	for y in range(25, 35):
		var half2 := int((y - 25) * 0.9)
		for x in range(30 - half2, 31 + half2):
			if x > 9 and x < 38:
				img.set_pixel(x, y, fg.darkened(0.1))
	_placeholder_icon = ImageTexture.create_from_image(img)
	return _placeholder_icon


## Builds a Control showing the asset (image or looping video) or a gray
## placeholder with an image icon and caption. The returned control expands to
## fill whatever rect the caller gives it.
func make_visual(path: String, caption := "", subcaption := "") -> Control:
	var res := load_resource(path)
	if res is VideoStream:
		var vp := VideoStreamPlayer.new()
		vp.stream = res as VideoStream
		vp.expand = true
		vp.autoplay = true
		vp.finished.connect(vp.play)
		return vp
	if res is Texture2D:
		var tr := TextureRect.new()
		tr.texture = res as Texture2D
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		return tr
	var ph := PlaceholderArt.new()
	ph.caption = caption
	if subcaption != "":
		ph.subcaption = subcaption
	elif path != "":
		ph.subcaption = "placeholder · " + path
	return ph
