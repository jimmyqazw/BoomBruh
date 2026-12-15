extends SceneTree
## Live: godot --path . --disable-vsync --max-fps 0 --script res://tests/perf_audit.gd
##       -- --profile m1 --scene res://path/to/benchmark.tscn --capture user://perf_samples.json
## Replay: godot --headless --path . --script res://tests/perf_audit.gd
##         -- --profile iphone_xr --samples path/to/perf_samples.json
## Run `godot --headless --path . --import` once on a fresh clone so class_name
## caches exist; otherwise addon autoloads print parse errors.
## frame_ms is the MEAN real elapsed time between engine frames over the capture
## window; median/p99/max are reported as info. Budgets: iPhone XR/XS 20 ms
## (average 50 FPS), M1 4.5 ms. The M1 run needs Mobile rendering with VSync and
## the FPS cap disabled. physics_ms is the mean cost of one physics step, timed by
## PhysicsStepMeter. The render metric
## takes the larger of root viewport GPU time and CPU render plus setup time,
## averaged over the capture window.
## The capture is a JSON array of metric dictionaries. The replay CLI accepts
## --peak-memory-bytes for process peak memory from the same profiled benchmark.
## Live scenes can register Performance monitors named perf_audit/active_particles
## and perf_audit/peak_memory_bytes before sampling. The memory monitor must report
## the process high-water mark in bytes. Without a particle monitor, the tool
## uses the total configured capacity of the scene's tracked particle emitters.

const BUDGET_PATH: String = "res://config/perf_budget.tres"
const PARTICLE_MONITOR: StringName = &"perf_audit/active_particles"
const MEMORY_MONITOR: StringName = &"perf_audit/peak_memory_bytes"
const SHARED_METRICS: Array[String] = [
	"draw_calls", "visible_triangles", "active_bodies", "active_particles", "memory_bytes",
]
const OPTIONS: Array[String] = [
	"--profile", "--scene", "--samples", "--capture", "--seconds", "--peak-memory-bytes",
]
const WARMUP_USEC: int = 2_000_000
const USEC_TO_MSEC: float = 0.001

var _emitters: Array[Node] = []
var _rigid_bodies: Array[RigidBody3D] = []
var _physical_bones: Array[PhysicalBone3D] = []


