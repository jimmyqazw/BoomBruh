extends Node
## T-715: item boxes in real matches, started the way the menu starts them: they come at irregular times at the arena's
## item points, a player who touches one gets it, and meteor shower has none.
##   godot --headless --path . res://tests/test_match_items.tscn -- [--shot=<png>]

const SPEED: int = 6

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	SaveManager.load_save("user://test_match_items.json")
	Engine.physics_ticks_per_second = 120 * SPEED
	Engine.max_physics_steps_per_frame = 8 * SPEED
	await _match("deathmatch", "football", true)
	await _match("meteor", "rampage", false)
	print("T-715 ITEMS %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL: " + what)


func _match(mode: String, arena: String, items: bool) -> void:
	Engine.time_scale = SPEED
	var setup: GameSetup = GameSetup.new()
	setup.games.assign([{"mode": "res://config/modes/%s.tres" % mode, "arena": arena, "team_mode": false, "rule": {"time_limit_seconds": 300.0}}])
	setup.series = GameSetup.FFA
	setup.players.assign([{"seat": 1, "device": "", "profile": ""}])
	var session: GameSession = GameSession.create(setup)
	add_child(session)
	session.juice.finisher_enabled = false
	var clock: Array[float] = [0.0]
	var times: Dictionary[Vector3, Array] = {}
	var director: MatchDirector = null
	var spawner: PowerupSpawner = null
	var got: Array[StringName] = []
	var note: Callable = func(_who: Node3D, id: StringName) -> void: got.append(id)
	EventBus.powerup_picked_up.connect(note)
	var fed: int = 0
	while clock[0] < 40.0:
		await get_tree().physics_frame
		Engine.time_scale = SPEED  # The session sets its own speed when a game starts.
		clock[0] += 1.0 / 120.0
		director = session.director()
		if spawner == null and director != null and director.is_playing():
			spawner = director.get_node_or_null(^"Powerups") as PowerupSpawner
			if spawner != null:
				spawner.box_spawned.connect(func(box: PowerupBox) -> void:
					var at: Vector3 = box.position - Vector3.UP * 3.0
					(times.get_or_add(at.snappedf(0.1), []) as Array).append(clock[0]))
		if spawner == null or clock[0] < 25.0 or fed >= 3:
			continue
		# Put the player on a box that has landed, as if they had walked there.
		var me: SpazBody = director.teams.members[0].actor()
		for box: PowerupBox in spawner._live_boxes():
			if me != null and got.size() == fed and box.age() > 1.2 and box.age() < 5.0 and box.powerup.status_effect != &"curse":
				if fed == 0 and DisplayServer.get_name() != "headless":
					await _shoot()
				var id: StringName = box.powerup.powerup_id
				me.global_position = box.global_position + Vector3.UP * 0.4
				for i: int in 60:
					await get_tree().physics_frame
					clock[0] += 1.0 / 120.0
				_check(got.has(id), "touching the %s box gives it" % id)
				_check(not is_instance_valid(box) or box.is_queued_for_deletion(), "the box is used up")
				var status: StatusComponent = me.get_node(^"Status") as StatusComponent if is_instance_valid(me) else null
				if status != null and id == &"triple_bombs":
					_check(status.bomb_capacity() == 3, "three bombs")
				fed = got.size() if got.size() > fed else fed + 1
				break
	EventBus.powerup_picked_up.disconnect(note)
	if items:
		var gaps: Array[float] = []
		var all: int = 0
		for at: Vector3 in times:
			all += times[at].size()
			for i: int in range(1, times[at].size()):
				gaps.append(snappedf(times[at][i] - times[at][i - 1], 0.1))
		print("  %d boxes at %d points in 40 s, seconds between: %s" % [all, times.size(), gaps])
		_check(times.size() == 4 and all >= 12 and all <= 28, "every item point drops, about as often as the original")
		_check(not gaps.is_empty() and gaps.min() >= 5.9 and gaps.max() <= 11.0 and gaps.max() - gaps.min() > 0.5, "at irregular times")
		_check(fed > 0, "a box was picked up")
	else:
		_check(spawner == null and got.is_empty(), "%s has no boxes" % mode)
	session.leave()
	session.queue_free()
	for i: int in 5:
		await get_tree().process_frame
	_check(get_tree().root.find_children("*", "PowerupBox", true, false).is_empty(), "no box is left behind")


func _shoot() -> void:
	var path: String = NetProtocol.argument("shot")
	if not path.is_empty():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(path)
