class_name MusicManager
extends Node
## Music states with cross-fades and the English announcer (T-605, DESIGN_ACTIVE §5.5).
## Six looping tracks (assets/audio/bgm/): menu, battle, epic, coop, final15, results.
## - round_started: the match track (battle, or epic / coop when set_match_track() chose it) and
##   the announcer's "Go!".
## - time_remaining_changed: at 15 s or less the final-15 track; 3, 2, 1 are announced.
## - round_ended: the results track and "Victory!", or "Draw!" / "Defeat!" (co-op) with no winner.
## - play_menu() / play_track() for the menus (M7).
## - set_arena(): an arena with its own track (ARENA_TRACKS, BGM_DIR + track + ".ogg") plays it
##   instead of battle, and keeps it through the last 15 s. Epic and co-op play their own track, or the
##   arena's while theirs has no file.
## Tracks cross-fade over fade_seconds (0.35 s) of real time on two players. The announcer ducks
## the music. Music undoes the global Epic speed (AudioServer.playback_speed_scale) so it keeps
## its tempo and pitch, as in the original (audio_server.cc UpdatePitch skips music). The announcer
## is an ordinary sound there and slows with Epic, unless announcer_follows_epic is off (T-698).

signal track_changed(track: StringName)
signal announced(line: StringName)

const BGM_DIR: String = "res://assets/audio/bgm/"
const VOICE_DIR: String = "res://assets/audio/voice/"
const TRACKS: Array[StringName] = [&"menu", &"battle", &"epic", &"coop", &"final15", &"results"]
const LINES: Array[StringName] = [&"three", &"two", &"one", &"go", &"victory", &"defeat", &"draw"]
const MATCH_TRACKS: Array[StringName] = [&"battle", &"epic", &"coop"]
## Arena → its own match track: lively orchestral pieces (PO 2026-12-24; sources in CREDITS.md).
const ARENA_TRACKS: Dictionary[StringName, StringName] = {
	&"football": &"italian_1a",
	&"shroom": &"italian_1b",
	&"rampage": &"italian_4",
	&"lake": &"scottish_2",
	&"hockey": &"magic_flute_a",
	&"bridgit": &"magic_flute_b",
	&"crag": &"hungarian_1",
	&"rail": &"lark_4",
}
## Played in a match whose own track has no file; &"" plays nothing.
const FALLBACK_TRACK: StringName = &""
const SILENT_DB: float = -60.0
const MIN_SPEED: float = 0.25

## Where the state tracks and announcer lines are read from (tests point these at stand-ins).
@export var bgm_dir: String = BGM_DIR
@export var voice_dir: String = VOICE_DIR
## Arena → track in use (tests put stand-ins here).
var arena_tracks: Dictionary[StringName, StringName] = ARENA_TRACKS
@export_range(0.0, 5.0) var fade_seconds: float = 0.35
@export_range(-60.0, 12.0) var music_db: float = -10.0
@export_range(-60.0, 12.0) var announcer_db: float = 0.0
@export_range(0.0, 30.0) var duck_db: float = 6.0
## Seconds left at which the final-15 track starts.
@export_range(0.0, 120.0) var final_seconds: float = 15.0
## Seconds left that are spoken (3, 2, 1).
@export_range(0, 3) var spoken_countdown: int = 3
@export var enabled: bool = true
## Same as AudioManager.headless_silent: no players started under the headless Dummy driver.
@export var headless_silent: bool = true
## Like the original, the announcer slows to the Epic 0.4× pitch. Off: it keeps normal speed.
@export var announcer_follows_epic: bool = true

var _streams: Dictionary[StringName, AudioStream] = {}
var _voices: Dictionary[StringName, AudioStream] = {}
var _players: Array[AudioStreamPlayer] = []
var _active: int = 0
var _fade_left: float = 0.0
var _track: StringName = &""
var _match_track: StringName = &"battle"
var _coop: bool = false
var _arena_track: StringName = &""
var _in_match: bool = false
var _last_second: int = -1
var _announcer: AudioStreamPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var bus: StringName = &"Music" if AudioServer.get_bus_index(&"Music") >= 0 else &"Master"
	for track: StringName in TRACKS:
		var stream := _load(bgm_dir + track + ".wav")
		if stream != null:
			var wav := stream as AudioStreamWAV
			if wav != null:
				wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
				wav.loop_begin = 0
				wav.loop_end = int(round(wav.get_length() * wav.mix_rate))
			_streams[track] = stream
	for track: StringName in arena_tracks.values():
		var ogg := _load(BGM_DIR + track + ".ogg") as AudioStreamOggVorbis
		if ogg != null:
			ogg.loop = true
			_streams[track] = ogg
	for line: StringName in LINES:
		var voice := _load(voice_dir + line + ".wav")
		if voice != null:
			_voices[line] = voice
	for i: int in 2:
		var player := AudioStreamPlayer.new()
		player.bus = bus
		player.volume_db = SILENT_DB
		add_child(player)
		_players.append(player)
	_announcer = AudioStreamPlayer.new()
	_announcer.bus = &"Master"
	_announcer.volume_db = announcer_db
	add_child(_announcer)


func _enter_tree() -> void:
	for pair: Array in _bindings():
		var event: Signal = pair[0]
		if not event.is_connected(pair[1]):
			event.connect(pair[1])


func _exit_tree() -> void:
	stop()
	for pair: Array in _bindings():
		var event: Signal = pair[0]
		if event.is_connected(pair[1]):
			event.disconnect(pair[1])


func _bindings() -> Array:
	return [[EventBus.round_started, _on_round_started], [EventBus.round_ended, _on_round_ended],
		[EventBus.time_remaining_changed, _on_time]]


