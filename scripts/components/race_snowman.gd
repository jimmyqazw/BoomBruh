class_name RaceSnowman
extends AnimatableBody3D
## The plush snowman on the island of the race track (T-523). He holds up 3, 2 and 1, puts the sign away and presses the
## remote control in his other hand. After the start (`roam`) he waddles to and fro in front of the cannon, stops to look about, and
## presses again when told to. The race mode keeps the time (`show_number`, `press`); only looks and sounds happen here, so
## a missing model or a change of quality never holds up the race.
## The model is made by tools/blender/snowman_build.py. Parts move on joints built here; the collision shape never turns.

## Optional sounds: a missing file is silent (PO 2026-12-22 removed the synthesized sounds).
const TICK_PATH: String = "res://assets/audio/sfx/tick_1.wav"
const CLICK_PATH: String = "res://assets/audio/sfx/activate_1.wav"
## From the call of `press` until the button is down.
const PRESS_SECONDS: float = 0.6
const FOLD_SECONDS: float = 0.16
const RAISE_SECONDS: float = 0.30
const SPEED: float = 1.0
const TURN_SPEED: float = 5.0
const STEP_LENGTH: float = 0.34
## He keeps to the front of the oval, this far to either side: further back he would hide the far side of the track.
const SWING: float = 1.15

## The number on the sign, 0 before the count and after it.
var number: int = 0
var sign_away: bool = false
var presses: int = 0
var roaming: bool = false
## The oval he walks on, in his parent's space, and his place on it (0 at the front, toward +x).
var centre: Vector3 = Vector3.ZERO
var path: Vector2 = Vector2(2.4, 1.9)
var place: float = 0.0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _goal: float = 0.0
var _pause: float = 0.0
var _busy: float = 0.0
var _look: float = 0.0
var _facing: float = 0.0
var _steps: float = 0.0
var _stride: float = 0.0
var _sign: Node3D
var _paddle: Node3D
var _button: Node3D
var _button_home: Vector3 = Vector3.ZERO
var _digits: Dictionary[int, Node3D] = {}
## Arm turns away from the modelled pose, found from the joints: folded forward, at his side, on the button.
var _folded: Quaternion = Quaternion.from_euler(Vector3(1.65, 0.0, 0.0))
var _side: Quaternion = Quaternion.from_euler(Vector3(0.0, 0.0, 1.25))
var _above: Quaternion = Quaternion.IDENTITY
var _down: Quaternion = Quaternion.IDENTITY
var _sign_move: Tween
var _hop: Tween
var _voice: AudioStreamPlayer3D

@onready var _skin: ModelSkin = $Model


func _ready() -> void:
	rng.randomize()
	_voice = AudioStreamPlayer3D.new()
	_voice.unit_size = 30.0
	_voice.position = Vector3.UP * 2.0
	if AudioServer.get_bus_index(&"SFX") >= 0:
		_voice.bus = &"SFX"
	add_child(_voice)
	_skin.shown.connect(_build)
	_build()


