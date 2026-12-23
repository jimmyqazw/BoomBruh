extends Node
## T-605 R1: music states, cross-fades, final-15 switch, announcer lines, Epic speed undo (T-698).
## GODOT_MCP_RUNTIME=0 godot --always-on-top --path . res://tests/test_m6_music.tscn
## Run it windowed (see test_m6_audio.gd: the headless Dummy driver keeps finished playbacks).

var _checks: int = 0
var _failures: int = 0
## Stand-in state tracks and announcer lines: the synthesized ones were removed (PO 2026-12-22).
const STAND_IN_DIR: String = "res://tests/fixtures/audio/"
var _music: MusicManager
var _tracks: Array[StringName] = []
var _lines: Array[StringName] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_music = MusicManager.new()
	_music.headless_silent = false
	_music.bgm_dir = STAND_IN_DIR + "bgm/"
	_music.voice_dir = STAND_IN_DIR + "voice/"
	add_child(_music)
	_music.track_changed.connect(func(track: StringName) -> void: _tracks.append(track))
	_music.announced.connect(func(line: StringName) -> void: _lines.append(line))
	await get_tree().process_frame
	_assets()
	_fades()
	_match_flow()
	_epic_and_duck()
	_extremes()
	await _cycles()
	_music.stop()
	await get_tree().process_frame
	print("T-605 MUSIC %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _assets() -> void:
	var ok: bool = true
	var lengths: Array[String] = []
	for track: StringName in MusicManager.TRACKS:
		var wav := load(_music.bgm_dir + track + ".wav") as AudioStreamWAV
		ok = ok and wav != null and wav.loop_mode == AudioStreamWAV.LOOP_FORWARD
		if wav != null:
			lengths.append("%s %.1fs" % [track, wav.get_length()])
	_check(ok, "6 looping state tracks (stand-ins): %s" % ", ".join(lengths))
	var bad: PackedStringArray = []
	for id: StringName in ArenaRegistry._maps():
		var piece := load(MusicManager.BGM_DIR + String(MusicManager.ARENA_TRACKS.get(id, &"none")) + ".ogg") as AudioStreamOggVorbis
		if piece == null or piece.get_length() < 60.0:
			bad.append(id)
	_check(bad.is_empty(), "every arena has its own piece of music (missing: %s)" % ", ".join(bad))
	var danube := load(MusicManager.BGM_DIR + "danube.ogg") as AudioStreamOggVorbis
	_check(danube != null and danube.loop and danube.get_length() >= 60.0, "the Bridgit waltz loads and loops (%.0f s)" % (danube.get_length() if danube != null else 0.0))
	ok = true
	for line: StringName in MusicManager.LINES:
		ok = ok and _music.has_line(line)
	_check(ok, "7 English announcer lines: three, two, one, go, victory, defeat, draw")
	for folder: String in ["bgm", "voice"]:
		var credits: String = FileAccess.get_file_as_string("res://assets/audio/%s/CREDITS.md" % folder)
		var listed: bool = not credits.is_empty()
		for name: String in DirAccess.get_files_at("res://assets/audio/%s/" % folder):
			if name.ends_with(".wav") or name.ends_with(".ogg"):
				listed = listed and credits.contains("`%s`" % name)
		_check(listed, "every %s file is listed in its CREDITS.md" % folder)


func _fades() -> void:
	_check(_music.play_menu() and _music.current_track() == &"menu", "the menu track starts")
	_music.advance(1.0)
	_check(_music.play_track(&"battle") and is_equal_approx(_music.fade_progress(), 0.0), "switching starts a cross-fade")
	_music.advance(_music.fade_seconds * 0.5)
	var playing: int = 0
	for child: Node in _music.get_children():
		if child is AudioStreamPlayer and (child as AudioStreamPlayer).playing and (child as AudioStreamPlayer).stream != null \
				and _music.has_track((child as AudioStreamPlayer).stream.resource_path.get_file().get_basename()):
			playing += 1
	_check(playing == 2 and absf(_music.fade_progress() - 0.5) < 0.01, "halfway through the 0.35 s fade both tracks play")
	_music.advance(_music.fade_seconds)
	playing = 0
	for child: Node in _music.get_children():
		var player := child as AudioStreamPlayer
		if player != null and player.playing and player.stream != null and player.stream.resource_path.contains("/bgm/"):
			playing += 1
	_check(playing == 1 and is_equal_approx(_music.fade_progress(), 1.0), "after the fade only the new track plays")
	_check(_music.play_track(&"battle") and _tracks.count(&"battle") == 1, "asking for the playing track does not restart it")


func _match_flow() -> void:
	_tracks.clear()
	_lines.clear()
	EventBus.publish_round_start(1)
	_check(_music.current_track() == &"battle" and _lines == ([&"go"] as Array[StringName]), "round start: battle track and \"Go!\"")
	for second: int in range(30, -1, -1):
		EventBus.publish_time_remaining(float(second))
		EventBus.publish_time_remaining(float(second))
		_music.advance(0.02)
	_check(_tracks.has(&"final15") and _tracks.count(&"final15") == 1, "15 s left: the final-15 track, switched once")
	_check(_lines.slice(1) == ([&"three", &"two", &"one"] as Array[StringName]), "3, 2, 1 are announced once each (%s)" % str(_lines))
	EventBus.publish_round_end([2] as Array[int])
	_check(_music.current_track() == &"results" and _lines[-1] == &"victory", "round end with a winner: results track and \"Victory!\"")
	EventBus.publish_round_start(2)
	EventBus.publish_round_end([] as Array[int])
	_check(_lines[-1] == &"draw", "no winner in a versus match: \"Draw!\"")
	_check(_music.set_match_track(&"coop", true), "co-op track chosen")
	EventBus.publish_round_start(3)
	var coop: bool = _music.current_track() == &"coop"
	EventBus.publish_round_end([] as Array[int])
	_check(coop and _lines[-1] == &"defeat", "co-op round: coop track, and \"Defeat!\" when the team falls")
	_check(_music.set_match_track(&"epic"), "Epic track chosen")
	EventBus.publish_round_start(4)
	_check(_music.current_track() == &"epic", "Epic round plays the epic track")
	EventBus.publish_time_remaining(0.0)
	_check(_music.current_track() == &"epic", "0 s left (no time limit) never switches to final-15")
	_music.set_match_track(&"battle")
	_check(_music.set_arena(&"bridgit") and _music.has_track(&"danube"), "Bridgit has its own track (the waltz), loaded and looping")
	EventBus.publish_round_start(5)
	_check(_music.current_track() == &"danube", "a Bridgit round plays the waltz instead of battle")
	EventBus.publish_time_remaining(10.0)
	_check(_music.current_track() == &"danube", "the waltz keeps playing through the last 15 s")
	EventBus.publish_round_end([1] as Array[int])
	_check(_music.current_track() == &"results", "round end still plays the results track")
	_check(_music.set_arena(&"shroom") and _music.round_track() == &"mozart_40", "another arena plays its own piece")
	_check(not _music.set_arena(&"nowhere") and _music.round_track() == &"battle", "an arena without a piece keeps the battle track")
	_check(not _music.set_match_track(&"menu") and not _music.set_match_track(&"nope"), "only battle, epic or coop can be match tracks")


func _epic_and_duck() -> void:
	AudioServer.playback_speed_scale = 0.4
	_music.advance(0.02)
	var undone: bool = true
	for child: Node in _music.get_children():
		if child != _music._announcer:
			undone = undone and is_equal_approx((child as AudioStreamPlayer).pitch_scale, 2.5)
	var follows: bool = is_equal_approx(_music._announcer.pitch_scale, 1.0)
	_music.announcer_follows_epic = false
	_music.advance(0.02)
	var kept: bool = is_equal_approx(_music._announcer.pitch_scale, 2.5)
	_music.announcer_follows_epic = true
	AudioServer.playback_speed_scale = 1.0
	_music.advance(0.02)
	_check(undone, "Epic 0.4× global speed is undone for the music (pitch 2.5×), as in the original")
	_check(follows and kept, "the announcer slows with Epic like the original; announcer_follows_epic off keeps it at normal speed")
	_music._announcer.stop()
	_music.advance(1.0)
	var quiet: float = 0.0
	var loud: float = 0.0
	for child: Node in _music.get_children():
		var player := child as AudioStreamPlayer
		if player.playing and player.stream != null and player.stream.resource_path.contains("/bgm/"):
			loud = player.volume_db
	_music.announce(&"go")
	_music.advance(0.02)
	for child: Node in _music.get_children():
		var player := child as AudioStreamPlayer
		if player.playing and player.stream != null and player.stream.resource_path.contains("/bgm/"):
			quiet = player.volume_db
	_check(absf((loud - quiet) - _music.duck_db) < 0.01, "the announcer ducks the music by %.0f dB" % _music.duck_db)


func _extremes() -> void:
	_check(not _music.play_track(&"nope") and not _music.announce(&"nope") and not _music.play_track(&""), "unknown track or line refused")
	var saved: float = _music.fade_seconds
	for value: float in [0.0, -1.0, NAN]:
		_music.fade_seconds = value
		_music.play_track(&"menu" if _music.current_track() != &"menu" else &"results")
		_music.advance(NAN)
		_music.advance(-1.0)
		_music.advance(1000.0)
	_music.fade_seconds = saved
	_check(_music.fade_progress() == 1.0, "fade time 0 / −1 / NaN and steps NaN / −1 / 1000 s: clean cut, no errors")
	EventBus.time_remaining_changed.emit(NAN)
	EventBus.time_remaining_changed.emit(-5.0)
	_music.enabled = false
	_check(not _music.play_track(&"battle") and not _music.announce(&"go"), "music off: nothing starts")
	_music.enabled = true
	for i: int in 30:
		_music.play_track(MusicManager.TRACKS[i % MusicManager.TRACKS.size()])
		_music.advance(0.05)
	var playing: int = 0
	for child: Node in _music.get_children():
		var player := child as AudioStreamPlayer
		playing += 1 if player.playing and player.stream != null and player.stream.resource_path.contains("/bgm/") else 0
	_check(playing <= 2, "30 track switches at 0.05 s: never more than 2 tracks playing")


func _cycles() -> void:
	await get_tree().process_frame
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for i: int in 50:
		var music := MusicManager.new()
		add_child(music)
		music.play_menu()
		music.queue_free()
		await get_tree().process_frame
	await get_tree().process_frame
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - before
	var growth: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - nodes
	_check(orphans == 0 and growth == 0, "50 create/free cycles: orphan growth %d, node growth %d" % [orphans, growth])


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("T-605 PASS: %s" % label)
	else:
		_failures += 1
		print("T-605 FAIL: %s" % label)
