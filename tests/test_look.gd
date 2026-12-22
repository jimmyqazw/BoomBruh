extends Node3D
## Arena look pass: the original maps' vignette, sky/ground ambient, soft shadows and glow from each
## ArenaLook, and the LensEffects far blur that follows the camera's focus (off at low quality).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_look.tscn

const SHROOM: PackedScene = preload("res://scenes/arenas/arena_shroom.tscn")
const ARENAS: Array[StringName] = [&"shroom", &"rampage", &"football", &"bridgit", &"lake", &"hockey", &"crag"]

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_looks()
	await _lens()
	await _cycles()
	print("LOOK %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _looks() -> void:
	var ok: bool = true
	for id: StringName in ARENAS:
		var look: ArenaLook = ArenaLook.of(id)
		ok = ok and look != null and look.is_valid() and _sum(look.vignette_outer) < _sum(look.vignette_inner) \
			and _sum(look.vignette_inner) <= 3.0 and _sum(look.sky_light) > _sum(look.ground_light)
	_check(ok, "every arena darkens its corners (original vignette) and is lit brighter from the sky than the ground")
	var look: ArenaLook = ArenaLook.of(&"rampage")
	var environment := Environment.new()
	var sun := DirectionalLight3D.new()
	var lens := LensEffects.new()
	add_child(sun)
	add_child(lens)
	look.apply(environment, sun, lens)
	_check(environment.ambient_light_source == Environment.AMBIENT_SOURCE_SKY and environment.sky != null
		and environment.background_mode == Environment.BG_COLOR, "ambient comes from a sky/ground gradient, the background stays flat")
	_check(environment.glow_enabled and sun.shadow_blur > 0.0, "bright things glow and the sun's shadows are soft")
	_check(lens.inner.is_equal_approx(look.vignette_inner) and lens.outer.is_equal_approx(look.vignette_outer),
		"the lens takes the arena's vignette")
	var broken: ArenaLook = look.duplicate() as ArenaLook
	broken.glow = NAN
	_check(not broken.is_valid(), "a NaN glow makes the look invalid")
	lens.set_vignette(Color(NAN, 0, 0), Color(INF, 0, 0))
	_check(lens.inner == Color.WHITE and lens.outer == Color.WHITE, "a broken vignette falls back to none")
	sun.free()
	lens.free()


func _lens() -> void:
	var arena: Node3D = SHROOM.instantiate() as Node3D
	add_child(arena)
	var camera := GroupCamera.new()
	camera.arena = arena
	camera.auto_arena = false
	add_child(camera)
	camera.make_current()
	var marker := Node3D.new()
	add_child(marker)
	marker.global_position = arena.global_position + Vector3(0, 2.3, 0)
	camera.add_target(marker)
	camera.snap()
	var lens := LensEffects.new()
	add_child(lens)
	var saved: ModelQuality.Level = ModelQuality.level
	ModelQuality.level = ModelQuality.Level.HIGH
	for i: int in 90:
		await get_tree().process_frame
	var want: float = camera.global_position.distance_to(camera.current_focus())
	_check(camera.attributes != null and lens.blurring(), "at high quality the far background blurs")
	_check(absf(lens.focus_distance() - want) < 1.0,
		"the sharp distance follows the camera focus (%.1f m, focus %.1f m)" % [lens.focus_distance(), want])
	var far: float = (camera.attributes as CameraAttributesPractical).dof_blur_far_distance
	_check(far > want and far < want + 20.0, "blur starts just behind the focus (%.1f m)" % far)
	ModelQuality.level = ModelQuality.Level.LOW
	await get_tree().process_frame
	_check(not lens.blurring(), "low quality turns the blur off")
	ModelQuality.level = saved
	lens.queue_free()
	await get_tree().process_frame
	_check(camera.attributes == null, "a removed lens gives the camera back its own settings")
	marker.queue_free()
	camera.queue_free()
	arena.queue_free()
	await get_tree().process_frame


func _cycles() -> void:
	await get_tree().process_frame
	var orphans: float = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var nodes: float = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	for i: int in 20:
		var lens := LensEffects.new()
		add_child(lens)
		await get_tree().process_frame
		lens.queue_free()
		await get_tree().process_frame
	_check(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == orphans
		and Performance.get_monitor(Performance.OBJECT_NODE_COUNT) == nodes, "20 lens create/free cycles leave nothing behind")


func _sum(color: Color) -> float:
	return color.r + color.g + color.b


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("LOOK %s: %s" % ["PASS" if ok else "FAIL", label])
