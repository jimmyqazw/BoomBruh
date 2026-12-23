extends ArenaRegistry
## T-704: the match's HUD. Tags follow characters and hide behind the camera without flipping, show the shield
## and the curse countdown; the scoreboard sorts and names; the clock counts down; arrows point at off-screen flags
## from the right side even when the flag is behind; nothing is left behind when matches and HUDs come and go.
##   godot --headless --path . res://tests/test_hud.tscn

const HUD: PackedScene = preload("res://scenes/ui/hud_in_game.tscn")

var _checks: int = 0
var _failures: int = 0
var _camera: Camera3D
var _map: Node3D


func _ready() -> void:
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.make_current()
	arena_changed.connect(func(_id: StringName, map: Node3D) -> void: _map = map)
	switch_arena(&"shroom")
	await arena_changed
	await _deathmatch()
	await _ctf()
	_edges()
	await _churn()
	print("T-704 HUD %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _director(rule_path: String) -> MatchDirector:
	var director: MatchDirector = MatchDirector.new()
	director.rule = load(rule_path) as GameModeRule
	director.arena = _map
	director.spawn_registry = self
	_map.add_child(director)
	return director


func _look_at_arena(director: MatchDirector) -> void:
	var centre: Vector3 = director.arena_centre()
	_camera.look_at_from_position(centre + Vector3(0, 14, 13), centre)


func _deathmatch() -> void:
	var director: MatchDirector = _director("res://config/modes/deathmatch.tres")
	director.rule = director.rule.duplicate(true) as GameModeRule
	director.rule.start_countdown_seconds = 3.0
	director.add_player(1)
	director.add_player(2)
	director.add_bot(load("res://config/bots/" + ResourceLoader.list_directory("res://config/bots/")[0]) as BotProfile)
	var hud: HudInGame = HUD.instantiate() as HudInGame
	add_child(hud)
	hud.names = {1: "小熊"}
	hud.bind(director)
	director.start()
	_look_at_arena(director)
	await get_tree().process_frame
	_check(director.state == MatchDirector.State.COUNTDOWN and hud.clock_text().is_valid_int(), "the countdown shows its number (%s)" % hud.clock_text())
	_check(hud.clock_text() == "3", "it starts at 3")
	await _until(func() -> bool: return hud.tags().size() == 3, 10.0)
	_check(hud.tags().size() == 3, "one tag per character (%d)" % hud.tags().size())
	await get_tree().process_frame
	var mine: DiegeticTag = _tag_of_seat(hud, 1)
	_check(mine != null and mine.visible and mine.seat == 1, "player 1's tag shows over them")
	_check(_tag_of_seat(hud, 0) != null and _tag_of_seat(hud, 0).seat == 0, "a bot's tag has no seat dot")
	if mine == null:
		director.queue_free()
		hud.queue_free()
		return
	_check(mine.state()[0] == 0.0 and mine.state()[1] == 0, "no shield, no curse: nothing over the dot")
	var status: StatusComponent = mine.actor.get_node(^"Status") as StatusComponent
	status.apply_powerup(load("res://config/powerups/shield.tres") as PowerupResource)
	await get_tree().process_frame
	_check(float(mine.state()[0]) > 0.5, "the shield shows (%s)" % [mine.state()])
	status.apply_powerup(load("res://config/powerups/curse.tres") as PowerupResource)
	await get_tree().process_frame
	_check(int(mine.state()[1]) > 0, "the curse counts down (%s)" % [mine.state()])
	status.lift_curse()
	# Behind the camera: hidden, not mirrored onto the screen.
	var head: Vector3 = mine.anchor_point()
	_camera.look_at_from_position(head + Vector3(0, 0, -3), head + Vector3(0, 0, -10))
	await get_tree().process_frame
	_check(not mine.visible, "a character behind the camera has no tag")
	_look_at_arena(director)
	await get_tree().process_frame
	_check(mine.visible, "and it comes back in view")
	# Scoreboard.
	var ids: Array[int] = director.teams.team_ids()
	director.set_score(ids[2], 5)
	director.set_score(ids[0], 2)
	await get_tree().process_frame
	var rows: Array = hud.rows()
	_check(rows.size() == 3 and rows[0][1] == 5 and rows[1][0] == "小熊" and rows[1][1] == 2, "best first, the profile's name (%s)" % [rows])
	_check(String(rows[0][0]).begins_with("電腦"), "bots are named as computers")
	# A character removed: its tag goes too.
	var actor: SpazBody = mine.actor
	actor.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(not is_instance_valid(mine) or mine.is_queued_for_deletion(), "a removed character's tag goes")
	director.stop()
	director.queue_free()
	hud.queue_free()
	await get_tree().process_frame


func _ctf() -> void:
	var director: MatchDirector = _director("res://config/modes/ctf.tres")
	director.add_player(1)
	director.add_player(2)
	var hud: HudInGame = HUD.instantiate() as HudInGame
	add_child(hud)
	hud.bind(director)
	director.start()
	_look_at_arena(director)
	await _until(func() -> bool: return director.state == MatchDirector.State.PLAYING, 10.0)
	await get_tree().process_frame
	var flags: Dictionary[Node3D, Color] = hud.targets()
	_check(flags.size() == 2, "capture the flag gives the HUD its two flags")
	_check(director.active_rule().time_limit() <= 0.0 or hud.clock_text().contains(":"), "a timed round shows m:ss (%s)" % hud.clock_text())
	_check(hud.rows().size() == 2 and hud.rows()[0][0] in HudInGame.TEAM_WORDS, "team games list the teams")
	director.stop()
	director.queue_free()
	hud.queue_free()
	await get_tree().process_frame


## The arrow for a point off to the right is on the right edge pointing right; a point behind the camera on the
## right still points right (mirrored, not flipped); a point in view has none.
func _edges() -> void:
	_camera.look_at_from_position(Vector3(0, 0, 10), Vector3.ZERO)
	var screen: Rect2 = Rect2(Vector2.ZERO, Vector2(1440, 900))
	_check(HudInGame.edge_point(_camera, Vector3.ZERO, screen, 30.0) == null, "in view: no arrow")
	var right: Variant = HudInGame.edge_point(_camera, Vector3(80, 0, 0), screen, 30.0)
	_check(right != null and (right[1] as Vector2).x > 0.9 and is_equal_approx((right[0] as Vector2).x, 1410.0), "far right: on the right edge, pointing right (%s)" % [right])
	var behind_right: Variant = HudInGame.edge_point(_camera, Vector3(6, 0, 20), screen, 30.0)
	_check(behind_right != null and (behind_right[1] as Vector2).x > 0.0, "behind and to the right: still points right (%s)" % [behind_right])
	var behind: Variant = HudInGame.edge_point(_camera, Vector3(0, 0, 30), screen, 30.0)
	_check(behind != null and screen.grow(1.0).has_point(behind[0] as Vector2), "straight behind: an arrow on screen, no NaN")


## 20 matches with a HUD each, started and dropped: no orphan nodes, no tags left over.
func _churn() -> void:
	await get_tree().process_frame
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var hud: HudInGame = HUD.instantiate() as HudInGame
	add_child(hud)
	for i: int in 20:
		var director: MatchDirector = _director("res://config/modes/deathmatch.tres")
		director.add_player(1)
		hud.bind(director)
		director.start()
		await get_tree().physics_frame
		director.stop()
		director.queue_free()
		hud.bind(null)
		await get_tree().process_frame
	await get_tree().process_frame
	_check(hud.tags().is_empty(), "no tags left after 20 matches")
	hud.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	var left: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - orphans
	_check(left <= 0, "no orphan nodes (%d)" % left)


func _tag_of_seat(hud: HudInGame, seat: int) -> DiegeticTag:
	for tag: DiegeticTag in hud.tags():
		if tag.seat == seat:
			return tag
	return null


func _until(done: Callable, seconds: float) -> void:
	var limit: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < limit:
		await get_tree().physics_frame


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)
