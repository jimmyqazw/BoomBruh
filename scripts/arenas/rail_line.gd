class_name RailLine
extends Node3D
## The railway station's trains (T-527). Now and then one, two or three toy trains run out of the tunnels along the
## pit's tracks (each on its own track, either way, a little apart) and into the other end; whoever they hit dies.
## A few seconds before they come, the two small lamps above each coming track's tunnel mouths blink in turn, a bell
## rings softly, the mouths they come out of slowly light up and, at the end, a horn sounds.
## The numbers come from tools/blender/arena_build.py (RAIL_*).

## A train was added to the coming group.
signal coming(on_track: int, way: float, delay: float)

enum State { IDLE, WARNING, RUNNING }

const TRAIN: PackedScene = preload("res://scenes/items/rail_train.tscn")
const BELL: AudioStream = preload("res://assets/audio/sfx/rail_bell_1.wav")
const HORN: AudioStream = preload("res://assets/audio/sfx/rail_horn_1.wav")
const TRACKS: Array[float] = [-4.8, -1.6, 1.6, 4.8]
const PORTAL: float = 10.6
## The lamps above each mouth: height, and how far either side of the track.
const LAMP_HEIGHT: float = 3.05
const LAMP_SIDE: float = 0.26
const LAMP_OFF := Color(0.24, 0.09, 0.08)
const LAMP_ON := Color(1.0, 0.42, 0.26)
const MOUTH_HEIGHT: float = 1.4
## Characters this close to a coming train's track (from its middle line) get out of the way, bots included: half the
## train's kill zone (0.85) and a character's ball. It is also half the track's dark stone band: a character standing
## on the light floor is safe.
const DANGER_HALF_WIDTH: float = 1.15
const BLINK_SECONDS: float = 0.42
## The pit's half width: nowhere to flee beyond it.
const PIT_HALF_WIDTH: float = 6.4

@export var enabled: bool = true
@export_range(0.0, 60.0) var first_delay: float = 8.0
@export_range(1.0, 60.0) var gap_min: float = 6.0
@export_range(1.0, 60.0) var gap_max: float = 11.0
@export_range(0.5, 10.0) var warning_seconds: float = 3.0
@export_range(1.0, 60.0) var speed: float = 16.0
## Seconds before the first train comes out that the horn sounds.
@export_range(0.0, 3.0) var horn_lead: float = 0.9
## Chances that a group is one, two or three trains (each on its own track).
@export var group_odds: Array[float] = [0.45, 0.35, 0.2]
## Trains of one group leave up to this many seconds after the first.
@export_range(0.0, 3.0) var stagger: float = 0.7
## 0 picks a random seed.
@export var seed_value: int = 0

var state: State = State.IDLE
var trains_run: int = 0
## One train per place in a group.
var trains: Array[RailTrain] = []
var rng := RandomNumberGenerator.new()
## The coming group: per train its track (index in TRACKS), heading along x (+1 / -1), delay after the first, and
## whether it has left.
var _coming: Array[Dictionary] = []
var _left: float = 0.0
var _running: float = 0.0
var _clock: float = 0.0
var _horned: bool = false
## Per mouth (index track * 2 + 0 west / 1 east): its two lamps, their halos and its glow.
var _lamps: Array[MeshInstance3D] = []
var _halos: Array[MeshInstance3D] = []
var _glows: Array[MeshInstance3D] = []
var _lamp_on: StandardMaterial3D
var _lamp_off: StandardMaterial3D
var _bell: AudioStreamPlayer3D
var _horn: AudioStreamPlayer3D


func _ready() -> void:
	add_to_group(&"ai_avoid")
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	_left = first_delay
	_build_mouths()
	_bell = _voice(BELL, -10.0)
	_horn = _voice(HORN, -2.0)
	for i: int in 3:
		var train: RailTrain = TRAIN.instantiate() as RailTrain
		train.speed = speed
		add_child(train)
		train.park()
		trains.append(train)


