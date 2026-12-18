extends Node
## T-699 M-GATE perf scene: everything M6 at once on the M4 sandbox (2 seats + 6 bots brawling):
## GroupCamera, JuiceDirector, VfxPool (test_m6_vfx_perf.tscn) plus AudioManager and the battle
## music. M6_FLOOD=<n> adds n blasts per second, M6_EPIC=1 runs it all in Epic slow motion.
## M6_FLOOD=20 M6_EPIC=1 M4_ARENA=shroom GODOT_MCP_RUNTIME=0 godot --path . --always-on-top
##   --disable-vsync --max-fps 0 --script res://tests/perf_audit.gd -- --profile m1
##   --scene res://tests/test_m6_gate_perf.tscn

const STACK: PackedScene = preload("res://tests/test_m6_vfx_perf.tscn")

var audio: AudioManager
var music: MusicManager
var _plays: int = 0
var _peak_voices: int = 0


func _ready() -> void:
	audio = AudioManager.new()
	add_child(audio)
	music = MusicManager.new()
	add_child(music)
	audio.played.connect(func(_id: StringName, _usec: int) -> void: _plays += 1)
	add_child(STACK.instantiate())
	music.play_track(&"epic" if OS.get_environment("M6_EPIC") == "1" else &"battle")


func _process(_delta: float) -> void:
	_peak_voices = maxi(_peak_voices, audio.voices_playing())


func _exit_tree() -> void:
	print("T-699 GATE_PERF sounds=%d peak_voices=%d dropped=%d music=%s" % [_plays, _peak_voices, audio.dropped(), music.current_track()])
