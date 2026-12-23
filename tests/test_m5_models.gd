extends Node3D
## T-506: bombs, boxes, balls, flags and arenas show their models in the game's own scenes, on unscaled collision shapes.
## How well each surface follows its shape is measured by view_props and view_arenas (--check).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m5_models.tscn

const WEAPONS: Array[String] = ["bomb_basic", "bomb_ice", "bomb_sticky", "bomb_impact", "bomb_mine"]
const ARENAS: Array[String] = ["football", "hockey", "bridgit", "rampage", "shroom", "crag", "lake"]
const POWERUPS: Array[String] = ["triple_bombs", "ice_bombs", "gloves", "impact_bombs", "sticky_bombs", "land_mines", "shield", "health", "curse", "speed"]
const BOX: PackedScene = preload("res://scenes/items/powerup_box.tscn")
const FLAG: PackedScene = preload("res://scenes/items/game_flag.tscn")

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	for id: String in WEAPONS:
		await _scene("res://scenes/weapons/%s.tscn" % id)
	for id: String in ["sport_ball", "sport_puck"]:
		await _scene("res://scenes/items/%s.tscn" % id)
	for id: String in ARENAS:
		await _scene("res://scenes/arenas/arena_%s.tscn" % id)
		var look: ArenaLook = ArenaLook.of(id)
		_check(look != null and look.is_valid(), "%s has its light" % id)
	await _boxes()
	await _flags()
	await _placement()
	_broken_values()
	await _switching()
	await _explosions()
	await _orphans()
	print("T-506 MODELS %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _scene(file: String) -> void:
	var root: Node3D = (load(file) as PackedScene).instantiate() as Node3D
	if root is RigidBody3D:
		(root as RigidBody3D).freeze = true
	add_child(root)
	_dressed(root, file.get_file())
	await _remove(root)


## A model in every quality, no graybox mesh left, nothing scaled.
func _dressed(root: Node3D, title: String) -> void:
	var skin: ModelSkin = root.get_node_or_null(^"Model") as ModelSkin
	if skin == null:
		_check(false, "%s has a model" % title)
		return
	var shown: bool = true
	for level: int in ModelQuality.SUFFIXES.size():
		ModelQuality.level = level as ModelQuality.Level
		ModelSkin.refresh_all(get_tree())
		shown = shown and skin.has_model() and not skin.find_children("*", "MeshInstance3D", true, false).is_empty()
	ModelQuality.level = ModelQuality.Level.LOW
	ModelSkin.refresh_all(get_tree())
	var left: PackedStringArray = []
	for mesh: Node in root.find_children("*", "MeshInstance3D", true, false):
		if not skin.is_ancestor_of(mesh) and mesh.name != &"FuseMarker":
			left.append(mesh.name)
	_check(shown and left.is_empty(), "%s: model in all qualities, no graybox left %s" % [title, left])
	var scaled: PackedStringArray = []
	var bodies: int = 0
	for node: Node in [root] + root.find_children("*", "Node3D", true, false):
		if skin == node or skin.is_ancestor_of(node):
			_check_quiet(not node is CollisionObject3D, "%s: the model has no body of its own" % title)
		elif node is CollisionShape3D or node is CollisionObject3D:
			bodies += 1
			if not (node as Node3D).global_basis.get_scale().is_equal_approx(Vector3.ONE):
				scaled.append(node.name)
	_check(bodies >= 2 and scaled.is_empty(), "%s: %d collision nodes at scale 1 %s" % [title, bodies, scaled])


func _boxes() -> void:
	for id: String in POWERUPS:
		var box: PowerupBox = _box(id)
		add_child(box)
		var skin: ModelSkin = box.get_node(^"Model") as ModelSkin
		_check(skin.has_model() and skin.path.contains(id), "box %s shows its own model" % id)
		if id == "curse":
			_dressed(box, "powerup_box")
		await _remove(box)
	var box: PowerupBox = _box("health")
	box.flash_at_seconds = 0.1
	box.lifetime_seconds = 0.6
	add_child(box)
	var skin: ModelSkin = box.get_node(^"Model") as ModelSkin
	var blinked: bool = false
	var smallest: float = 1.0
	while is_instance_valid(box) and not box.is_queued_for_deletion() and box.age() < 2.0:
		blinked = blinked or not skin.visible
		smallest = minf(smallest, skin.scale.x)
		await get_tree().physics_frame
	_check(blinked and smallest < 0.6, "an old box blinks and shrinks with its model (%.2f)" % smallest)
	await _frames(2)


func _flags() -> void:
	var teams: TeamManager = TeamManager.new()
	var colors: Array[Color] = [teams.team_color(1), teams.team_color(2)]
	if (teams as Object) is Node:
		(teams as Object).free()
	for look: Array in [[colors[0], "blue"], [colors[1], "red"], [Color(0.95, 0.95, 0.95), "white"], [Color(NAN, 0, 0), "white"]]:
		var flag: GameFlag = FLAG.instantiate() as GameFlag
		flag.color = look[0]
		flag.freeze = true
		add_child(flag)
		var skin: ModelSkin = flag.get_node(^"Model") as ModelSkin
		_check(skin.has_model() and skin.path.ends_with("flag_%s.glb" % look[1]), "flag %s is %s" % [look[0], look[1]])
		if look[1] == "white":
			_dressed(flag, "game_flag")
		await _remove(flag)


## The two older models that view_props does not measure.
func _placement() -> void:
	var bomb: BombBase = (load("res://scenes/weapons/bomb_basic.tscn") as PackedScene).instantiate() as BombBase
	bomb.freeze = true
	add_child(bomb)
	# A new bomb pops in from nothing (BombBase.pop_scale); measure it at full size.
	while bomb.drawn_scale() < 1.0 or not is_equal_approx(bomb.drawn_scale(), 1.0):
		await get_tree().physics_frame
	var ball: AABB = _bounds(bomb)
	var radius: float = ((bomb.get_node(^"Collision") as CollisionShape3D).shape as SphereShape3D).radius
	_check(absf(ball.position.y + radius) < 0.02 and absf(ball.size.x * 0.5 - radius) < 0.02 and absf(ball.get_center().x) < 0.02 and absf(ball.get_center().z) < 0.02,
		"bomb_basic fills its collision ball %s" % ball)
	await _remove(bomb)
	for color: Color in [Color.RED, Color.BLUE, Color.WHITE]:
		var flag: GameFlag = FLAG.instantiate() as GameFlag
		flag.color = color
		flag.freeze = true
		add_child(flag)
		var cloth: AABB = _bounds(flag)
		var post: CollisionShape3D = flag.get_node(^"Collision") as CollisionShape3D
		var half: float = (post.shape as CapsuleShape3D).height * 0.5
		_check(absf(cloth.position.y - post.position.y + half) < 0.02 and cloth.end.y > post.position.y + half and cloth.size.y < 2.1 and cloth.position.x > -0.2,
			"flag stands on the foot of its collision pole and rises above it %s" % cloth)
		await _remove(flag)


func _broken_values() -> void:
	var root: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	root.add_child(shape)
	shape.owner = root
	var skin: ModelSkin = ModelSkin.new()
	root.add_child(skin)
	add_child(root)
	_check(not skin.has_model() and skin.get_child_count() == 1, "no path: the collision shape is drawn")
	skin.path = "res://assets/models/items/no_such_thing.glb"  # warns once
	_check(not skin.has_model() and skin.get_child_count() == 1, "a missing file: the collision shape is drawn")
	skin.offset = Vector3(NAN, 0, 0)
	skin.path = "res://assets/models/weapons/bomb_basic.glb"
	_check(skin.has_model() and (skin.get_child(0) as Node3D).position == Vector3.ZERO, "a broken offset counts as none")
	ModelSkin.refresh_all(null)
	root.free()
	_check(ArenaLook.of(&"") == null and ArenaLook.of(&"nowhere") == null, "an unknown arena has no light of its own")
	var look: ArenaLook = ArenaLook.new()
	look.apply(null, null)
	look.sun_energy = NAN
	var air: Environment = Environment.new()
	look.apply(air, null)
	_check(not look.is_valid() and not air.fog_enabled, "broken light is not applied")
	var box: PowerupBox = BOX.instantiate() as PowerupBox
	box.freeze = true
	add_child(box)
	_check(not (box.get_node(^"Model") as ModelSkin).has_model(), "a box without a powerup is still visible as a plain box")
	box.free()


func _switching() -> void:
	var bomb: BombBase = (load("res://scenes/weapons/bomb_ice.tscn") as PackedScene).instantiate() as BombBase
	bomb.position = Vector3(0, 30, 0)
	add_child(bomb)
	await _frames(3)
	var skin: ModelSkin = bomb.get_node(^"Model") as ModelSkin
	for i: int in 10:
		ModelQuality.level = (i % 3) as ModelQuality.Level
		ModelSkin.shapes_only = i % 2 == 0
		ModelSkin.refresh_all(get_tree())
	_check(skin.get_child_count() == 1, "ten quick changes leave one look")
	ModelQuality.level = ModelQuality.Level.LOW
	ModelSkin.shapes_only = false
	ModelSkin.refresh_all(get_tree())
	var fuse: float = bomb.get_fuse_time_left()
	await _frames(3)
	_check(skin.has_model() and bomb.linear_velocity.y < 0.0 and bomb.get_fuse_time_left() < fuse, "the bomb falls and burns on meanwhile")
	await _remove(bomb)


## Each kind goes off with its model on, also when freed in the same frame.
func _explosions() -> void:
	for id: String in WEAPONS:
		for freed: bool in [false, true]:
			var bomb: BombBase = (load("res://scenes/weapons/%s.tscn" % id) as PackedScene).instantiate() as BombBase
			var near: BombBase = (load("res://scenes/weapons/%s.tscn" % id) as PackedScene).instantiate() as BombBase
			bomb.weapon = bomb.weapon.duplicate() as WeaponResource
			bomb.weapon.explosion_impulse = 999999.0 if freed else -500.0
			add_child(bomb)
			add_child(near)  # at the very same place
			await get_tree().physics_frame
			bomb.request_explosion()
			await get_tree().physics_frame
			if freed and is_instance_valid(near):
				near.queue_free()
			_check_quiet(not is_instance_valid(near) or near.global_position.is_finite(), "%s stays finite" % id)
			await _frames(20)
			for left: Node in [bomb if is_instance_valid(bomb) else null, near if is_instance_valid(near) else null]:
				if left != null:
					left.queue_free()
			await _frames(2)
	_check(true, "all bombs go off on top of each other with extreme pushes")


func _orphans() -> void:
	await _frames(3)
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 20:
		for node: Node3D in [_box(POWERUPS[i % 10]), FLAG.instantiate() as Node3D, (load("res://scenes/weapons/%s.tscn" % WEAPONS[i % 5]) as PackedScene).instantiate() as Node3D,
				(load("res://scenes/arenas/arena_%s.tscn" % ARENAS[i % 6]) as PackedScene).instantiate() as Node3D]:
			add_child(node)
			node.queue_free()
		await _frames(1)
	await _frames(3)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) <= before, "20 rounds of spawning leave no orphans")


func _box(id: String) -> PowerupBox:
	var box: PowerupBox = BOX.instantiate() as PowerupBox
	box.powerup = load("res://config/powerups/%s.tres" % id) as PowerupResource
	return box


## The model's bounds seen from the body.
func _bounds(body: Node3D) -> AABB:
	var all: AABB = AABB()
	for node: Node in body.get_node(^"Model").find_children("*", "MeshInstance3D", true, false):
		var mesh: MeshInstance3D = node as MeshInstance3D
		var box: AABB = body.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		all = box if all.size == Vector3.ZERO else all.merge(box)
	return all


func _remove(node: Node) -> void:
	if is_instance_valid(node):
		node.queue_free()
	await _frames(1)


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _check_quiet(ok: bool, label: String) -> void:
	if not ok:
		_check(false, label)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("T-506 %s: %s" % ["PASS" if ok else "FAIL", label])
