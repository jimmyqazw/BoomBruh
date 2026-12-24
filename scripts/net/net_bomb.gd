class_name NetBomb
extends BombBase
## A bomb on a player's machine (T-905): it burns and shows, but only the server's bomb goes off.

## The unseen one that NetGhost holds and throws: it moves, and still never goes off.
var loose: bool = false


static func create(path: String) -> NetBomb:
	var node: BombBase = NetThings.scene(path).instantiate() as BombBase
	var kept: Dictionary = {}
	for key: StringName in [&"weapon", &"fuse_base", &"shell_metal"]:
		kept[key] = node.get(key)
	node.set_script(load("res://scripts/net/net_bomb.gd"))
	for key: StringName in kept:
		(node as Node).set(key, kept[key])
	var sensor: Node = (node as Node).get_node_or_null(^"Sensor")
	if sensor != null:
		sensor.free()
	return NetThings.still(node as Node as RigidBody3D) as NetBomb


static func create_loose(path: String) -> NetBomb:
	var bomb: NetBomb = create(path)
	bomb.loose = true
	bomb.fuse_base = 0.0
	bomb.visible = false
	var model: Node = bomb.get_node_or_null(^"Model")
	if model != null:
		model.free()
	bomb.top_level = true
	bomb.freeze = false
	bomb.collision_mask = 1 | NetGhost.BLOCK_LAYER
	return bomb


## `lit`: the small lamp of mines and impact bombs.
func pose(at: Transform3D, fuse: float, lit: bool) -> void:
	global_transform = at
	_fuse_remaining = maxf(fuse, 0.001)
	var lamp: Node3D = get_node_or_null(^"FuseMarker") as Node3D
	if lamp != null:
		lamp.visible = lit


func _physics_process(delta: float) -> void:
	if _pop_age < POP_END_SECONDS:
		_pop_age = minf(_pop_age + delta, POP_END_SECONDS)
		_apply_pop(pop_scale(_pop_age))


func _can_explode() -> bool:
	return loose
