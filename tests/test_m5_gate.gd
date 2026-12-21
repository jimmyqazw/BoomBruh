extends Node3D
## T-599 M5 M-GATE: models, themes and quality levels on the game's own bodies, arenas and matches.
## - Files: every .glb loads unscaled with finite bounds; the low versions keep their triangle limits.
## - Looks never touch physics: masses, shapes and layers are the same with any model, quality or none.
## - Decoupling: a ThemeConfig made at run time dresses a character without a file or a core change.
## - R3 on all six arenas with modelled characters: push 0 / -500 / 999999 at zero distance and a target
##   freed in the same frame, while themes and quality change every frame.
## - Three rounds of a real deathmatch in models: nodes and memory stay flat.
## - 20 create/free cycles of dressed characters and props: no orphans.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m5_gate.tscn

const BODY: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const BOX: PackedScene = preload("res://scenes/items/powerup_box.tscn")
const FLAG: PackedScene = preload("res://scenes/items/game_flag.tscn")
const WEAPON: WeaponResource = preload("res://config/weapon_resource.tres")
const CHARACTERS: Array[String] = ["teddy_bear", "plush_penguin", "plush_dog", "plush_cow", "plush_cat", "plush_raccoon", "tabby_cat", "chubby_penguin"]
const CHARACTER_PATH: String = "res://assets/models/characters/%s/%s.glb"
const MODELS: String = "res://assets/models"
const CHARACTER_TRIANGLES: int = 3000  ## BLENDER_PIPELINE §1
const ARENA_TRIANGLES: int = 15000
const BOTS: Array[String] = ["res://config/bots/tier1_brawler.tres", "res://config/bots/tier1_bomber.tres", "res://config/bots/tier1_charger.tres"]
const MEMORY_DRIFT_BYTES: float = 4.0 * 1_048_576.0

