extends Node
## T-599 M-GATE perf scene: a real match on M4_ARENA with 8 modelled characters, arena, props, effects and sounds.
## The playtest's help text (play_models, m4_sandbox) is hidden: it belongs to the test tools and alone costs
## about 70 draw calls. The game's HUD (T-704) has to fit in what this scene leaves of the 120.
## System fonts are off for the same reason: one Chinese word loads the whole system font, about 80 MB. The game's
## own menus (T-703) need a small bundled font instead.
## M4_ARENA=crag GODOT_MCP_RUNTIME=0 godot --path . --always-on-top --disable-vsync --max-fps 0
##   --script res://tests/perf_audit.gd -- --profile m1 --scene res://tests/test_m5_gate_perf.tscn


func _ready() -> void:
	(ThemeDB.fallback_font as FontFile).allow_system_fallback = false
	add_child(AudioManager.new())
	var match_scene: Node = (load("res://tests/play_models.tscn") as PackedScene).instantiate()
	add_child(match_scene)
	match_scene.get_node(^"Tuner").free()  # a test tool as well
	for layer: Node in find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false


func _exit_tree() -> void:
	print("T-599 GATE_PERF characters=%d" % find_children("*", "SpazBody", true, false).size())