## Times physics work from the first physics_frame of an engine iteration to the
## process_frame that follows, which spans script physics callbacks and the Jolt
## step. Performance.TIME_PHYSICS_PROCESS is unsuitable for a mean: the engine only
## publishes its per-second maximum. Contact and area callbacks that the engine
## flushes just before the first physics_frame are counted in frame_ms only.
class PhysicsStepMeter extends RefCounted:
	var _tree: SceneTree = null
	var _begin_usec: int = 0
	var _pending_steps: int = 0
	var _total_usec: int = 0
	var _steps: int = 0
	var _max_usec: int = 0

	func start(tree: SceneTree) -> void:
		stop()
		_pending_steps = 0
		_total_usec = 0
		_steps = 0
		_max_usec = 0
		if not is_instance_valid(tree):
			return
		_tree = tree
		_tree.physics_frame.connect(_on_physics_frame)
		_tree.process_frame.connect(_on_process_frame)

	func stop() -> void:
		if is_instance_valid(_tree):
			_tree.physics_frame.disconnect(_on_physics_frame)
			_tree.process_frame.disconnect(_on_process_frame)
		_tree = null

	## Mean milliseconds per physics step, or 0.0 when no step was measured.
	func mean_ms() -> float:
		return float(_total_usec) * USEC_TO_MSEC / float(_steps) if _steps > 0 else 0.0

	## Longest physics time within one engine iteration, for information only.
	func max_ms() -> float:
		return float(_max_usec) * USEC_TO_MSEC

	func _on_physics_frame() -> void:
		if _pending_steps == 0:
			_begin_usec = Time.get_ticks_usec()
		_pending_steps += 1

	func _on_process_frame() -> void:
		if _pending_steps == 0:
			return
		var elapsed: int = Time.get_ticks_usec() - _begin_usec
		_total_usec += elapsed
		_steps += _pending_steps
		_max_usec = maxi(_max_usec, elapsed)
		_pending_steps = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args == PackedStringArray(["--help"]):
		print("Usage: -- --profile m1|iphone_xr (--scene PATH | --samples JSON)")
		print("Live options: --capture JSON --seconds 1..60 (default 5)")
		print("Replay option: --peak-memory-bytes BYTES")
		quit(0)
		return
	var options: Dictionary = _parse_options(args)
	var profile: String = options.get("--profile", "m1")
	var scene_path: String = options.get("--scene", "")
	var sample_path: String = options.get("--samples", "")
	var capture_path: String = options.get("--capture", "")
	var seconds: String = options.get("--seconds", "5")
	var memory: String = options.get("--peak-memory-bytes", "")
	if options.is_empty() or scene_path.is_empty() == sample_path.is_empty():
		_finish(_failure(profile, "Specify exactly one of --scene or --samples."))
		return
	if not sample_path.is_empty() and (options.has("--capture") or options.has("--seconds")):
		_finish(_failure(profile, "--capture and --seconds require a live scene."))
		return
	if not ["m1", "iphone_xr"].has(profile):
		_finish(_failure(profile, "Unknown budget profile."))
		return
	if not seconds.is_valid_int() or seconds.to_int() < 1 or seconds.to_int() > 60:
		_finish(_failure(profile, "--seconds must be an integer between 1 and 60."))
		return
	if options.has("--peak-memory-bytes") and (
		sample_path.is_empty() or not memory.is_valid_int() or memory.to_int() <= 0
	):
		_finish(_failure(profile, "--peak-memory-bytes requires a replay and a positive integer."))
		return
	if not scene_path.is_empty():
		if not ResourceLoader.exists(scene_path, "PackedScene"):
			_finish(_failure(profile, "Benchmark scene is unavailable: " + scene_path))
			return
		if change_scene_to_file(scene_path) != OK:
			_finish(_failure(profile, "Could not load benchmark scene: " + scene_path))
			return
		await scene_changed
		var peaks: Dictionary = await _capture_live(seconds.to_int())
		var report: Dictionary = evaluate_samples([peaks], profile)
		if not capture_path.is_empty():
			var output: FileAccess = FileAccess.open(capture_path, FileAccess.WRITE)
			if output == null or not output.store_string(JSON.stringify([peaks], "\t") + "\n"):
				_finish(_failure(profile, "Could not write capture: " + capture_path))
				return
		report["source"] = "live"
		report["renderer"] = String(RenderingServer.get_current_rendering_method())
		report["particle_source"] = (
			"custom monitor" if Performance.has_custom_monitor(PARTICLE_MONITOR)
			else "tracked emitter capacity"
		)
		_finish(report)
		return
	var input: FileAccess = FileAccess.open(sample_path, FileAccess.READ)
	if input == null:
		_finish(_failure(profile, "Could not read samples: " + sample_path))
		return
	var parser: JSON = JSON.new()
	if parser.parse(input.get_as_text()) != OK:
		_finish(_failure(profile, "Invalid capture JSON at line %d." % parser.get_error_line()))
		return
	_finish(evaluate_samples(parser.data, profile, memory.to_int()))


func _parse_options(args: PackedStringArray) -> Dictionary:
	if args.size() % 2 != 0:
		return {}
	var options: Dictionary = {}
	for index: int in range(0, args.size(), 2):
		var flag: String = args[index]
		var value: String = args[index + 1]
		if not OPTIONS.has(flag) or options.has(flag) or value.is_empty() or value.begins_with("--"):
			return {}
		options[flag] = value
	return options


# Returns the peak and status of every required metric. A supplied process peak
# complements the replay samples when the platform lacks an in-engine monitor.
static func evaluate_samples(samples: Variant, profile: String, peak_memory_bytes: int = 0) -> Dictionary:
	var budget: JSON = load(BUDGET_PATH) as JSON
	if budget == null or not (budget.data is Dictionary):
		return _failure(profile, "Budget resource is missing or invalid.")
	var data: Dictionary = budget.data
	var profiles: Variant = data.get("profiles")
	var shared: Variant = data.get("shared_limits")
	if not (profiles is Dictionary) or not (shared is Dictionary):
		return _failure(profile, "Budget resource is missing its profiles or shared limits.")
	var profile_config: Variant = profiles.get(profile)
	if not (profile_config is Dictionary) or not (profile_config.get("limits") is Dictionary):
		return _failure(profile, "Unknown or invalid budget profile.")
	if not (samples is Array) or samples.is_empty():
		return _failure(profile, "At least one metric sample is required.")
	for sample: Variant in samples:
		if not (sample is Dictionary):
			return _failure(profile, "Each sample must be a metric dictionary.")

	var profile_limits: Dictionary = profile_config["limits"]
	var required: Array[String] = ["frame_ms"]
	if profile == "m1":
		required.append_array(["physics_ms", "render_ms"])
	required.append_array(SHARED_METRICS)
	var report: Dictionary = {
		"status": "PASS",
		"profile": profile,
		"label": profile_config.get("label", profile),
		"samples": samples.size(),
		"metrics": {},
	}
	var info: Dictionary = {}
	for key: String in ["avg_fps", "frames", "frame_ms_median", "frame_ms_p99", "frame_ms_max", "physics_ms_max"]:
		if samples.size() == 1 and samples[0].has(key):
			info[key] = samples[0][key]
	if not info.is_empty():
		report["frame_info"] = info
	for key: String in required:
		var limit: Variant = shared.get(key) if SHARED_METRICS.has(key) else profile_limits.get(key)
		if not _valid_metric(key, limit) or float(limit) <= 0.0:
			return _failure(profile, "Invalid budget for %s." % key)
		var result: Dictionary = _evaluate_metric(samples, key, float(limit), peak_memory_bytes)
		report["metrics"][key] = result
		if result["status"] != "PASS":
			report["status"] = "FAIL"
	return report