## Puts the parts of the model on joints and into the pose that fits the moment.
func _build() -> void:
	_digits.clear()
	_sign = null
	_paddle = null
	_button = null
	if not _skin.has_model():
		return
	var model: Node3D = _skin.get_child(0) as Node3D
	var arm: Node3D = _part(model, "ArmSign")
	var holder: Node3D = _part(model, "ArmRemote")
	var remote: Node3D = _part(model, "Remote")
	_paddle = _part(model, "Paddle")
	_button = _part(model, "Button")
	if arm == null or holder == null or remote == null or _paddle == null or _button == null:
		push_warning("RaceSnowman: the model lacks a part, his arms stand still")
		_paddle = null
		_button = null
		return
	_sign = arm
	var reach: Vector3 = (_paddle.position - _sign.position).normalized()
	var button: Vector3 = _button.position - _sign.position
	_down = Quaternion(reach, (button + Vector3(0.0, 0.06, 0.0)).normalized())
	_above = Quaternion(reach, (button + Vector3(-0.05, 0.30, 0.0)).normalized())
	for value: int in [1, 2, 3]:
		var digit: Node3D = _part(model, "Digit%d" % value)
		if digit != null:
			_digits[value] = digit
			digit.reparent(_paddle)
			digit.visible = value == number
	# Small parts add nothing to the shadow of the arm and the sign, only draw calls.
	for small: Node3D in [remote, _button] + _digits.values():
		if small is GeometryInstance3D:
			(small as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_button.reparent(remote)
	remote.reparent(holder)
	_paddle.reparent(_sign)
	_button_home = _button.position
	_sign.quaternion = _side if sign_away else (Quaternion.IDENTITY if number > 0 else _folded)
	_paddle.visible = not sign_away


func _part(model: Node3D, title: String) -> Node3D:
	return model.find_child(title, true, false) as Node3D


# --- Walking ------------------------------------------------------------------------------------

## His spot on the oval, in his parent's space.
func spot(angle: float) -> Vector3:
	return centre + Vector3(sin(angle) * path.x, 0.0, cos(angle) * path.y)


## Puts him on the oval before he enters the tree.
func stand(middle: Vector3, half: Vector2, angle: float) -> void:
	centre = middle if middle.is_finite() else Vector3.ZERO
	path = half.clamp(Vector2(0.2, 0.2), Vector2(20.0, 20.0)) if half.is_finite() else path
	place = angle if is_finite(angle) else 0.0
	_goal = place
	position = spot(place)


func roam() -> void:
	roaming = true
	_pause = 1.6


func _physics_process(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	_busy = maxf(0.0, _busy - delta)
	var walking: bool = false
	if _busy > 0.0 or not roaming:
		_look = 0.0
	elif _pause > 0.0:
		_pause -= delta
		if _pause <= 0.0:
			# A fair stretch, to whichever side has the room.
			var side: float = 1.0 if rng.randf() < 0.5 else -1.0
			if (SWING - place * side) < 0.6:
				side = -side
			_goal = clampf(place + rng.randf_range(0.6, 2.0) * side, -SWING, SWING)
	elif absf(_goal - place) < 0.03:
		_pause = rng.randf_range(0.5, 1.6)
		_look = rng.randf_range(-0.9, 0.9)
	else:
		walking = true
		var way: float = signf(_goal - place)
		var tangent: Vector3 = Vector3(cos(place) * path.x, 0.0, -sin(place) * path.y) * way
		_look = atan2(tangent.x, tangent.z)
		# He turns first and then sets off.
		var ready: float = clampf(1.0 - absf(angle_difference(_facing, _look)) / 1.2, 0.0, 1.0)
		_stride = move_toward(_stride, SPEED * ready, delta * 3.0)
		var gone: float = _stride * delta
		place += way * minf(gone / maxf(tangent.length(), 0.1), absf(_goal - place))
		_steps += gone / STEP_LENGTH
		position = spot(place)
	if not walking:
		_stride = move_toward(_stride, 0.0, delta * 5.0)
	_facing += clampf(angle_difference(_facing, _look), -TURN_SPEED * delta, TURN_SPEED * delta)
	_sway()


func facing() -> float:
	return _facing


## An online player's machine: he goes where the server says.
func follow(at: Vector3, turned: float, delta: float) -> void:
	var gone: float = Vector2(at.x - position.x, at.z - position.z).length()
	position = at
	_facing = turned
	_busy = 0.0
	if gone < 0.5 and delta > 0.0:
		_steps += gone / STEP_LENGTH
		_stride = move_toward(_stride, clampf(gone / delta, 0.0, SPEED), delta * 5.0)
	_sway()


func _sway() -> void:
	# Waddle: he rocks from side to side and lifts a little with every step.
	var life: float = clampf(_stride / SPEED, 0.0, 1.0)
	_skin.rotation = Vector3(0.05 * life, _facing, sin(_steps * PI) * 0.11 * life)
	_skin.position.y = absf(sin(_steps * PI)) * 0.09 * life


# --- The sign and the button --------------------------------------------------------------------

## Folds the sign down, changes the number out of sight and holds it up.
func show_number(value: int) -> void:
	if value == number or value < 1 or value > 3 or sign_away:
		return
	var first: bool = number == 0
	number = value
	_play(_sound(TICK_PATH), -4.0)
	_bounce()
	if not is_instance_valid(_sign):
		return
	_stop(_sign_move)
	_sign_move = _sign.create_tween()
	if not first:
		_sign_move.tween_property(_sign, "quaternion", _folded, FOLD_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_sign_move.tween_callback(_turn_page)
	_sign_move.tween_property(_sign, "quaternion", Quaternion.IDENTITY, RAISE_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _turn_page() -> void:
	for value: int in _digits:
		if is_instance_valid(_digits[value]):
			_digits[value].visible = value == number


## Stops, faces the front and pushes the button; it is down after PRESS_SECONDS. The first time he puts the sign away.
func press() -> void:
	if _busy > 0.0:
		return
	presses += 1
	number = 0
	sign_away = true
	_busy = PRESS_SECONDS + 1.5
	if not is_instance_valid(_sign) or not is_inside_tree():
		return
	_stop(_sign_move)
	_sign_move = _sign.create_tween()
	var left: float = PRESS_SECONDS
	if _paddle.visible:
		_sign_move.tween_property(_sign, "quaternion", _folded, 0.14)
		_sign_move.parallel().tween_property(_paddle, "scale", Vector3.ONE * 0.05, 0.14).set_ease(Tween.EASE_IN)
		_sign_move.tween_property(_paddle, "visible", false, 0.0)
		left -= 0.14
	_sign_move.tween_property(_sign, "quaternion", _above, left - 0.10).set_trans(Tween.TRANS_SINE)
	_sign_move.tween_property(_sign, "quaternion", _down, 0.10).set_ease(Tween.EASE_IN)
	_sign_move.tween_callback(_click)
	_sign_move.tween_interval(0.22)
	_sign_move.tween_callback(_let_go)
	_sign_move.tween_property(_sign, "quaternion", _above, 0.16)
	_sign_move.tween_property(_sign, "quaternion", _side, 0.45).set_trans(Tween.TRANS_SINE)


func _click() -> void:
	_play(_sound(CLICK_PATH), -6.0)
	_bounce()
	if is_instance_valid(_button):
		_button.position = _button_home - _button.basis.y * 0.03


func _let_go() -> void:
	if is_instance_valid(_button):
		_button.position = _button_home


## A little squash and stretch of the model; the collision shape stays as it is.
func _bounce() -> void:
	_stop(_hop)
	_skin.scale = Vector3.ONE
	_hop = _skin.create_tween()
	_hop.tween_property(_skin, "scale", Vector3(1.05, 0.93, 1.05), 0.08)
	_hop.tween_property(_skin, "scale", Vector3.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func _sound(path: String) -> AudioStream:
	return load(path) as AudioStream if ResourceLoader.exists(path) else null


func _play(sound: AudioStream, level: float) -> void:
	if sound != null and is_instance_valid(_voice) and _voice.is_inside_tree() and DisplayServer.get_name() != "headless":
		_voice.stream = sound
		_voice.volume_db = level
		_voice.play()


func _stop(tween: Tween) -> void:
	if tween != null and tween.is_valid():
		tween.kill()
