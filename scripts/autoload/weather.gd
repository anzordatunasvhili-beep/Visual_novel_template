extends Node
## Weather: clear, wind, rain, storm (rain + lightning) and snow.
##
## Live intensities (rain, snowfall, wind) blend smoothly towards the current
## kind; the ground builds up and loses wetness, snow cover and ice over time.
## Everything is published as global shader uniforms (project.godot
## [shader_globals]) so the terrain, buildings, trees and the screen overlay all
## read the same values. Settings: data/weather.json.

var kind := "clear"
var rain := 0.0
var snowfall := 0.0
var wind := 0.15
var wet := 0.0
var snow := 0.0
var freeze := 0.0
var flash := 0.0
var _flash_t := 4.0
var _flash2 := -1.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	Events.hour_passed.connect(_on_hour)
	_push()


func cfg() -> Dictionary:
	return DB.weather


func kind_def(k: String = "") -> Dictionary:
	return cfg().get("kinds", {}).get(k if k != "" else kind, {})


func display_name() -> String:
	var d := kind_def()
	return "%s %s" % [str(d.get("icon", "")), str(d.get("name", kind.capitalize()))]


func reset() -> void:
	set_weather(str(cfg().get("start", "clear")), true)
	wet = 0.0
	snow = 0.0
	freeze = 0.0
	_push()


## Changes the weather. instant skips the blend (used on load and in tests).
func set_weather(k: String, instant := false) -> void:
	if not cfg().get("kinds", {}).has(k):
		return
	var changed := k != kind
	kind = k
	if instant:
		var d := kind_def()
		rain = float(d.get("rain", 0.0))
		snowfall = float(d.get("snowfall", 0.0))
		wind = float(d.get("wind", 0.15))
	if changed:
		Events.weather_changed.emit(kind)
	_push()


func cycle() -> String:
	var keys: Array = cfg().get("kinds", {}).keys()
	var i := keys.find(kind)
	set_weather(str(keys[(i + 1) % keys.size()]))
	return kind


## Multiplier for the world tint (clouds darken the day).
func darkness() -> float:
	return 1.0 - float(kind_def().get("dark", 0.0)) * clampf(rain + snowfall + wind * 0.2, 0.0, 1.0)


func _on_hour(_day = 0, _hour = 0) -> void:
	if _rng.randf() < float(cfg().get("persistence", 0.65)):
		return
	var weights: Dictionary = cfg().get("weights", {"clear": 1})
	var total := 0.0
	for k in weights:
		total += float(weights[k])
	var r := _rng.randf() * total
	for k in weights:
		r -= float(weights[k])
		if r <= 0.0:
			set_weather(str(k))
			return


func _process(delta: float) -> void:
	if not Game.started:
		return
	var d := kind_def()
	var rates: Dictionary = cfg().get("rates", {})
	var blend := float(rates.get("blend", 0.35)) * delta
	rain = move_toward(rain, float(d.get("rain", 0.0)), blend)
	snowfall = move_toward(snowfall, float(d.get("snowfall", 0.0)), blend)
	wind = move_toward(wind, float(d.get("wind", 0.15)), blend)
	if not Game.clock_paused:
		var cold := bool(d.get("cold", false))
		wet = clampf(wet + rain * float(rates.get("wet_rise", 0.06)) * delta - (1.0 - rain) * float(rates.get("dry", 0.012)) * delta, 0.0, 1.0)
		if snowfall > 0.05:
			snow = clampf(snow + snowfall * float(rates.get("snow_rise", 0.018)) * delta, 0.0, 1.0)
		elif not cold:
			snow = clampf(snow - float(rates.get("melt", 0.01)) * delta, 0.0, 1.0)
		var freezing := cold or snow > 0.35
		freeze = clampf(freeze + (float(rates.get("freeze", 0.03)) if freezing else -float(rates.get("thaw", 0.02))) * delta, 0.0, 1.0)
		if snow > 0.2:
			wet = maxf(0.0, wet - delta * 0.05)   # snow replaces puddles
	# Lightning: a bright flash, sometimes a second flicker.
	flash = maxf(0.0, flash - delta * 3.2)
	var lt: Array = d.get("lightning", [])
	if lt.size() == 2 and rain > 0.5:
		_flash_t -= delta
		if _flash_t <= 0.0:
			flash = 1.0
			_flash2 = 0.18
			_flash_t = _rng.randf_range(float(lt[0]), float(lt[1]))
	if _flash2 > 0.0:
		_flash2 -= delta
		if _flash2 <= 0.0:
			flash = maxf(flash, 0.7)
	_push()


func _push() -> void:
	RenderingServer.global_shader_parameter_set("weather_rain", rain)
	RenderingServer.global_shader_parameter_set("weather_snowfall", snowfall)
	RenderingServer.global_shader_parameter_set("weather_wind", wind)
	RenderingServer.global_shader_parameter_set("weather_wet", wet)
	RenderingServer.global_shader_parameter_set("weather_snow", snow)
	RenderingServer.global_shader_parameter_set("weather_freeze", freeze)
	RenderingServer.global_shader_parameter_set("weather_flash", flash)


func to_dict() -> Dictionary:
	return {"kind": kind, "wet": wet, "snow": snow, "freeze": freeze}


func from_dict(d: Dictionary) -> void:
	set_weather(str(d.get("kind", "clear")), true)
	wet = float(d.get("wet", 0.0))
	snow = float(d.get("snow", 0.0))
	freeze = float(d.get("freeze", 0.0))
	_push()