static func _evaluate_metric(samples: Array, key: String, limit: float, process_peak: int) -> Dictionary:
	var peak: float = 0.0
	var missing: bool = false
	var invalid: bool = false
	for sample: Dictionary in samples:
		var value: Variant = sample.get(key)
		if value == null:
			missing = true
		elif not _valid_metric(key, value):
			invalid = true
		else:
			peak = maxf(peak, float(value))
	if key == "memory_bytes" and process_peak > 0:
		peak = maxf(peak, float(process_peak))
		missing = false
	if invalid:
		return {"status": "INVALID", "peak": null, "limit": limit}
	if missing:
		return {"status": "MISSING", "peak": null, "limit": limit}
	return {"status": "FAIL" if peak > limit else "PASS", "peak": peak, "limit": limit}


static func _valid_metric(key: String, value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var number: float = float(value)
	if not is_finite(number) or number < 0.0:
		return false
	if key.ends_with("_ms"):
		return number > 0.0
	return floorf(number) == number and (key != "memory_bytes" or number > 0.0)


static func _failure(profile: String, message: String) -> Dictionary:
	return {"status": "FAIL", "profile": profile, "error": message}


func _finish(report: Dictionary) -> void:
	print("PERF_AUDIT ", report["status"], " ", JSON.stringify(report))
	quit(0 if report["status"] == "PASS" else 1)


func _capture_live(seconds: int) -> Dictionary:
	var render_available: bool = DisplayServer.get_name() != "headless" \
		and RenderingServer.get_current_rendering_method() == &"mobile"
	var viewport: RID = root.get_viewport_rid()
	if render_available:
		RenderingServer.viewport_set_measure_render_time(viewport, true)
	node_added.connect(_track_node)
	node_removed.connect(_untrack_node)
	for node_type: String in ["CPUParticles2D", "CPUParticles3D", "GPUParticles2D", "GPUParticles3D"]:
		_emitters.append_array(root.find_children("*", node_type, true, false))
	for node_type: String in ["RigidBody3D", "PhysicalBone3D"]:
		for body: Node in root.find_children("*", node_type, true, false):
			_track_node(body)

	var warmup_end: int = Time.get_ticks_usec() + WARMUP_USEC
	while Time.get_ticks_usec() < warmup_end:
		await process_frame
	var peaks: Dictionary = {}
	var unavailable: Dictionary = {}
	var frame_times: PackedFloat64Array = PackedFloat64Array()
	var render_times: PackedFloat64Array = PackedFloat64Array()
	var physics: PhysicsStepMeter = PhysicsStepMeter.new()
	physics.start(self)
	var previous: int = Time.get_ticks_usec()
	var capture_end: int = previous + seconds * 1_000_000
	while previous < capture_end:
		await process_frame
		var now: int = Time.get_ticks_usec()
		frame_times.append(float(now - previous) * USEC_TO_MSEC)
		var sample: Dictionary = {
			"active_bodies": _active_body_count(),
			"active_particles": _particle_count(),
		}
		if render_available:
			_read_render_metrics(viewport, sample)
			# render_ms is gated on its window mean, like frame_ms.
			var render_ms: Variant = sample.get("render_ms")
			sample.erase("render_ms")
			if render_ms == null:
				unavailable["render_ms"] = true
			else:
				render_times.append(float(render_ms))
		for key: String in sample:
			if not _valid_metric(key, sample[key]):
				unavailable[key] = true
			else:
				peaks[key] = maxf(float(peaks.get(key, 0.0)), float(sample[key]))
		previous = now
	physics.stop()
	if physics.mean_ms() > 0.0:
		peaks["physics_ms"] = physics.mean_ms()
		peaks["physics_ms_max"] = physics.max_ms()
	_add_frame_stats(peaks, frame_times)
	if not render_times.is_empty():
		var render_total: float = 0.0
		for value: float in render_times:
			render_total += value
		peaks["render_ms"] = render_total / float(render_times.size())
	if Performance.has_custom_monitor(MEMORY_MONITOR):
		peaks["memory_bytes"] = Performance.get_custom_monitor(MEMORY_MONITOR)
	for key: String in unavailable:
		peaks[key] = null
	if render_available:
		# A 3D benchmark must have rendered geometry during the capture window.
		for key: String in ["draw_calls", "visible_triangles"]:
			var value: Variant = peaks.get(key)
			if value == null or float(value) <= 0.0:
				peaks[key] = null
		RenderingServer.viewport_set_measure_render_time(viewport, false)
	node_added.disconnect(_track_node)
	node_removed.disconnect(_untrack_node)
	_emitters.clear()
	_rigid_bodies.clear()
	_physical_bones.clear()
	return peaks


# The gated frame_ms is the mean frame time of the capture window, so a single
# OS scheduling hitch cannot fail the audit. Spread fields are informational.
static func _add_frame_stats(peaks: Dictionary, frame_times: PackedFloat64Array) -> void:
	if frame_times.is_empty():
		peaks["frame_ms"] = null
		return
	var total: float = 0.0
	for value: float in frame_times:
		total += value
	var mean: float = total / float(frame_times.size())
	if not is_finite(mean) or mean <= 0.0:
		peaks["frame_ms"] = null
		return
	var sorted: PackedFloat64Array = frame_times.duplicate()
	sorted.sort()
	var last: int = sorted.size() - 1
	peaks["frame_ms"] = mean
	peaks["avg_fps"] = 1000.0 / mean
	peaks["frames"] = sorted.size()
	peaks["frame_ms_median"] = sorted[last / 2]
	peaks["frame_ms_p99"] = sorted[mini(last, int(float(sorted.size()) * 0.99))]
	peaks["frame_ms_max"] = sorted[last]


func _read_render_metrics(viewport: RID, sample: Dictionary) -> void:
	var gpu_ms: float = RenderingServer.viewport_get_measured_render_time_gpu(viewport)
	var cpu_ms: float = RenderingServer.viewport_get_measured_render_time_cpu(viewport) \
		+ RenderingServer.get_frame_setup_time_cpu()
	sample["render_ms"] = null
	if gpu_ms > 0.0 and cpu_ms > 0.0 and is_finite(gpu_ms) and is_finite(cpu_ms):
		sample["render_ms"] = maxf(gpu_ms, cpu_ms)
	sample["draw_calls"] = RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
	)
	sample["visible_triangles"] = RenderingServer.viewport_get_render_info(
		viewport,
		RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
		RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME
	)


