class_name NetToss
extends RefCounted
## One bomb of the own player, shown before the server's word for it is here (T-731): from the press that pulls it out,
## through the throw and the flight, until it lies where the server has it. `body` is unseen and moves by this machine's
## physics in the hands of NetGhost; `node` is what is drawn. The server's bomb alone burns, hits and goes off.

## The server's picture is late by the way there and back, so a flying bomb is never drawn there: that held it back in
## the air. Instead the flight here is compared with the server's at the same time after the throw, and only the real
## difference is taken off it (T-735). When the server's lies still, it slides over in REST_FADE.
const REST_FADE: float = 0.25
## Over to the server's in the air after all: something else moved it there.
const FLIGHT_FADE: float = 0.5
const LOST_METRES: float = 2.5
const LONGEST_STEPS: int = 180
## Speed (m/s) below which it lies still, and for how many states.
const REST_SPEED: float = 0.4
const REST_STATES: int = 3
## How fast the jerk of a correction fades (1/s), the least one (m), and the share of a wrong speed taken off per state.
const SLIP_FADE: float = 7.0
const CLOSE: float = 0.02
const SPEED_SHARE: float = 0.28
## Gravity alone moved it so far: within this (m/s).
const FREE_SPEED: float = 1.5
const DROP_FADE: float = 0.12
const THROW_IN: float = 0.1

var node: NetBomb
var body: NetBomb
var look: int = 0
## The server's number for it, 0 while that is on its way.
var id: int = 0
var tossed: bool = false
## The server had its say: on to its picture.
var fades: bool = false
## Until when the server's answer is waited for.
var until: float = 0.0
var share: float = 1.0
var fade_seconds: float = DROP_FADE
## Where it was after each physics step since the throw, corrections included, and its speed at the throw.
var path: PackedVector3Array = []
var start_speed: Vector3 = Vector3.ZERO
## For the tests: the differences found (m).
var errors: PackedFloat32Array = []
var _told_speed: bool = false
var _still: int = 0
## The server's last place for it, by steps after the throw.
var _known_at: int = -1
var _known: Vector3 = Vector3.ZERO
## What is still drawn of the corrections already made.
var _slip: Vector3 = Vector3.ZERO
var _age: float = 0.0
var _was: Transform3D


func _init(what: NetBomb, kind: int, wait_until: float) -> void:
	body = what
	look = kind
	until = wait_until
	_was = body.global_transform


## At the start of a physics step: where the last one left it.
func step() -> void:
	if is_instance_valid(body):
		_was = NetThings.place(body)
		if tossed:
			path.append(_was.origin)


func shift(by: Vector3) -> void:
	_was.origin += by
	var at: Transform3D = NetThings.place(body)
	at.origin += by
	body.global_transform = at
	PhysicsServer3D.body_set_state(body.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, at)


func drawn(delta: float = 0.0) -> Transform3D:
	_slip *= exp(-SLIP_FADE * delta)
	var out: Transform3D = _was.interpolate_with(NetThings.place(body), Engine.get_physics_interpolation_fraction())
	out.origin += _slip
	return out


func fade(seconds: float) -> void:
	if not fades:
		fades = true
		fade_seconds = seconds


## The server has it at `at`, `steps` physics steps after the throw, which it made with `speed`.
func compare(at: Vector3, steps: int, speed: Vector3) -> void:
	if fades or not is_instance_valid(body) or not at.is_finite() or steps < 0 or steps <= _known_at:
		return
	var moved: Vector3 = (at - _known) * 120.0 / (steps - _known_at) if _known_at >= 0 else Vector3.INF
	var before: int = _known_at
	_known_at = steps
	_known = at
	_still = _still + 1 if moved.length() < REST_SPEED else 0
	if _still >= REST_STATES:
		fade(REST_FADE)
		return
	if steps > LONGEST_STEPS:
		fade(FLIGHT_FADE)
		return
	if steps >= path.size():
		return
	if not _told_speed:
		_told_speed = true
		var fallen: Vector3 = body.get_gravity() * path.size() / 120.0
		if (body.linear_velocity - start_speed - fallen).length() < FREE_SPEED:
			_turn(speed - start_speed, 0)
	var off: Vector3 = at - path[steps]
	errors.append(off.length())
	if off.length() > LOST_METRES:
		fade(FLIGHT_FADE)
		return
	if before >= 0 and moved.is_finite():
		# A bounce comes a step sooner or later: only a difference that stays adds up.
		var wrong: Vector3 = moved - (path[steps] - path[before]) * 120.0 / (steps - before)
		wrong.y = 0.0
		if wrong.length() > 0.3:
			_turn(wrong * SPEED_SHARE, steps)
			off = at - path[steps]
	if off.length() > CLOSE:
		for step: int in range(steps, path.size()):
			path[step] += off
		_move(off)


## `more` speed since that step.
func _turn(more: Vector3, since: int) -> void:
	if not more.is_finite() or more.length() > 20.0:
		return
	body.linear_velocity += more
	for step: int in range(since, path.size()):
		path[step] += more * (step - since) / 120.0
	_move(more * (path.size() - 1 - since) / 120.0)


## The picture follows little by little. Not through walls or the ground.
func _move(by: Vector3) -> void:
	var from: Vector3 = NetThings.place(body).origin
	var hit: Dictionary = body.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + by, 1)) if by.length() > 0.001 else {}
	if not hit.is_empty():
		by = (hit["position"] as Vector3) + (hit["normal"] as Vector3) * 0.2 - from
	shift(by)
	_slip -= by


## Before the server's bomb is known, the fuse burns by this machine's clock.
func burn(at: Transform3D, delta: float) -> void:
	_age += delta
	var fuse: float = body.get_fuse_seconds()
	node.pose(at, maxf(fuse - _age, 0.01) if fuse > 0.0 else INF, false)


func free_body() -> void:
	if is_instance_valid(body):
		body.queue_free()
	body = null
