extends Node
## T-602 R3 perf scene: the M4 sandbox (2 seats + 6 bots brawling) with GroupCamera and
## JuiceDirector live, so every hit holds Visuals and every blast shakes the camera.
## M6_EPIC=1 runs the match in Epic slow motion.
## M4_ARENA=shroom GODOT_MCP_RUNTIME=0 godot --path . --disable-vsync --max-fps 0
##   --script res://tests/perf_audit.gd -- --profile m1 --scene res://tests/test_m6_juice_perf.tscn

const SANDBOX: PackedScene = preload("res://tests/m4_sandbox.tscn")

var camera: GroupCamera
var juice: JuiceDirector
var _holds: int = 0
var _peak_shake: float = 0.0
var _most_targets: int = 0


func _ready() -> void:
	camera = GroupCamera.new()
	add_child(camera)
	juice = JuiceDirector.new()
	juice.camera = camera
	add_child(juice)
	juice.hitstop_started.connect(func(_entity: Node3D, _seconds: float) -> void: _holds += 1)
	var sandbox := SANDBOX.instantiate() as ArenaRegistry
	sandbox.arena_changed.connect(_on_arena)
	add_child(sandbox)
	if OS.get_environment("M6_EPIC") == "1":
		juice.set_epic(true)


func _on_arena(_id: StringName, map: Node3D) -> void:
	camera.arena = map
	camera.current = true
	camera.snap()


func _process(_delta: float) -> void:
	_peak_shake = maxf(_peak_shake, juice.shake_amount())
	_most_targets = maxi(_most_targets, camera.live_targets().size())


func _exit_tree() -> void:
	print("T-602 JUICE_PERF holds=%d peak_shake=%.3f m most_framed=%d" % [_holds, _peak_shake, _most_targets])