func current_track() -> StringName:
	return _track


func has_track(track: StringName) -> bool:
	return _streams.has(track)


func has_line(line: StringName) -> bool:
	return _voices.has(line)


## Which track the next round plays: battle, epic or coop. `coop` makes a winner-less end "Defeat!".
func set_match_track(track: StringName, coop: bool = false) -> bool:
	if track not in MATCH_TRACKS:
		return false
	_match_track = track
	_coop = coop
	return true


## The arena being played: one listed in ARENA_TRACKS plays its own track instead of battle.
## Returns whether it has one. Safe to call before the node is ready.
func set_arena(id: StringName) -> bool:
	_arena_track = arena_tracks.get(id, &"")
	return _arena_track != &""


## The track the next round starts with.
func round_track() -> StringName:
	var own: bool = _match_track != &"battle" and (_streams.has(_match_track) or not is_node_ready())
	if not own and _arena_track != &"" and (_streams.has(_arena_track) or not is_node_ready()):
		return _arena_track
	if not _streams.has(_match_track) and _streams.has(FALLBACK_TRACK):
		return FALLBACK_TRACK
	return _match_track


func play_menu() -> bool:
	_in_match = false
	return play_track(&"menu")


## Cross-fades to `track`. Asking for the track already playing does nothing.
func play_track(track: StringName) -> bool:
	if not enabled or not _streams.has(track):
		return false
	if track == _track:
		return true
	var incoming: AudioStreamPlayer = _players[1 - _active]
	incoming.stream = _streams[track]
	incoming.volume_db = SILENT_DB
	if _audible():
		incoming.play()
	_active = 1 - _active
	_track = track
	_fade_left = maxf(fade_seconds, 0.0) if is_finite(fade_seconds) else 0.0
	if _fade_left <= 0.0:
		_apply_fade(1.0)
	track_changed.emit(track)
	return true


func stop() -> void:
	for player: AudioStreamPlayer in _players:
		player.stop()
		player.volume_db = SILENT_DB
	if _announcer != null:
		_announcer.stop()
	_track = &""
	_fade_left = 0.0
	_in_match = false


## Speaks one announcer line now. Returns false for an unknown line.
func announce(line: StringName) -> bool:
	if not enabled or not _voices.has(line) or _announcer == null:
		return false
	_announcer.stream = _voices[line]
	if _audible():
		_announcer.play()
	announced.emit(line)
	return true


## Weight 0..1 of the incoming track (1 when no fade is running).
func fade_progress() -> float:
	var total: float = maxf(fade_seconds, 0.0) if is_finite(fade_seconds) else 0.0
	return 1.0 if total <= 0.0 else clampf(1.0 - _fade_left / total, 0.0, 1.0)


func _process(delta: float) -> void:
	var speed: float = maxf(Engine.time_scale, 0.01)
	var dt: float = clampf(delta / speed, 0.0, 1.0) if is_finite(delta) else 0.0
	advance(dt)


## One step of `real_seconds` (public for tests).
func advance(real_seconds: float) -> void:
	var dt: float = clampf(real_seconds, 0.0, 1.0) if is_finite(real_seconds) else 0.0
	if _fade_left > 0.0:
		_fade_left = maxf(0.0, _fade_left - dt)
		_apply_fade(fade_progress())
		if _fade_left <= 0.0:
			_players[1 - _active].stop()
	else:
		_apply_fade(1.0)
	var undo: float = clampf(1.0 / maxf(AudioServer.playback_speed_scale, 0.01), MIN_SPEED, 4.0)
	for player: AudioStreamPlayer in _players:
		player.pitch_scale = undo
	if _announcer != null:
		_announcer.pitch_scale = 1.0 if announcer_follows_epic else undo


func _apply_fade(weight: float) -> void:
	var duck: float = duck_db if _announcer != null and _announcer.playing else 0.0
	var incoming: AudioStreamPlayer = _players[_active]
	var outgoing: AudioStreamPlayer = _players[1 - _active]
	incoming.volume_db = _mix_db(weight) - duck
	outgoing.volume_db = _mix_db(1.0 - weight) - duck if outgoing.playing else SILENT_DB


## Equal-power fade: weight 0..1 to dB around music_db.
func _mix_db(weight: float) -> float:
	var gain: float = sin(clampf(weight, 0.0, 1.0) * PI * 0.5)
	return maxf(SILENT_DB, music_db + linear_to_db(maxf(gain, 0.001)))


func _audible() -> bool:
	return not (headless_silent and DisplayServer.get_name() == "headless")


func _load(path: String) -> AudioStream:
	return load(path) as AudioStream if ResourceLoader.exists(path) else null


func _on_round_started(_round: int) -> void:
	_in_match = true
	_last_second = -1
	play_track(round_track())
	announce(&"go")


func _on_time(seconds: float) -> void:
	if not _in_match or not is_finite(seconds):
		return
	var whole: int = ceili(seconds)
	if whole == _last_second:
		return
	var falling: bool = _last_second < 0 or whole < _last_second
	_last_second = whole
	if seconds > 0.0 and seconds <= final_seconds and not (_arena_track != &"" and _track == _arena_track):
		play_track(&"final15")
	if falling and whole >= 1 and whole <= spoken_countdown:
		announce([&"one", &"two", &"three"][whole - 1])


func _on_round_ended(winners: Array[int]) -> void:
	_in_match = false
	play_track(&"results")
	if not winners.is_empty():
		announce(&"victory")
	else:
		announce(&"defeat" if _coop else &"draw")