func _track_node(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return
	if node is RigidBody3D:
		_rigid_bodies.append(node)
	elif node is PhysicalBone3D:
		_physical_bones.append(node)
	elif node is CPUParticles2D or node is CPUParticles3D or node is GPUParticles2D or node is GPUParticles3D:
		_emitters.append(node)


func _untrack_node(node: Node) -> void:
	if node is RigidBody3D:
		_rigid_bodies.erase(node)
	elif node is PhysicalBone3D:
		_physical_bones.erase(node)
	else:
		_emitters.erase(node)


func _active_body_count() -> int:
	# Jolt 4.8 returns zero for the standard PHYSICS_3D_ACTIVE_OBJECTS monitor.
	var count: int = 0
	for body: RigidBody3D in _rigid_bodies:
		if is_instance_valid(body) and body.is_inside_tree() and not body.freeze and not body.sleeping:
			count += 1
	for bone: PhysicalBone3D in _physical_bones:
		if is_instance_valid(bone) and bone.is_inside_tree() and bone.is_simulating_physics():
			if PhysicsServer3D.body_get_state(bone.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING) == false:
				count += 1
	return count


func _particle_count() -> Variant:
	if Performance.has_custom_monitor(PARTICLE_MONITOR):
		return Performance.get_custom_monitor(PARTICLE_MONITOR)
	var capacity: int = 0
	for emitter: Node in _emitters:
		if is_instance_valid(emitter) and emitter.is_inside_tree():
			capacity += int(emitter.get("amount"))
	return capacity
