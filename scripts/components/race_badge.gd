class_name RaceBadge
extends Node3D
## What floats over a runner of the race (T-523): a felt badge with the place, for a moment a knitted banner with the lap,
## and over the line a golden banner with the time. The pictures come from tools/blender/badge_build.py, one sheet for
## all, so each badge is one draw call; only banners write their text on top.

const SHEET: Texture2D = preload("res://assets/ui/race_badges.png")
const CELL: float = 256.0
const BLANK: Rect2 = Rect2(0.0, 512.0, 256.0, 256.0)
const LAP: Rect2 = Rect2(512.0, 512.0, 512.0, 256.0)
const LAST_LAP: Rect2 = Rect2(0.0, 768.0, 512.0, 256.0)
const FINISH: Rect2 = Rect2(512.0, 768.0, 512.0, 256.0)
const PAINTED_PLACES: int = 8
## Metres to a side of a badge, the leader's, and the height of a banner's cell.
const SIZE: float = 0.52
const LEADER_SIZE: float = 0.60
const BANNER_SIZE: float = 0.62
const FINISH_SIZE: float = 0.95
## Faint, so that the runners and the ice stay in front.
const CLOTH_ALPHA: float = 0.62
const WORDS_ALPHA: float = 0.80

## What it says now, for the mode and the tests.
var text: String = ""
var _cloth: Sprite3D
var _words: Label3D
var _pop: Tween


func _ready() -> void:
	_cloth = Sprite3D.new()
	_cloth.texture = SHEET
	_cloth.region_enabled = true
	_cloth.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_cloth.no_depth_test = true
	_cloth.shaded = false
	_cloth.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_cloth.render_priority = 10
	_cloth.modulate = Color(1.0, 1.0, 1.0, CLOTH_ALPHA)
	_cloth.visible = false
	add_child(_cloth)
	_words = Label3D.new()
	_words.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_words.no_depth_test = true
	_words.font_size = 72
	_words.pixel_size = 0.0028
	_words.outline_size = 0
	_words.modulate = Color(0.93, 0.90, 0.82, WORDS_ALPHA)
	_words.render_priority = 12
	_words.visible = false
	add_child(_words)


func show_place(place: int) -> void:
	var painted: bool = place >= 1 and place <= PAINTED_PLACES
	@warning_ignore("integer_division")
	var cell: Rect2 = Rect2(float((place - 1) % 4) * CELL, float((place - 1) / 4) * CELL, CELL, CELL) if painted else BLANK
	_show(str(place), cell, LEADER_SIZE if place == 1 else SIZE, not painted)


## `lap` is the one just begun.
func show_lap(lap: int, laps: int) -> void:
	var last: bool = lap >= laps
	_show("%d/%d" % [lap, laps], LAST_LAP if last else LAP, BANNER_SIZE, true)


func show_time(place: int, seconds: float) -> void:
	var time: float = maxf(seconds, 0.0) if is_finite(seconds) else 0.0
	_show("%d   %d:%04.1f" % [place, int(time) / 60, fmod(time, 60.0)], FINISH, FINISH_SIZE, true)


## A badge's `text` on another machine: a place, a lap ("2/3") or, over the line, a time.
func show_text(words: String, over_line: bool = false) -> void:
	if over_line:
		_show(words, FINISH, FINISH_SIZE, true)
	elif words.contains("/"):
		show_lap(words.get_slice("/", 0).to_int(), words.get_slice("/", 1).to_int())
	elif words.is_valid_int():
		show_place(words.to_int())


func _show(words: String, cell: Rect2, size: float, written: bool) -> void:
	if words == text or not is_instance_valid(_cloth):
		return
	text = words
	_cloth.region_rect = cell
	_cloth.pixel_size = size / CELL
	_cloth.visible = true
	_words.text = words
	_words.visible = written
	if not is_inside_tree():
		return
	# A slight pop when the place or lap changes.
	if _pop != null and _pop.is_valid():
		_pop.kill()
	_cloth.scale = Vector3.ONE * 0.85
	_words.scale = Vector3.ONE * 0.85
	_pop = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pop.tween_property(_cloth, "scale", Vector3.ONE, 0.28)
	_pop.tween_property(_words, "scale", Vector3.ONE, 0.28)
