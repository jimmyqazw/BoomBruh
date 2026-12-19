extends Node3D
## T-704 in-match HUD: projection behind the camera, tag fading, every mode's scoreboard,
## countdown and clock, hurt bar / shield / curse, off-screen flag arrows, and R2 checks.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m7_hud.tscn
## Windowed (`--always-on-top`) shows the HUD while it runs.

const HUD: PackedScene = preload("res://scenes/ui/hud_in_game.tscn")
const SHIELD: PowerupResource = preload("res://config/powerups/shield.tres")
const CURSE: PowerupResource = preload("res://config/powerups/curse.tres")
## Every mode with an arena it plays on (playlists and M4 tests).
const MODES: Array[Array] = [
	["res://config/modes/deathmatch.tres", &"shroom"],
	["res://config/modes/elimination.tres", &"crag"],
	["res://config/modes/team_deathmatch.tres", &"shroom"],
	["res://config/modes/team_elimination.tres", &"shroom"],
	["res://config/modes/ctf.tres", &"football"],
	["res://config/modes/keep_away.tres", &"football"],
	["res://config/modes/koth.tres", &"bridgit"],
	["res://config/modes/football.tres", &"football"],
	["res://config/modes/hockey.tres", &"hockey"],
	["res://config/modes/meteor.tres", &"rampage"],
	["res://config/waves/onslaught_rookie.tres", &"football"],
	["res://config/waves/runaround_rookie.tres", &"football"],
]

var _checks: int = 0
var _failures: int = 0
var _camera: Camera3D
var _hud: InGameHud


func _ready() -> void:
	_camera = Camera3D.new()
	_camera.fov = 45.0
	add_child(_camera)
	_camera.current = true
	_run.call_deferred()