func _physics_process(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	_clock += delta
	match state:
		State.IDLE:
			if enabled:
				_left -= delta
				if _left <= 0.0:
					_start_group()
		State.WARNING:
			_left -= delta
			_show_warning()
			if not _horned and _left <= horn_lead:
				_horned = true
				_horn.global_position = _mouth_position(int(_coming[0]["track"]), -float(_coming[0]["heading"]))
				_play(_horn)
			if _left <= 0.0:
				state = State.RUNNING
				_running = 0.0
				_bell.stop()
		State.RUNNING:
			_running += delta
			_show_warning()
			var done: bool = true
			for entry: Dictionary in _coming:
				if not bool(entry["left"]):
					done = false
					if _running >= float(entry["delay"]):
						_launch(entry)
			for train: RailTrain in trains:
				if is_instance_valid(train) and train.running:
					done = false
			if done:
				_finish()


## Draws how many trains come (group_odds), each on a different track, either way.
func _start_group() -> void:
	var roll: float = rng.randf()
	var count: int = 1
	var sum: float = 0.0
	for i: int in group_odds.size():
		sum += maxf(0.0, group_odds[i])
		if roll < sum:
			count = i + 1
			break
		count = i + 1
	count = clampi(count, 1, mini(trains.size(), TRACKS.size()))
	var order: Array[int] = []
	for t: int in TRACKS.size():
		order.append(t)
	for i: int in range(order.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var swap: int = order[i]
		order[i] = order[j]
		order[j] = swap
	for i: int in count:
		warn(order[i], 1.0 if rng.randf() < 0.5 else -1.0)


## Adds a train on `on_track` running along +x (`way` 1) or -x (-1) to the coming group, starting the warning when
## the line is idle. False while trains run, for a track already coming, or with every train taken.
func warn(on_track: int, way: float) -> bool:
	if state == State.RUNNING or on_track < 0 or on_track >= TRACKS.size() or not is_finite(way) or is_zero_approx(way):
		return false
	if _coming.size() >= trains.size() or on_track in active_tracks():
		return false
	_coming.append({"track": on_track, "heading": signf(way), "delay": 0.0 if _coming.is_empty() else rng.randf_range(0.0, stagger), "left": false})
	if state == State.IDLE:
		state = State.WARNING
		_left = warning_seconds
		_horned = false
		_bell.global_position = _mouth_position(on_track, -signf(way)) + Vector3.UP
		_play(_bell)
	coming.emit(on_track, signf(way), float(_coming[-1]["delay"]))
	return true


## Online every machine runs the same trains: the server's line says when (`coming`), the players' lines are run from
## the match's clock with `advance` and never start a group themselves.
func follow() -> void:
	enabled = false
	set_physics_process(false)
	for train: RailTrain in trains:
		train.set_physics_process(false)


func advance(seconds: float) -> void:
	var left: float = clampf(seconds, 0.0, 2.0) if is_finite(seconds) else 0.0
	while left > 0.0001:
		var step: float = minf(left, 1.0 / 60.0)
		left -= step
		_physics_process(step)
		for train: RailTrain in trains:
			train._physics_process(step)


func warn_as_told(on_track: int, way: float, delay: float) -> void:
	if warn(on_track, way):
		_coming[-1]["delay"] = maxf(delay, 0.0) if is_finite(delay) else 0.0


## No train runs or comes; the first one takes its time again.
func clear() -> void:
	for train: RailTrain in trains:
		train.park()
	_finish()
	_left = first_delay


## Tracks (indices in TRACKS) a train is coming or running on.
func active_tracks() -> Array[int]:
	var out: Array[int] = []
	for entry: Dictionary in _coming:
		out.append(int(entry["track"]))
	return out


## The way the train on `on_track` runs (+1 / -1), or 0 when none comes there.
func heading_of(on_track: int) -> float:
	for entry: Dictionary in _coming:
		if int(entry["track"]) == on_track:
			return float(entry["heading"])
	return 0.0


## Whether a character standing at `at` is where a coming or running train will pass.
func in_danger(at: Vector3) -> bool:
	return _danger_track(at) >= 0


## For the bots (AIPerception): the way out of a train's path, or zero when `at` is safe. Prefers the side that is
## not another coming train's path, and stays inside the pit.
func escape(at: Vector3) -> Vector2:
	var t: int = _danger_track(at)
	if t < 0:
		return Vector2.ZERO
	var z: float = TRACKS[t]
	var near: float = signf(at.z - z)
	if is_zero_approx(near):
		near = -signf(z)
	for side: float in [near, -near]:
		var spot: float = z + side * (DANGER_HALF_WIDTH + 0.35)
		if absf(spot) < PIT_HALF_WIDTH and not in_danger(Vector3(at.x, at.y, spot)):
			return Vector2(0.0, side)
	return Vector2(0.0, near)


## For the bots: whether walking from `from` to `to` crosses or nears a coming or running train's path.
func blocks(from: Vector3, to: Vector3) -> bool:
	if _coming.is_empty() or not from.is_finite() or not to.is_finite():
		return false
	for entry: Dictionary in _coming:
		var z: float = TRACKS[int(entry["track"])]
		if absf(from.z - z) < DANGER_HALF_WIDTH:
			continue
		var crosses: bool = signf(from.z - z) != signf(to.z - z)
		if crosses or absf(to.z - z) < DANGER_HALF_WIDTH:
			return true
	return false


## Index of the mouth of `on_track` at the west (`side` -1) or east (+1) end.
static func mouth(on_track: int, side: float) -> int:
	return on_track * 2 + (0 if side < 0.0 else 1)


func _danger_track(at: Vector3) -> int:
	if _coming.is_empty() or not at.is_finite() or absf(at.x) >= PORTAL + 1.0:
		return -1
	for entry: Dictionary in _coming:
		var t: int = int(entry["track"])
		if absf(at.z - TRACKS[t]) < DANGER_HALF_WIDTH:
			return t
	return -1


func _mouth_position(on_track: int, side: float) -> Vector3:
	return Vector3(signf(side) * PORTAL, MOUTH_HEIGHT, TRACKS[on_track])


func _launch(entry: Dictionary) -> void:
	entry["left"] = true
	for train: RailTrain in trains:
		if is_instance_valid(train) and not train.running:
			train.speed = speed
			if train.run(TRACKS[int(entry["track"])], float(entry["heading"]), PORTAL):
				trains_run += 1
			return


func _finish() -> void:
	state = State.IDLE
	_coming.clear()
	_left = rng.randf_range(minf(gap_min, gap_max), maxf(gap_min, gap_max))
	_bell.stop()
	for glow: MeshInstance3D in _glows:
		glow.visible = false
	for i: int in _lamps.size():
		_lamps[i].material_override = _lamp_off
		_halos[i].visible = false


## Lamps of every coming track blink in turn at both ends while the group comes and runs; the mouths they come out of
## brighten over the last half of the warning and stay lit while they run.
func _show_warning() -> void:
	var blink: bool = fmod(_clock, BLINK_SECONDS * 2.0) < BLINK_SECONDS
	var tracks: Array[int] = active_tracks()
	for i: int in _lamps.size():
		var lit: bool = (i / 4) in tracks and (blink if i % 2 == 0 else not blink)
		_lamps[i].material_override = _lamp_on if lit else _lamp_off
		_halos[i].visible = lit
	var glow_on: float = 1.0 if state == State.RUNNING else clampf(1.0 - _left / maxf(0.01, warning_seconds * 0.5), 0.0, 1.0)
	var sources: Array[int] = []
	for entry: Dictionary in _coming:
		sources.append(mouth(int(entry["track"]), -float(entry["heading"])))
	for i: int in _glows.size():
		var lit: bool = i in sources and glow_on > 0.0
		_glows[i].visible = lit
		if lit:
			(_glows[i].material_override as StandardMaterial3D).albedo_color.a = glow_on * (0.8 + 0.2 * sin(_clock * 23.0 + float(i)))
			_glows[i].scale = Vector3.ONE * (0.7 + 0.3 * glow_on)


## Per track, west mouth then east: two lamps (lamp index mouth * 2 + 0 / 1) and a glow.
func _build_mouths() -> void:
	_lamp_on = _flat(LAMP_ON)
	_lamp_off = _flat(LAMP_OFF)
	var ball := SphereMesh.new()
	ball.radius = 0.11
	ball.height = 0.22
	ball.radial_segments = 10
	ball.rings = 5
	var halo := QuadMesh.new()
	halo.size = Vector2(0.6, 0.6)
	var halo_paint := _flat(Color(1.0, 0.45, 0.28, 0.75))
	halo_paint.albedo_texture = _radial(Color(1.0, 0.55, 0.35, 1.0), Color(1.0, 0.3, 0.2, 0.0))
	halo_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo_paint.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	halo.material = halo_paint
	var quad := QuadMesh.new()
	quad.size = Vector2(2.4, 2.4)
	var light: GradientTexture2D = _radial(Color(1.0, 0.86, 0.55, 1.0), Color(1.0, 0.62, 0.30, 0.0))
	for t: int in TRACKS.size():
		for side: float in [-1.0, 1.0]:
			for e: float in [-1.0, 1.0]:
				var lamp := MeshInstance3D.new()
				lamp.mesh = ball
				lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				lamp.material_override = _lamp_off
				lamp.position = Vector3(side * (PORTAL - 0.1), LAMP_HEIGHT, TRACKS[t] + e * LAMP_SIDE)
				add_child(lamp)
				_lamps.append(lamp)
				var shine := MeshInstance3D.new()
				shine.mesh = halo
				shine.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				shine.visible = false
				lamp.add_child(shine)
				_halos.append(shine)
			var glow := MeshInstance3D.new()
			glow.mesh = quad
			var paint := _flat(Color(1, 1, 1, 0))
			paint.albedo_texture = light
			paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			paint.cull_mode = BaseMaterial3D.CULL_DISABLED
			glow.material_override = paint
			glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			glow.position = Vector3(side * (PORTAL - 0.12), MOUTH_HEIGHT, TRACKS[t])
			glow.rotation.y = PI / 2.0
			glow.visible = false
			add_child(glow)
			_glows.append(glow)


func _voice(stream: AudioStream, volume: float) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.stream = stream
	voice.unit_size = 30.0
	voice.volume_db = volume
	if AudioServer.get_bus_index(&"SFX") >= 0:
		voice.bus = &"SFX"
	add_child(voice)
	return voice


func _play(voice: AudioStreamPlayer3D) -> void:
	if DisplayServer.get_name() != "headless" and voice.is_inside_tree():
		voice.play()


static func _flat(color: Color) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = color
	return paint


static func _radial(inner: Color, outer: Color) -> GradientTexture2D:
	var light := GradientTexture2D.new()
	light.fill = GradientTexture2D.FILL_RADIAL
	light.fill_from = Vector2(0.5, 0.5)
	light.fill_to = Vector2(1.0, 0.5)
	light.width = 64
	light.height = 64
	var ramp := Gradient.new()
	ramp.set_color(0, inner)
	ramp.set_color(1, outer)
	light.gradient = ramp
	return light