var _checks: int = 0
var _failures: int = 0
var _dressed: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	ThemeManager.clear()
	_files()
	_textures()
	await _physics_untouched()
	await _new_theme()
	await _extremes()
	await _rounds()
	await _cycles()
	ModelQuality.level = ModelQuality.Level.LOW
	ThemeManager.clear()
	print("T-599 M5_GATE %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------ files
func _files() -> void:
	var files: Array[String] = _glbs(MODELS)
	var bad: Array[String] = []
	for file: String in files:
		var scene: PackedScene = load(file) as PackedScene
		var root: Node3D = scene.instantiate() as Node3D if scene != null else null
		if root == null:
			bad.append(file + " does not load")
			continue
		var triangles: int = 0
		for node: Node in root.find_children("*", "Node3D", true, false) + [root]:
			if not (node as Node3D).transform.is_finite() or not (node as Node3D).scale.is_equal_approx(Vector3.ONE):
				bad.append("%s: %s is scaled" % [file, node.name])
			var shown: MeshInstance3D = node as MeshInstance3D
			if shown == null:
				continue
			var box: AABB = shown.mesh.get_aabb()
			if not box.is_finite() or box.size.length() <= 0.0:
				bad.append("%s: %s has no size" % [file, node.name])
			@warning_ignore("integer_division")
			triangles += shown.mesh.get_faces().size() / 3
		var low: bool = not file.ends_with("_medium.glb") and not file.ends_with("_high.glb")
		var limit: int = CHARACTER_TRIANGLES if file.contains("/characters/") else ARENA_TRIANGLES
		if triangles <= 0 or (low and triangles > limit):
			bad.append("%s: %d triangles" % [file, triangles])
		root.free()
	_check(files.size() >= 80 and bad.is_empty(), "%d models load unscaled, low versions within their triangles %s" % [files.size(), str(bad)])


## Uncompressed pictures take four to eight times the memory. New ones arrive that way unless imported in the editor.
func _textures() -> void:
	var loose: Array[String] = []
	var count: int = 0
	for file: String in _found(MODELS, [".jpg", ".png"]):
		var picture: CompressedTexture2D = load(file) as CompressedTexture2D
		count += 1
		if picture == null or not picture.get_image().is_compressed():
			loose.append(file)
	_check(count >= 300 and loose.is_empty(), "%d model textures are compressed for the graphics chip %s" % [count, str(loose)])


func _glbs(folder: String) -> Array[String]:
	return _found(folder, [".glb"])


func _found(folder: String, endings: Array[String]) -> Array[String]:
	var found: Array[String] = []
	for entry: String in ResourceLoader.list_directory(folder):
		var path: String = folder.path_join(entry)
		if entry.ends_with("/"):
			found.append_array(_found(path.trim_suffix("/"), endings))
		elif endings.any(func(ending: String) -> bool: return entry.ends_with(ending)):
			found.append(path)
	return found


# ------------------------------------------------------------------ looks and physics
func _physics_untouched() -> void:
	var body: SpazBody = _spawn(self, Vector3.ZERO)
	await _frames(2)
	var plain: String = _physics_of(body)
	var same: bool = plain.length() > 100
	var drawn: bool = true
	for id: String in CHARACTERS:
		for level: int in ModelQuality.Level.values():
			body.model = load(ModelQuality.path_at(CHARACTER_PATH % [id, id], level as ModelQuality.Level)) as PackedScene
			same = same and _physics_of(body) == plain
			drawn = drawn and body.visual.mesh != null and body.visual.mesh.get_surface_count() == 1
	SpazBody.forget_looks()
	body.model = null
	_check(same and _physics_of(body) == plain, "8 characters × 3 qualities: masses, shapes and layers never change")
	_check(drawn, "every modelled character is drawn in one draw call")
	body.queue_free()
	var scaled: Array[String] = []
	for id: StringName in ArenaRegistry.MAPS:
		var arena: Node3D = ArenaRegistry.MAPS[id].instantiate() as Node3D
		add_child(arena)
		for shape: Node in arena.find_children("*", "CollisionShape3D", true, false):
			if not (shape as Node3D).global_basis.get_scale().is_equal_approx(Vector3.ONE):
				scaled.append("%s/%s" % [id, shape.name])
		arena.queue_free()
		await _frames(1)
	_check(scaled.is_empty(), "no scaled collision shape on the six arenas %s" % str(scaled))


## Everything physics knows about a body, as text.
func _physics_of(body: SpazBody) -> String:
	var facts: PackedStringArray = []
	for part: RigidBody3D in body.parts:
		facts.append("%s %f %d %d" % [part.name, part.mass, part.collision_layer, part.collision_mask])
		for node: Node in part.find_children("*", "CollisionShape3D", true, false):
			var shape: CollisionShape3D = node as CollisionShape3D
			facts.append("%s %s %s" % [shape.transform, shape.shape.get_class(), shape.shape.get_debug_mesh().get_aabb()])
	return "\n".join(facts)


# ------------------------------------------------------------------ decoupling
func _new_theme() -> void:
	var body: SpazBody = _spawn(self, Vector3.ZERO)
	await _frames(2)
	body.model = load(CHARACTER_PATH % ["teddy_bear", "teddy_bear"]) as PackedScene
	var known: int = ThemeManager.themes().size()
	var look: ThemeConfig = ThemeConfig.new()
	look.theme_id = &"gate_custom"
	look.recolor = true
	look.primary_color = Color(0.1, 0.7, 0.4)
	look.rim_light_energy = 0.9
	body.theme = look
	var paint: ShaderMaterial = body.visual.material_override as ShaderMaterial
	_check(paint.get_shader_parameter(&"primary") == look.primary_color and is_equal_approx(paint.get_shader_parameter(&"rim_strength") as float, 0.9)
		and ThemeManager.themes().size() == known, "a ThemeConfig made at run time dresses a character with no core change")
	body.queue_free()
	await _frames(2)


# ------------------------------------------------------------------ R3 extremes
func _extremes() -> void:
	var registry: ArenaRegistry = ArenaRegistry.new()
	add_child(registry)
	for id: StringName in ArenaRegistry.MAPS:
		registry.switch_arena(id)
		await registry.arena_changed
		await _frames(2)
		var centre: Vector3 = registry.arena.get_node(^"SpawnPoints").get_child(0).get(&"global_position") as Vector3
		var finite: bool = true
		for push: float in [0.0, -500.0, 999999.0]:
			var bodies: Array[SpazBody] = []
			for i: int in 3:
				var body: SpazBody = _spawn(registry.arena, centre + Vector3(0.9 * i, 0.8, 0.0))
				_dress(body, i)
				bodies.append(body)
			await _frames(3)
			var weapon: WeaponResource = WEAPON.duplicate() as WeaponResource
			weapon.explosion_impulse = push
			weapon.fuse_seconds = 10.0
			var bomb: BombBase = BOMB.instantiate() as BombBase
			bomb.weapon = weapon
			bomb.freeze = true
			registry.arena.add_child(bomb)
			bomb.global_position = bodies[0].global_position
			await _frames(1)
			bomb.request_explosion()
			bodies[1].queue_free()  # in the frame of the blast
			for i: int in 10:
				ThemeManager.next("P%d" % (i % 3))
				ModelQuality.level = (i % 3) as ModelQuality.Level
				ModelSkin.refresh_all(get_tree())
				if is_instance_valid(bodies[2]):
					_dress(bodies[2], i)
				await _frames(2)
				finite = finite and _finite(registry.arena)
			for body: Variant in bodies:
				if is_instance_valid(body):
					(body as SpazBody).queue_free()
			await _frames(3)
		ModelQuality.level = ModelQuality.Level.LOW
		_check(finite, "%s: push 0 / -500 / 999999 at zero distance, a target freed in the blast, looks changing: finite" % id)
	registry.queue_free()
	await _frames(3)


func _finite(root: Node) -> bool:
	for node: Node in root.find_children("*", "RigidBody3D", true, false):
		var body: RigidBody3D = node as RigidBody3D
		if not body.global_transform.is_finite() or not body.linear_velocity.is_finite() or not body.angular_velocity.is_finite():
			return false
	return true


# ------------------------------------------------------------------ rounds
func _rounds() -> void:
	var registry: ArenaRegistry = ArenaRegistry.new()
	add_child(registry)
	registry.switch_arena(&"crag")
	await registry.arena_changed
	# Every look once, so the first round already holds what later rounds reuse.
	var fitting: SpazBody = _spawn(registry.arena, Vector3(0, 3, 0))
	await _frames(2)
	for i: int in CHARACTERS.size():
		_dress(fitting, i)
	fitting.queue_free()
	await _frames(3)
	var rule: GameModeRule = (load("res://config/modes/deathmatch.tres") as GameModeRule).duplicate(true) as GameModeRule
	rule.options[&"kills_per_player"] = 2
	rule.time_limit_seconds = 40.0
	rule.results_seconds = 1.0
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = registry.arena
	director.spawn_registry = registry
	registry.arena.add_child(director)
	director.add_player(1)
	for i: int in 5:
		director.add_bot(load(BOTS[i % BOTS.size()]) as BotProfile)
	_dressed = 0
	director.member_spawned.connect(func(_member: TeamManager.Member, actor: SpazBody) -> void:
		_dress(actor, _dressed)
		_dressed += 1)
	var nodes: Array[int] = []
	var memory: Array[float] = []
	var ends: Array[int] = []
	var on_start: Callable = func(_n: int) -> void:
		nodes.append(_live_nodes(registry.arena))
		memory.append(float(OS.get_static_memory_usage()))
	var on_end: Callable = func(_w: Array[int]) -> void: ends.append(1)
	EventBus.round_started.connect(on_start)
	EventBus.round_ended.connect(on_end)
	director.start()
	var finite: bool = true
	for i: int in 120 * 45 * 4:
		if ends.size() >= 3 and nodes.size() >= 4:
			break
		if i % 30 == 0:
			finite = finite and _finite(registry.arena)
		await get_tree().physics_frame
	EventBus.round_started.disconnect(on_start)
	EventBus.round_ended.disconnect(on_end)
	_check(ends.size() >= 3 and finite, "three rounds in models start, fight and end; everything finite (%d dressed)" % _dressed)
	_check(nodes.size() >= 4 and nodes.max() == nodes.min(), "arena nodes the same at every round start %s" % str(nodes))
	var drift: float = memory.back() - memory[1] if memory.size() >= 4 else INF
	_check(drift <= MEMORY_DRIFT_BYTES, "static memory from round 2 on: %.2f MB (<= 4 MB)" % (drift / 1_048_576.0))
	director.stop()
	registry.queue_free()
	await _frames(5)


func _live_nodes(root: Node) -> int:
	if not is_instance_valid(root) or root.is_queued_for_deletion():
		return 0
	var total: int = 1
	for child: Node in root.get_children():
		total += _live_nodes(child)
	return total


# ------------------------------------------------------------------ cycles
func _cycles() -> void:
	var orphans: int = -1
	var nodes: int = -1
	for round_id: int in 21:
		var made: Array[Node] = []
		for i: int in 2:
			var body: SpazBody = _spawn(self, Vector3(2.0 * i, 1.0, 0.0))
			made.append(body)
		for scene: PackedScene in [BOX, FLAG, BOMB]:
			var prop: RigidBody3D = scene.instantiate() as RigidBody3D
			prop.freeze = true
			prop.position = Vector3(0, 1, 3)
			add_child(prop)
			made.append(prop)
		await _frames(1)
		_dress(made[0] as SpazBody, round_id)
		_dress(made[1] as SpazBody, round_id + 1)
		await _frames(1)
		for node: Node in made:
			node.queue_free()
		await _frames(3)
		if round_id == 0:
			orphans = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
			nodes = get_tree().get_node_count()
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans and get_tree().get_node_count() == nodes,
		"20 cycles of dressed characters and props: no orphans, no nodes left")


# ------------------------------------------------------------------ helpers
func _spawn(parent: Node, at: Vector3) -> SpazBody:
	var body: SpazBody = BODY.instantiate() as SpazBody
	parent.add_child(body)
	body.global_position = at
	return body


func _dress(body: SpazBody, number: int) -> void:
	var id: String = CHARACTERS[number % CHARACTERS.size()]
	body.model = load(ModelQuality.path(CHARACTER_PATH % [id, id])) as PackedScene
	ThemeManager.dress(body, "P%d" % (number % 3))


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("T-599 %s: %s" % ["PASS" if ok else "FAIL", label])
