class_name NetThings
extends RefCounted
## Everything on the field that is not a character: how the server describes it and how a player's machine shows it
## (T-724). Both sides of each kind stand here together. A thing is described once (Event.THING); what moves is in
## every state after that, what stays put is shown until Event.GONE. Nothing here can touch, hurt or be picked up.
##   bomb: look 0..4 (BOMBS), value fuse in ms, mark: its lamp is lit     flag: color, value seconds left to hold (mark)
##   box: look the powerup's id, value age in ms                          ball: look 0 football, 1 puck
##   cannon: its z axis is the barrel, value shots, mark: has saluted     snowman: value the number shown + 4 * presses
##   glow, ring, mark, flash, time: stay put

## Meta on meshes that modes build themselves.
const KIND: StringName = &"net_kind"
const BOMBS: Array[String] = ["res://scenes/weapons/bomb_basic.tscn", "res://scenes/weapons/bomb_ice.tscn", "res://scenes/weapons/bomb_impact.tscn",
	"res://scenes/weapons/bomb_sticky.tscn", "res://scenes/weapons/bomb_mine.tscn"]
const BALLS: Array[String] = ["res://scenes/items/sport_ball.tscn", "res://scenes/items/sport_puck.tscn"]
const FIXED: Array[String] = ["glow", "ring", "mark", "flash", "time"]


static var _scenes: Dictionary[String, PackedScene] = {}


## Loads and keeps every scene that may be needed, so nothing is read from disk in the middle of a match.
static func warm() -> void:
	for path: String in BOMBS + BALLS + ["res://scenes/items/game_flag.tscn", "res://scenes/items/powerup_box.tscn", "res://scenes/items/race_cannon.tscn", "res://scenes/items/race_snowman.tscn"]:
		scene(path)


## Before the server takes anyone in (T-731): what the first match would load and join while everybody waits for the
## next state. A character stands below the world for a moment, because its looks are put together only then.
static func rehearse(host: Node) -> void:
	warm()
	ModelSkin.warm_props()
	ContentCatalog.bots()
	ContentCatalog.characters()
	for path: String in ["res://scripts/systems/powerup_spawner.gd", "res://scripts/ai/ai_brain.gd"]:
		if ResourceLoader.exists(path):
			load(path)
	var body: Node3D = MatchDirector.DEFAULT_PLAYER.instantiate() as Node3D
	body.position = Vector3.DOWN * 500.0
	host.add_child(body)
	body.queue_free()


static func scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		_scenes[path] = load(path) as PackedScene
	return _scenes[path]


# ---- the server's side ---------------------------------------------------------------------------------------

## What a player's machine needs to build the same thing; empty for what is not shown.
static func describe(node: Node) -> Dictionary:
	if not node is Node3D or not (node as Node3D).visible:
		return {}
	if node is BombBase:
		return {"kind": "bomb", "look": maxi(BOMBS.find(node.scene_file_path), 0)}
	if node is GameFlag:
		return {"kind": "flag", "color": (node as GameFlag).color}
	if node is PowerupBox:
		var powerup: PowerupResource = (node as PowerupBox).powerup
		return {"kind": "box", "look": String(powerup.powerup_id) if powerup != null else ""}
	if node.is_in_group(&"sport_ball"):
		return {"kind": "ball", "look": maxi(BALLS.find(node.scene_file_path), 0)}
	if node is RaceCannon:
		return {"kind": "cannon"}
	if node is RaceSnowman:
		return {"kind": "snowman"}
	var at: Vector3 = (node as Node3D).global_position
	if node is FloorGlow:
		var glow: FloorGlow = node
		return {"kind": "glow", "at": at - Vector3.UP * FloorGlow.LIFT, "radius": glow.scale.x, "color": glow.paint(&"tint"), "strength": glow.paint(&"strength"), "hollow": glow.paint(&"hollow")}
	if node is RaceBadge:
		return {"kind": "time", "at": at, "text": (node as RaceBadge).text}
	if node.has_meta(KIND):
		return {"kind": str(node.get_meta(KIND)), "at": at}
	return {}


static func moves(spec: Dictionary) -> bool:
	return not FIXED.has(str(spec.get("kind", "")))


## Where it is after the last physics step. The nodes of bodies only follow at the start of the next one.
static func place(node: Node3D) -> Transform3D:
	var body: RigidBody3D = node as RigidBody3D
	if body == null or not body.is_inside_tree():
		return node.global_transform
	return PhysicsServer3D.body_get_state(body.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM)


static func read(node: Node3D, into: NetProtocol.Thing) -> void:
	into.pose = place(node)
	if node is BombBase:
		var fuse: float = (node as BombBase).get_fuse_time_left()
		into.value = clampi(roundi(fuse * 1000.0), 0, 65535) if is_finite(fuse) else 65535
		var lamp: Node3D = node.get_node_or_null(^"FuseMarker") as Node3D
		into.mark = lamp != null and lamp.visible
	elif node is PowerupBox:
		into.value = roundi((node as PowerupBox).age() * 1000.0)
	elif node is RaceCannon:
		into.pose = Transform3D(Basis(Vector3.UP, (node as RaceCannon)._yaw) * Basis(Vector3.RIGHT, -(node as RaceCannon)._lift), node.global_position)
		into.value = (node as RaceCannon).shots
		into.mark = (node as RaceCannon).saluted
	elif node is RaceSnowman:
		into.pose = Transform3D(Basis(Vector3.UP, (node as RaceSnowman).facing()), node.global_position)
		into.value = (node as RaceSnowman).number + (node as RaceSnowman).presses * 4


