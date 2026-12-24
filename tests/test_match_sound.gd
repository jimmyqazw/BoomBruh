extends Node
## T-721: a real match (GameSession) has the sound effects and the music.
## godot [--headless] --path . res://tests/test_match_sound.tscn     Windowed, it also measures what the buses put out.

var _passed: int = 0
var _total: int = 0


func _ready() -> void:
	GameSettings.apply_all()
	await _bridge()
	await _other_maps()
	print("T-721 MATCH SOUND %d/%d checks passed" % [_passed, _total])
	get_tree().quit(0 if _passed == _total else 1)


func _bridge() -> void:
	var session: GameSession = await _start(&"bridgit")
	_check(session.audio != null and session.audio.is_inside_tree() and session.audio.has_sound(&"explosion"), "the match has the sound effects")
	# A Bluetooth headset with its microphone on runs at 16000 Hz; a filter above half of that silences everything.
	_check([8000.0, 16000.0, 24000.0].all(func(rate: float) -> bool: return AudioManager.highest_cutoff(rate) < rate * 0.5)
		and AudioManager.highest_cutoff(44100.0) >= session.audio.near_cutoff, "the sound filter fits every output rate, and is as before at the usual one")
	_check(session.music.current_track() == _piece(&"bridgit"), "the bridge plays its own piece, if it has one (%s)" % session.music.current_track())
	var heard: Array[StringName] = []
	session.audio.played.connect(func(id: StringName, _usec: int) -> void: heard.append(id))
	var actor: SpazBody = session.director().teams.members[1].actor()
	EventBus.publish_explosion(actor.global_position, 2.0)
	EventBus.publish_entity_hit(actor, 30.0, 0.0, null, &"punch")
	var loud: Dictionary = {&"Music": -200.0, &"SFX": -200.0}
	for i: int in 60:
		await get_tree().process_frame
		for bus: StringName in loud:
			loud[bus] = maxf(loud[bus], AudioServer.get_bus_peak_volume_left_db(AudioServer.get_bus_index(bus), 0))
	_check(heard.has(&"explosion"), "an explosion is heard (%s)" % str(heard))
	_check(heard.has(&"punch") or heard.has(&"punch_strong"), "a punch that lands is heard (%s)" % str(heard))
	if DisplayServer.get_name() != "headless":
		_check((loud[&"Music"] > -50.0 or _piece(&"bridgit") == &"") and loud[&"SFX"] > -50.0, "both really sound (peaks %s dB)" % str(loud))
	await _stop(session)


## Every map in the catalog, survival included, starts its round with its own piece, or the fallback without one.
func _other_maps() -> void:
	var session: GameSession = await _start(&"rampage")
	_check(session.music.current_track() == _piece(&"rampage"), "another map plays its own piece (%s)" % session.music.current_track())
	var silent: Array[StringName] = []
	for entry: ArenaEntry in ContentCatalog.arenas():
		session.music.stop()
		session.music.set_arena(entry.arena_id)
		EventBus.publish_round_start(1)
		if session.music.current_track() != _piece(entry.arena_id):
			silent.append(entry.arena_id)
	_check(ContentCatalog.arenas().size() >= 8 and silent.is_empty(), "all %d maps have their music (wrong: %s)" % [ContentCatalog.arenas().size(), str(silent)])
	await _stop(session)


func _piece(arena: StringName) -> StringName:
	return MusicManager.ARENA_TRACKS.get(arena, MusicManager.FALLBACK_TRACK)


func _start(arena: StringName) -> GameSession:
	var setup: GameSetup = GameSetup.new()
	setup.series = GameSetup.TEAMS
	setup.games.assign([{"mode": "res://config/modes/team_deathmatch.tres", "arena": String(arena), "team_mode": true, "rule": {}}])
	setup.length = 3
	setup.bots = 1
	setup.looks = [2, 1] as Array[int]
	setup.bot_sides = [2] as Array[int]
	setup.players = [{"seat": 1, "device": &"", "profile": "", "team": 1}]
	var session: GameSession = GameSession.create(setup)
	add_child(session)
	for i: int in 600:
		if session.director() != null and session.director().state == MatchDirector.State.PLAYING:
			break
		await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	return session


func _stop(session: GameSession) -> void:
	session.leave()
	if is_instance_valid(session):
		session.queue_free()
	await get_tree().create_timer(0.3).timeout


func _check(ok: bool, what: String) -> void:
	_total += 1
	if ok:
		_passed += 1
	else:
		print("T-721 FAIL: ", what)
	if ok:
		print("ok  ", what)