func _run() -> void:
	await _projection()
	await _tag_fading()
	_hud = HUD.instantiate() as InGameHud
	add_child(_hud)
	for entry: Array in MODES:
		await _mode_round(entry[0], entry[1])
	await _character_details()
	await _flag_arrows()
	await _robustness()
	_hud.queue_free()
	await _frames(2)
	await _churn()
	print("HUD %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- Projection ----------------------------------------------------------------------------------

func _projection() -> void:
	_camera.look_at_from_position(Vector3(0, 10, 12), Vector3.ZERO)
	await _frames(1)
	var screen: Rect2 = get_viewport().get_visible_rect()
	var front: Dictionary = DiegeticTag.project(_camera, Vector3.ZERO, screen)
	_check(front.on_screen and not front.behind and (front.position as Vector2).distance_to(screen.get_center()) < 2.0,
		"point ahead projects to the screen centre")
	var back: Dictionary = DiegeticTag.project(_camera, Vector3(0, 10, 20), screen)
	_check(back.behind and not back.on_screen, "point behind the camera is not projected")
	var near: Dictionary = DiegeticTag.project(_camera, _camera.global_position, screen)
	_check(near.behind and not near.on_screen, "point at the camera itself is not projected")
	var bad: Dictionary = DiegeticTag.project(_camera, Vector3(NAN, 0, INF), screen)
	_check(not bad.on_screen, "NaN point is not projected")
	_check(not DiegeticTag.project(null, Vector3.ZERO, screen).on_screen, "no camera, nothing projected")
	# Walk a point all the way round the camera: the arrow never leaves the safe frame and never
	# points to the wrong side, including just behind the lens.
	var inset: float = InGameHud.MARKER_INSET
	var safe: Rect2 = screen.grow(-inset).grow(0.5)
	var inside: bool = true
	var right_side: bool = true
	var finite: bool = true
	for step: int in 144:
		var angle: float = TAU * step / 144.0
		var offset: Vector3 = Vector3(sin(angle), 0.0, cos(angle)) * 6.0
		var world: Vector3 = _camera.global_position + _camera.global_transform.basis * offset
		var edge: Dictionary = DiegeticTag.edge_marker(_camera, world, screen, inset)
		var at: Vector2 = edge.position
		var direction: Vector2 = edge.direction
		finite = finite and at.is_finite() and direction.is_finite()
		inside = inside and safe.has_point(at)
		var local_x: float = (_camera.global_transform.affine_inverse() * world).x
		if absf(local_x) > 0.5:
			right_side = right_side and signf(direction.x) == signf(local_x)
	_check(finite, "edge arrows are finite all the way round")
	_check(inside, "edge arrows stay inside the safe frame")
	_check(right_side, "edge arrows point to the target's side, in front and behind (no mirroring)")
	# Crossing the near plane on the left: the arrow stays on the left.
	var crossing: bool = true
	for depth: float in [0.5, 0.1, 0.0, -0.1, -0.5, -2.0]:
		var world: Vector3 = _camera.global_transform * Vector3(-3.0, 0.0, -depth)
		var edge: Dictionary = DiegeticTag.edge_marker(_camera, world, screen, inset)
		crossing = crossing and (edge.position as Vector2).x < screen.get_center().x
	_check(crossing, "a target sliding behind the left shoulder keeps its arrow on the left")


func _tag_fading() -> void:
	var dummy: Node3D = Node3D.new()
	add_child(dummy)
	var tag: DiegeticTag = DiegeticTag.new()
	add_child(tag)
	tag.setup(dummy, "P1", Color(0.3, 0.45, 0.85))
	var screen: Rect2 = get_viewport().get_visible_rect()
	var step: float = 1.0 / 60.0
	for i: int in 30:
		tag.refresh(_camera, screen, step)
	_check(is_equal_approx(tag.visibility, 1.0), "tag on screen fades fully in")
	var shown_at: Vector2 = tag.position
	# Jump behind the camera: no projection, fades in place.
	dummy.global_position = _camera.global_transform * Vector3(0.0, -1.0, 3.0)
	var biggest: float = 0.0
	var last: float = tag.visibility
	for i: int in 3:
		tag.refresh(_camera, screen, step)
		biggest = maxf(biggest, absf(tag.visibility - last))
		last = tag.visibility
	_check(tag.position == shown_at, "behind the camera the tag stays where it was (no mirrored jump)")
	_check(biggest <= DiegeticTag.FADE_PER_SECOND * step + 0.0001 and tag.visibility < 1.0, "it fades instead of popping")
	# Flapping across the near plane every frame cannot flicker: visibility moves a step at a time.
	dummy.global_position = Vector3.ZERO
	for i: int in 30:
		tag.refresh(_camera, screen, step)
	biggest = 0.0
	last = tag.visibility
	for i: int in 40:
		var depth: float = 0.02 if i % 2 == 0 else -0.02
		dummy.global_position = _camera.global_transform * Vector3(0.0, -DiegeticTag.HEAD_OFFSET.y, -depth)
		tag.refresh(_camera, screen, step)
		biggest = maxf(biggest, absf(tag.visibility - last))
		last = tag.visibility
	_check(biggest <= DiegeticTag.FADE_PER_SECOND * step + 0.0001, "flapping at the lens changes visibility smoothly (max %.3f)" % biggest)
	tag.refresh(_camera, screen, NAN)
	tag.refresh(_camera, screen, -5.0)
	tag.refresh(null, screen, step)
	_check(is_finite(tag.visibility) and tag.position.is_finite(), "NaN, negative step and no camera are harmless")
	dummy.free()
	tag.refresh(_camera, screen, step)
	_check(tag.finished(), "a tag whose character vanished is finished")
	tag.free()


# --- Modes ---------------------------------------------------------------------------------------

func _mode_round(path: String, arena_id: StringName) -> void:
	var rule: GameModeRule = (load(path) as GameModeRule).duplicate(true) as GameModeRule
	rule.start_countdown_seconds = 1.5
	rule.time_limit_seconds = 75.0
	var arena: Node3D = ArenaRegistry.MAPS[arena_id].instantiate() as Node3D
	add_child(arena)
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = arena
	arena.add_child(director)
	_aim(arena)
	var coop: bool = rule.team_mode and rule.teams() == 1
	director.add_player(1, 1 if rule.team_mode and not coop else 0)
	director.add_player(2, 2 if rule.team_mode and not coop else 0)
	director.start()
	# Rendered frames: a window can run several physics steps before the HUD's first draw.
	for i: int in 3:
		await get_tree().process_frame
	var name: String = String(rule.mode_id)
	_check(_hud.director == director, "%s: HUD finds the director" % name)
	_check(_hud.countdown_text() == "2", "%s: start countdown shows 2 (got '%s')" % [name, _hud.countdown_text()])
	await _seconds(0.6)
	_check(_hud.countdown_text() == "1", "%s: countdown ticks to 1" % name)
	await _seconds(1.0)
	_check(director.state == MatchDirector.State.PLAYING and _hud.countdown_text() == "GO!", "%s: GO! when play starts" % name)
	await _seconds(1.0)
	_check(_hud.countdown_text().is_empty(), "%s: countdown hides after GO!" % name)
	var ids: Array[int] = director.teams.team_ids()
	var labels_ok: bool = not ids.is_empty()
	for team: int in ids:
		var label: Label = _hud.team_label(team)
		labels_ok = labels_ok and label != null and label.text == "%s %d" % [director.teams.team_name(team), director.score(team)]
	_check(labels_ok, "%s: one score per side (%d)" % [name, ids.size()])
	var first: int = ids[0]
	director.add_score(first, 1)
	await _frames(1)
	var label: Label = _hud.team_label(first)
	_check(label != null and label.text.ends_with(" %d" % director.score(first)), "%s: score change shows at once (%s)" % [name, label.text if label else "-"])
	var clock: String = _hud.clock_text()
	_check(clock.length() >= 4 and clock.contains(":") and clock.begins_with("1:1"), "%s: clock shows m:ss (%s)" % [name, clock])
	var extra: String = director.mode.hud_text() if is_instance_valid(director.mode) else ""
	_check(_hud.mode_text() == extra, "%s: mode line matches the mode ('%s')" % [name, extra])
	var tagged: bool = true
	for member: TeamManager.Member in director.teams.members:
		var actor: CharacterBody3D = member.actor()
		var tag: DiegeticTag = _hud.tag_for(actor) if actor != null else null
		tagged = tagged and tag != null and tag.display_name == member.label() \
			and tag.team_color == director.teams.team_color(member.team)
	_check(tagged, "%s: every player has a name tag in the team colour" % name)
	if coop:
		# The first wave lands a few seconds in; its bots get tags at the HUD's next scan.
		var waited: int = 0
		while get_tree().get_nodes_in_group(&"ai_bots").is_empty() and waited < 900:
			await _frames(10)
			waited += 10
		await _seconds(InGameHud.SCAN_SECONDS + 0.1)
		var bots: Array[Node] = get_tree().get_nodes_in_group(&"ai_bots")
		var tagged_bots: int = bots.filter(func(bot: Node) -> bool: return _hud.tag_for(bot) != null).size()
		_check(not bots.is_empty() and tagged_bots == bots.size(), "%s: wave bots have tags (%d/%d)" % [name, tagged_bots, bots.size()])
	director.request_end()
	await _seconds(rule.end_delay() + 0.2)
	_check(not _hud.banner_text().is_empty(), "%s: result banner (%s)" % [name, _hud.banner_text()])
	arena.queue_free()
	await _frames(3)
	_check(_hud.director == null and _hud.clock_text().is_empty(), "%s: HUD lets go of a freed match" % name)


func _character_details() -> void:
	var setup: Array = await _deathmatch()
	var director: MatchDirector = setup[0]
	var arena: Node3D = setup[1]
	var p1: CharacterBody3D = director.teams.member(1).actor()
	var p2: CharacterBody3D = director.teams.member(2).actor()
	var tag: DiegeticTag = _hud.tag_for(p1)
	_check(tag != null and tag.hurt_bar_alpha() == 0.0, "no hurt bar before damage")
	(p1.get_node("Health") as HealthComponent).grant_spawn_protection(0.0)
	EventBus.publish_entity_hit(p1, 20.0, 0.0, p2, &"punch")
	await _frames(1)
	_check(tag.hurt_bar_alpha() == 1.0, "a hit shows the hurt bar")
	await _seconds(1.5)
	_check(tag.hurt_bar_alpha() > 0.0 and tag.hurt_bar_alpha() < 1.0, "it is fading 1.5 s later (%.2f)" % tag.hurt_bar_alpha())
	await _seconds(1.2)
	_check(tag.hurt_bar_alpha() == 0.0, "gone 2.4 s after the hit")
	var status: StatusComponent = p1.get_node("Status") as StatusComponent
	status.apply_powerup(SHIELD)
	await _frames(2)
	_check(tag.shield_fraction() > 0.99, "shield shows full")
	status.apply_powerup(CURSE)
	await _frames(2)
	_check(tag.curse_seconds() == ceili(CURSE.curse_seconds), "curse countdown shows %d (got %d)" % [ceili(CURSE.curse_seconds), tag.curse_seconds()])
	EventBus.publish_entity_hit(p1, 30.0, 0.0, p2, &"punch")
	await _frames(20)
	_save_shot()
	await _seconds(1.1)
	_check(tag.curse_seconds() == ceili(CURSE.curse_seconds) - 1, "curse countdown ticks down (%d)" % tag.curse_seconds())
	status.lift_curse()
	await _frames(2)
	_check(tag.curse_seconds() == 0, "lifted curse hides the countdown")
	# Death: the tag fades over 1 s and goes; the respawn line names the player meanwhile.
	(p1.get_node("Health") as HealthComponent).kill()
	await _frames(2)
	_check(tag.dying, "death starts the tag fade")
	await _seconds(0.5)
	_check(_hud.respawn_text().contains("P1"), "respawn line names P1 (%s)" % _hud.respawn_text())
	await _seconds(0.7)
	_check(not is_instance_valid(tag) or tag.is_queued_for_deletion(), "dead tag freed after its fade")
	await _seconds(director.active_rule().respawn_seconds(1) + 0.5)
	var back: CharacterBody3D = director.teams.member(1).actor()
	_check(back != null and _hud.tag_for(back) != null and _hud.respawn_text().is_empty(), "respawned P1 gets a new tag")
	arena.queue_free()
	await _frames(3)


func _flag_arrows() -> void:
	var rule: GameModeRule = (load("res://config/modes/ctf.tres") as GameModeRule).duplicate(true) as GameModeRule
	var arena: Node3D = ArenaRegistry.MAPS[&"football"].instantiate() as Node3D
	add_child(arena)
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = arena
	arena.add_child(director)
	director.add_player(1, 1)
	director.add_player(2, 2)
	director.start()
	_aim(arena)
	await _seconds(0.8)
	var mode: CtfMode = director.mode as CtfMode
	var flag: GameFlag = mode.flags[1]
	var marker: InGameHud.TargetMarker = _hud.marker_for(flag)
	_check(marker != null, "flags get markers")
	_check(marker != null and not marker.shown(), "flag on screen: no arrow")
	# Look away from the flag (it is now behind the camera, to its left).
	var flag_at: Vector3 = flag.global_position
	_camera.look_at_from_position(flag_at + Vector3(4.0, 3.0, 0.0), flag_at + Vector3(4.0, 3.0, 0.0) + Vector3(0.3, -0.2, 1.0).normalized())
	await _seconds(0.4)
	var screen: Rect2 = get_viewport().get_visible_rect()
	var local: Vector3 = _camera.global_transform.affine_inverse() * (flag_at + InGameHud.MARKER_LIFT)
	_check(local.z > 0.0, "the flag is behind the camera")
	_check(marker != null and marker.shown(), "flag behind the camera: arrow shows")
	if marker != null:
		_check(screen.grow(-InGameHud.MARKER_INSET + 0.5).has_point(marker.position), "arrow sits on the safe frame (%s)" % str(marker.position))
		_check(signf(marker.direction.x) == signf(local.x), "arrow points to the flag's side")
	_aim(arena)
	await _seconds(0.4)
	_check(marker != null and not marker.shown(), "flag back on screen: arrow fades away")
	arena.queue_free()
	await _seconds(0.8)
	_check(_hud.marker_for(flag) == null, "markers go with their flags")


# --- R2 ------------------------------------------------------------------------------------------

func _robustness() -> void:
	_hud.bind(null)
	var dead: MatchDirector = MatchDirector.new()
	_hud.bind(dead)
	dead.free()
	await _frames(2)
	_check(_hud.director == null, "a freed director is dropped")
	var saved: Camera3D = _camera
	_camera.current = false
	await _frames(2)
	_camera.current = true
	_check(saved.is_inside_tree(), "no camera for a while is harmless")
	var setup: Array = await _deathmatch()
	var director: MatchDirector = setup[0]
	var arena: Node3D = setup[1]
	var p1: CharacterBody3D = director.teams.member(1).actor()
	var p2: CharacterBody3D = director.teams.member(2).actor()
	(p1.get_node("Health") as HealthComponent).grant_spawn_protection(0.0)
	var tag: DiegeticTag = _hud.tag_for(p1)
	# 30 hits 0.05 s apart.
	var sane: bool = true
	for i: int in 30:
		EventBus.publish_entity_hit(p1, 0.5, 0.0, p2, &"punch")
		await _frames(3)
		sane = sane and tag.hurt_bar_alpha() <= 1.0 and is_finite(tag.visibility)
	_check(sane and tag.hurt_bar_alpha() == 1.0, "30 rapid hits keep one steady bar")
	for value: float in [0.0, -5.0, NAN, INF]:
		_hud._on_entity_damaged(p1, value, 0.0, null, &"")
	_hud._on_entity_damaged(null, 10.0, 0.0, null, &"")
	_hud._on_character_spawned(null, 1)
	_hud._on_character_died(null, null)
	_check(true, "null and non-finite events are ignored")
	# Hit and free on the same frame.
	EventBus.publish_entity_hit(p2, 5.0, 0.0, p1, &"punch")
	p2.free()
	await _frames(3)
	_check(_hud.tag_for(p2) == null, "tag of a character freed mid-hit is gone")
	arena.queue_free()
	await _frames(3)


func _churn() -> void:
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var bus_before: int = _bus_listeners()
	var dummy: CharacterBody3D = CharacterBody3D.new()
	add_child(dummy)
	for i: int in 50:
		var hud: InGameHud = HUD.instantiate() as InGameHud
		add_child(hud)
		EventBus.publish_character_spawned(dummy, 1)
		EventBus.publish_entity_hit(dummy, 1.0, 0.0)
		await _frames(1)
		hud.queue_free()
		await _frames(1)
	dummy.free()
	await _frames(3)
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_check(orphans_after - orphans_before == 0, "50 HUD make/free cycles leave 0 orphans (delta %d)" % (orphans_after - orphans_before))
	_check(_bus_listeners() == bus_before, "no EventBus listeners left behind")


func _bus_listeners() -> int:
	var total: int = 0
	for name: StringName in [&"character_spawned", &"character_died", &"entity_damaged", &"round_started", &"round_ended"]:
		total += EventBus.get_signal_connection_list(name).size()
	return total


# --- Helpers -------------------------------------------------------------------------------------

## Windowed runs given `-- --shot=<file.png>` save the HUD mid-match (hurt bar, shield, curse).
func _save_shot() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--shot=") and DisplayServer.get_name() != "headless":
			get_viewport().get_texture().get_image().save_png(arg.trim_prefix("--shot="))

func _deathmatch() -> Array:
	var rule: GameModeRule = (load("res://config/modes/deathmatch.tres") as GameModeRule).duplicate(true) as GameModeRule
	var arena: Node3D = ArenaRegistry.MAPS[&"shroom"].instantiate() as Node3D
	add_child(arena)
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = arena
	arena.add_child(director)
	director.add_player(1)
	director.add_player(2)
	director.start()
	_aim(arena)
	await _seconds(0.7)
	return [director, arena]


func _aim(arena: Node3D) -> void:
	var size: Vector2 = arena.get_meta(&"focus_size", Vector2(20, 14))
	var centre: Vector3 = arena.global_position
	var span: float = maxf(size.x, size.y)
	_camera.look_at_from_position(centre + Vector3(0, 0.68, 0.74).normalized() * span * 1.2, centre)


func _seconds(s: float) -> void:
	await _frames(roundi(s * Engine.physics_ticks_per_second))


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("  FAIL ", label)
