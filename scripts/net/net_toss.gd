class_name NetToss
extends RefCounted
## One bomb of the own player, shown before the server's word for it is here (T-731): from the press that pulls it out,
## through the throw, until it has slid over to where the server has it. `body` is unseen and moves by this machine's
## physics in the hands of NetGhost; `node` is what is drawn. The server's bomb alone burns, hits and goes off.

## Seconds in which a thrown bomb slides over to the server's.
const FLIGHT_FADE: float = 0.5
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


func shift(by: Vector3) -> void:
	_was.origin += by
	var at: Transform3D = NetThings.place(body)
	at.origin += by
	body.global_transform = at
	PhysicsServer3D.body_set_state(body.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, at)


func drawn() -> Transform3D:
	return _was.interpolate_with(NetThings.place(body), Engine.get_physics_interpolation_fraction())


## Before the server's bomb is known, the fuse burns by this machine's clock.
func burn(at: Transform3D, delta: float) -> void:
	_age += delta
	var fuse: float = body.get_fuse_seconds()
	node.pose(at, maxf(fuse - _age, 0.01) if fuse > 0.0 else INF, false)


func free_body() -> void:
	if is_instance_valid(body):
		body.queue_free()
	body = null
