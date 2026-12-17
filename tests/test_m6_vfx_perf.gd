extends Node
## T-603 perf scene: the T-602 juice perf scene (M4 sandbox, GroupCamera, JuiceDirector) plus a
## VfxPool. M6_FLOOD=<n> adds n extra blasts per second at random spots in the focus box.
## M4_ARENA=shroom GODOT_MCP_RUNTIME=0 godot --path . --disable-vsync --max-fps 0
##   --script res://tests/perf_audit.gd -- --profile m1 --scene res://tests/test_m6_vfx_perf.tscn

const STACK: PackedScene = preload("res://tests/test_m6_juice_perf.tscn")

var pool: VfxPool
var _flood: float = 0.0
var _due: float = 0.0
var _peak: int = 0
var _blasts: int = 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	pool = VfxPool.new()
	add_child(pool)
	add_child(STACK.instantiate())
	_rng.seed = 11
	var flood: String = OS.get_environment("M6_FLOOD")
	_flood = clampf(flood.to_float(), 0.0, 120.0) if flood.is_valid_float() else 0.0
	EventBus.explosion_occurred.connect(func(_at: Vector3, _radius: float) -> void: _blasts += 1)


func _process(delta: float) -> void:
	_peak = maxi(_peak, pool.active_particles())
	if _flood <= 0.0:
		return
	_due += delta * _flood
	while _due >= 1.0:
		_due -= 1.0
		EventBus.publish_explosion(Vector3(_rng.randf_range(-8, 8), 2.0, _rng.randf_range(-6, 6)), 2.0)


func _exit_tree() -> void:
	print("T-603 VFX_PERF blasts=%d peak_particles=%d" % [_blasts, _peak])