# ---- a player's side -----------------------------------------------------------------------------------------

## The node for `spec`, not yet in the tree; null for an unknown kind.
static func build(spec: Dictionary) -> Node3D:
	match str(spec.get("kind", "")):
		"bomb":
			return NetBomb.create(BOMBS[clampi(int(spec.get("look", 0)), 0, BOMBS.size() - 1)])
		"flag":
			var flag: GameFlag = scene("res://scenes/items/game_flag.tscn").instantiate() as GameFlag
			flag.color = spec["color"]
			return still(flag) as Node3D
		"box":
			var box: PowerupBox = scene("res://scenes/items/powerup_box.tscn").instantiate() as PowerupBox
			for powerup: PowerupResource in StatusComponent.DEFAULT_CATALOG:
				if String(powerup.powerup_id) == str(spec.get("look", "")):
					box.powerup = powerup
			return still(box) as Node3D
		"ball":
			return still(scene(BALLS[clampi(int(spec.get("look", 0)), 0, 1)]).instantiate() as RigidBody3D) as Node3D
		"cannon":
			return scene("res://scenes/items/race_cannon.tscn").instantiate() as Node3D
		"snowman":
			return scene("res://scenes/items/race_snowman.tscn").instantiate() as Node3D
		"glow":
			return FloorGlow.create(float(spec["radius"]), spec["color"], float(spec["strength"]), float(spec["hollow"]))
		"ring":
			return MeteorMode.make_ring(MeteorMode.ring_material())
		"mark":
			return CoopWavesMode.make_mark(CoopWavesMode.mark_material())
		"flash":
			return BallSportsMode.make_flash()
		"time":
			return RaceBadge.new()
	return null


## Once it is in the tree.
static func settle(node: Node3D, spec: Dictionary) -> void:
	if spec.get("at") is Vector3:
		node.global_position = spec["at"]
	match str(spec["kind"]):
		"flag", "box", "ball":
			still(node as RigidBody3D)
			node.set_physics_process(false)
			var pickup: Area3D = node.get_node_or_null(^"Pickup") as Area3D
			if pickup != null:
				pickup.monitoring = false
		"cannon", "snowman":
			node.set_physics_process(false)
			(node as CollisionObject3D).collision_layer = 0
		"glow":
			(node as FloorGlow).lay(spec["at"])
		"mark":
			CoopWavesMode.breathe(node as MeshInstance3D)
		"time":
			(node as RaceBadge).show_text(str(spec["text"]), true)


## No physics runs in it and nothing bumps into it.
static func still(body: RigidBody3D) -> RigidBody3D:
	body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	body.freeze = true
	body.collision_layer = 0
	body.collision_mask = 0
	return body


## Shows it between two states, `blend` 0..1. `spec` keeps what was last seen of its counters.
static func show(node: Node3D, spec: Dictionary, from: NetProtocol.Thing, to: NetProtocol.Thing, blend: float, delta: float) -> void:
	var pose: Transform3D = to.pose if from.pose.origin.distance_squared_to(to.pose.origin) > 25.0 else from.pose.interpolate_with(to.pose, blend)
	match str(spec["kind"]):
		"bomb":
			(node as NetBomb).pose(pose, INF if to.value == 65535 else lerpf(from.value, to.value, blend) / 1000.0, to.mark)
		"box":
			node.global_transform = pose
			_age_box(node as PowerupBox, lerpf(from.value, to.value, blend) / 1000.0)
		"cannon":
			node.global_position = pose.origin
			var along: Vector3 = pose.basis.z
			(node as RaceCannon)._pose(Vector2(atan2(along.x, along.z), asin(clampf(along.y, -1.0, 1.0))))
			if to.mark and not (node as RaceCannon).saluted:
				(node as RaceCannon).salute()
			elif to.value > int(spec.get("seen", to.value)):
				(node as RaceCannon).bang(along)
			spec["seen"] = to.value
		"snowman":
			var snowman: RaceSnowman = node as RaceSnowman
			snowman.follow(pose.origin, atan2(pose.basis.z.x, pose.basis.z.z), delta)
			@warning_ignore("integer_division")
			var presses: int = to.value / 4
			if presses > int(spec.get("seen", presses)):
				snowman.press()
			elif to.value % 4 > 0:
				snowman.show_number(to.value % 4)
			spec["seen"] = presses
		_:
			node.global_transform = pose


## As PowerupBox shows its age: flashing, then shrinking away.
static func _age_box(box: PowerupBox, age: float) -> void:
	var model: Node3D = box.get_node_or_null(^"Model") as Node3D
	if model != null:
		model.visible = age < box.flash_at_seconds or age >= box.lifetime_seconds or int(age * 8.0) % 2 == 0
		model.scale = Vector3.ONE * clampf(1.0 - (age - box.lifetime_seconds) / PowerupBox.SHRINK_SECONDS, 0.01, 1.0)
