extends Node3D
## PO feel lab (docs/parity/PLAN.md §12.2).
##
## Run: godot --path . res://tests/parity/feel_lab.tscn
## Keys: 1-5 station, R restart, F1/F2/F3 parameter set, B detonate (blast station), Esc release mouse.
## Player 1 controls (WASD/arrows per Input Map, run, jump, punch, grab, bomb) drive the test character.
## Self-test: godot --headless --path . res://tests/parity/feel_lab.tscn -- --selftest

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const BASE_FEEL: FeelConfig = preload("res://config/feel_config.tres")
const BASE_WEAPON: WeaponResource = preload("res://config/weapon_resource.tres")
const BASE_CHARACTER: CharacterConfig = preload("res://config/character_config.tres")
const PRESETS_PATH: String = "res://tests/parity/feel_presets.json"
const CANDIDATE_PATH: String = "res://tests/parity/feel_candidate.json"
const SET_NAMES: Array[String] = ["F1 最接近原版", "F2 目前專案", "F3 PO 調整中"]
const STATIONS: Array[String] = ["1 跑道", "2 跳台", "3 投擲靶", "4 爆炸假人", "5 出拳假人"]
const STATION_ORIGINS: Array[Vector3] = [
	Vector3(-14.0, 0.0, -20.0), Vector3(0.0, 0.0, -20.0), Vector3(-14.0, 0.0, 0.0),
	Vector3(0.0, 0.0, 0.0), Vector3(14.0, 0.0, 0.0),
]
const BLAST_FRACTIONS: Array[float] = [0.10, 0.25, 0.50, 0.75, 0.95]

## Every slider: id, plain label, owner (feel / weapon / character / world), property, min, max, step,
## and the stations where it is shown (PLAN §12.1: only the 2-4 relevant sliders per station).
const PARAMS: Array[Dictionary] = [
	{"id": "run_acceleration", "label": "起步快慢", "owner": "feel", "min": 1.0, "max": 60.0, "step": 0.5, "st": [0]},
	{"id": "run_speed", "label": "跑多快", "owner": "feel", "min": 2.0, "max": 12.0, "step": 0.1, "st": [0]},
	{"id": "brake_acceleration", "label": "放手停多快（越大滑越短）", "owner": "feel", "min": 1.0, "max": 60.0, "step": 0.5, "st": [0]},
	{"id": "turn_damping", "label": "轉向靈活", "owner": "feel", "min": 1.0, "max": 30.0, "step": 0.5, "st": [0]},
	{"id": "gravity", "label": "下墜快慢（重力）", "owner": "world", "min": 5.0, "max": 40.0, "step": 0.5, "st": [1, 2]},
	{"id": "jump_height", "label": "跳多高", "owner": "feel", "min": 0.1, "max": 1.5, "step": 0.01, "st": [1]},
	{"id": "air_control_ratio", "label": "空中改向", "owner": "feel", "min": 0.0, "max": 1.0, "step": 0.01, "st": [1]},
	{"id": "throw_speed", "label": "丟多遠", "owner": "feel", "min": 1.0, "max": 20.0, "step": 0.1, "st": [2]},
	{"id": "bomb_throw_elevation", "label": "丟多高（仰角）", "owner": "feel", "min": 0.0, "max": 85.0, "step": 1.0, "st": [2]},
	{"id": "throw_velocity_inherit_ratio", "label": "甩彈帶速度", "owner": "feel", "min": 0.0, "max": 2.0, "step": 0.05, "st": [2]},
	{"id": "explosion_impulse", "label": "炸飛多遠", "owner": "weapon", "min": 0.0, "max": 60.0, "step": 0.5, "st": [3]},
	{"id": "upward_lift", "label": "炸飛多高", "owner": "weapon", "min": 0.0, "max": 1.0, "step": 0.01, "st": [3]},
	{"id": "damage", "label": "炸彈傷害", "owner": "weapon", "min": 0.0, "max": 200.0, "step": 1.0, "st": [3]},
	{"id": "stun_amount", "label": "炸彈擊倒力", "owner": "weapon", "min": 0.0, "max": 600.0, "step": 5.0, "st": [3]},
	{"id": "ragdoll_recovery_seconds", "label": "倒地多久", "owner": "character", "min": 0.1, "max": 4.0, "step": 0.05, "st": [3, 4]},
	{"id": "punch_run_impulse", "label": "拳頭力道", "owner": "feel", "min": 0.0, "max": 40.0, "step": 0.5, "st": [4]},
	{"id": "punch_run_stun", "label": "重拳擊倒力", "owner": "feel", "min": 0.0, "max": 300.0, "step": 5.0, "st": [4]},
	{"id": "punch_damage", "label": "出拳傷害", "owner": "feel", "min": 0.0, "max": 100.0, "step": 1.0, "st": [4]},
]

var _sets: Array[Dictionary] = [{}, {}, {}]
var _current_set: int = 1
var _station: int = 0
var _blind: bool = false
var _blind_order: Array[int] = [0, 1, 2]
var _feel: FeelConfig
var _weapon: WeaponResource
var _character: CharacterConfig
var _world: Node3D
var _player: CharacterBody3D
var _ui_rows: Dictionary = {}
var _panel: VBoxContainer
var _status: Label
var _camera: Camera3D
var _selftest_failures: int = 0


func _ready() -> void:
	_sets[1] = _values_from_config()
	_sets[0] = _sets[1].duplicate()
	_sets[0].merge(_load_presets().get("original", {}), true)
	_sets[2] = _sets[1].duplicate()
	_build_scene()
	_build_ui()
	_apply_set(1)
	if OS.get_cmdline_user_args().has("--selftest"):
		_selftest.call_deferred()


# ------------------------------------------------------------------- params
func _values_from_config() -> Dictionary:
	var values: Dictionary = {}
	for param: Dictionary in PARAMS:
		values[param.id] = _read_base(param)
	return values


func _read_base(param: Dictionary) -> float:
	match String(param.owner):
		"feel":
			return float(BASE_FEEL.get(param.id))
		"weapon":
			return float(BASE_WEAPON.get(param.id))
		"character":
			return float(BASE_CHARACTER.get(param.id))
		"world":
			return float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	return 0.0


func _load_presets() -> Dictionary:
	if not FileAccess.file_exists(PRESETS_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PRESETS_PATH))
	return parsed if parsed is Dictionary else {}


func _apply_set(index: int) -> void:
	_current_set = clampi(index, 0, 2)
	var values: Dictionary = _sets[_current_set]
	_feel = BASE_FEEL.duplicate() as FeelConfig
	_weapon = BASE_WEAPON.duplicate() as WeaponResource
	_character = BASE_CHARACTER.duplicate() as CharacterConfig
	for param: Dictionary in PARAMS:
		_write(param, float(values.get(param.id, _read_base(param))))
	_restart_station()
	_refresh_ui()


func _write(param: Dictionary, value: float) -> void:
	if not is_finite(value):
		return
	value = clampf(value, float(param.min), float(param.max))
	match String(param.owner):
		"feel":
			_feel.set(param.id, value)
		"weapon":
			_weapon.set(param.id, value)
		"character":
			_character.set(param.id, value)
		"world":
			if is_inside_tree():
				PhysicsServer3D.area_set_param(get_world_3d().space, PhysicsServer3D.AREA_PARAM_GRAVITY, value)


func set_param(id: String, value: float) -> void:
	## Slider entry point: edits the PO set (F3) and the live game objects.
	for param: Dictionary in PARAMS:
		if param.id == id and is_finite(value):
			value = clampf(value, float(param.min), float(param.max))
			_sets[2][id] = value
			if _current_set != 2:
				_apply_set(2)
			else:
				_write(param, value)
			_refresh_ui()
			return


# -------------------------------------------------------------------- scene
func _build_scene() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(80.0, 1.0, 80.0)
	shape.shape = box
	floor_body.add_child(shape)
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var plane: BoxMesh = BoxMesh.new()
	plane.size = box.size
	mesh.mesh = plane
	floor_body.add_child(mesh)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	add_child(floor_body)
	for i: int in range(STATION_ORIGINS.size()):
		_station_props(i, STATION_ORIGINS[i])
	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55.0, 30.0, 0.0)
	add_child(light)
	var env: WorldEnvironment = WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.62, 0.72)
	env.environment.ambient_light_color = Color(0.7, 0.7, 0.75)
	add_child(env)
	_camera = Camera3D.new()
	add_child(_camera)
	_world = Node3D.new()
	add_child(_world)


func _station_props(index: int, origin: Vector3) -> void:
	var marks: Array[float] = []
	match index:
		0:
			for m: int in range(0, 13):
				marks.append(float(m))
		2:
			marks = [2.0, 4.0, 6.0, 8.0, 10.0]
		1:
			# Height poles every 0.25 m next to the jump spot.
			for h: int in range(1, 7):
				var pole: MeshInstance3D = MeshInstance3D.new()
				var bar: BoxMesh = BoxMesh.new()
				bar.size = Vector3(0.4, 0.02, 0.02)
				pole.mesh = bar
				pole.position = origin + Vector3(1.0, 0.25 * h, 0.0)
				add_child(pole)
	for m: float in marks:
		var line: MeshInstance3D = MeshInstance3D.new()
		var bar_mesh: BoxMesh = BoxMesh.new()
		bar_mesh.size = Vector3(0.04, 0.02, 3.0)
		line.mesh = bar_mesh
		line.position = origin + Vector3(m, 0.01, 0.0)
		add_child(line)
		var label: Label3D = Label3D.new()
		label.text = "%s m" % str(m)
		label.position = origin + Vector3(m, 0.05, 1.8)
		label.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		add_child(label)


func _restart_station() -> void:
	if not is_inside_tree():
		return
	for child: Node in _world.get_children():
		child.queue_free()
	_write({"owner": "world", "min": 0.0, "max": 1000.0}, float(_sets[_current_set].get("gravity", 9.8)))
	var origin: Vector3 = STATION_ORIGINS[_station]
	_player = _spawn(origin, 1, 1.0)
	match _station:
		3:
			for f: float in BLAST_FRACTIONS:
				var dummy: CharacterBody3D = _spawn(origin + Vector3(f * _weapon.explosion_radius, 0.0, -3.0 + f * 6.0), 2, -1.0)
				dummy.set_meta(&"blast_fraction", f)
		4:
			_spawn(origin + Vector3(4.0, 0.0, 0.0), 2, -1.0)
	_camera.global_position = origin + Vector3(3.0, 9.0, 9.0)
	_camera.look_at(origin + Vector3(3.0, 0.0, 0.0))


func _spawn(at: Vector3, slot: int, facing_x: float) -> CharacterBody3D:
	var actor: CharacterBody3D = PLAYER.instantiate() as CharacterBody3D
	var movement: MovementComponent = actor.get_node("Movement") as MovementComponent
	movement.player_slot = slot
	movement.feel_config = _feel
	(actor.get_node("Health") as HealthComponent).character_config = _character
	actor.position = at + Vector3(0.0, _character.height * 0.5 + 0.02, 0.0)
	actor.rotation.y = -PI * 0.5 if facing_x >= 0.0 else PI * 0.5
	_world.add_child(actor)
	var carry: CarryComponent = actor.get_node("Carry") as CarryComponent
	carry.held_changed.connect(_on_held_changed)
	return actor


func _on_held_changed(body: RigidBody3D) -> void:
	if body is BombBase and is_instance_valid(body):
		(body as BombBase).weapon = _weapon


func detonate_blast() -> void:
	if _station != 3:
		return
	var bomb: BombBase = BOMB.instantiate() as BombBase
	bomb.weapon = _weapon
	bomb.position = STATION_ORIGINS[3] + Vector3(0.0, 0.3, 0.0)
	_world.add_child(bomb)
	# Dummies stand at 10-95% of the radius along +x from this point.
	for child: Node in _world.get_children():
		if child.has_meta(&"blast_fraction"):
			var dummy: Node3D = child
			var f: float = float(child.get_meta(&"blast_fraction"))
			dummy.global_position = STATION_ORIGINS[3] + Vector3(f * _weapon.explosion_radius, dummy.global_position.y, 0.0)
	bomb.request_explosion()


# ----------------------------------------------------------------------- UI
func _build_ui() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var box: PanelContainer = PanelContainer.new()
	box.position = Vector2(12.0, 12.0)
	layer.add_child(box)
	_panel = VBoxContainer.new()
	_panel.custom_minimum_size = Vector2(420.0, 0.0)
	box.add_child(_panel)
	_status = Label.new()
	_panel.add_child(_status)
	for param: Dictionary in PARAMS:
		var row: VBoxContainer = VBoxContainer.new()
		var label: Label = Label.new()
		var slider: HSlider = HSlider.new()
		slider.min_value = float(param.min)
		slider.max_value = float(param.max)
		slider.step = float(param.step)
		slider.custom_minimum_size = Vector2(400.0, 18.0)
		slider.focus_mode = Control.FOCUS_NONE
		slider.value_changed.connect(func(v: float) -> void: set_param(String(param.id), v))
		row.add_child(label)
		row.add_child(slider)
		_panel.add_child(row)
		_ui_rows[param.id] = [row, label, slider]
	var buttons: HBoxContainer = HBoxContainer.new()
	for spec: Array in [["還原", _reset_po_set], ["存成候選", save_candidate], ["盲測", start_blind_test]]:
		var button: Button = Button.new()
		button.text = spec[0]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(spec[1])
		buttons.add_child(button)
	_panel.add_child(buttons)
	var pick: HBoxContainer = HBoxContainer.new()
	pick.name = "BlindPick"
	for i: int in range(3):
		var choice: Button = Button.new()
		choice.text = "選 %s" % ["A", "B", "C"][i]
		choice.focus_mode = Control.FOCUS_NONE
		choice.pressed.connect(func() -> void: pick_blind(i))
		pick.add_child(choice)
	pick.visible = false
	_panel.add_child(pick)


func _refresh_ui() -> void:
	if _status == null:
		return
	var set_label: String = SET_NAMES[_current_set]
	if _blind:
		set_label = "盲測組 %s" % ["A", "B", "C"][_blind_order.find(_current_set)]
	_status.text = "%s ｜ %s\n數字鍵切換測試站、R 重來、F1/F2/F3 切換參數組%s" % [
		STATIONS[_station], set_label, "、B 引爆" if _station == 3 else ""]
	var values: Dictionary = _sets[_current_set]
	for param: Dictionary in PARAMS:
		var row: Array = _ui_rows[param.id]
		(row[0] as Control).visible = (param.st as Array).has(_station) and not _blind
		var value: float = float(values.get(param.id, 0.0))
		var original: float = float(_sets[0].get(param.id, value))
		var diff: String = "—" if is_zero_approx(original) else "%+.0f%%" % ((value - original) / absf(original) * 100.0)
		(row[1] as Label).text = "%s：%.2f（與原版差 %s）" % [param.label, value, diff]
		(row[2] as HSlider).set_value_no_signal(value)
	var pick: Node = _panel.get_node_or_null("BlindPick")
	if pick:
		(pick as Control).visible = _blind


func _reset_po_set() -> void:
	_sets[2] = _sets[1].duplicate()
	_apply_set(2)


func save_candidate() -> bool:
	var data: Dictionary = {
		"saved_at": Time.get_datetime_string_from_system(false, true),
		"station": STATIONS[_station], "values": _sets[2], "project": _sets[1], "original": _sets[0],
	}
	var file: FileAccess = FileAccess.open(CANDIDATE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("feel_lab: cannot write %s" % CANDIDATE_PATH)
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true


func start_blind_test() -> void:
	_blind_order = [0, 1, 2]
	_blind_order.shuffle()
	_blind = true
	_apply_set(_blind_order[0])


func pick_blind(choice: int) -> int:
	if not _blind or choice < 0 or choice > 2:
		return -1
	var picked: int = _blind_order[choice]
	_blind = false
	_status.text = "盲測結果：%s 是 %s" % [["A", "B", "C"][choice], SET_NAMES[picked]]
	var log: Dictionary = {"blind_pick": SET_NAMES[picked], "order": _blind_order}
	var file: FileAccess = FileAccess.open(CANDIDATE_PATH.replace(".json", "_blind.json"), FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(log))
		file.close()
	return picked


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.is_echo():
		return
	var key: Key = (event as InputEventKey).keycode
	if key >= KEY_1 and key <= KEY_5:
		_station = int(key - KEY_1)
		_restart_station()
	elif key == KEY_R:
		_restart_station()
	elif key == KEY_F1 or key == KEY_F2 or key == KEY_F3:
		var slot: int = int(key - KEY_F1)
		_apply_set(_blind_order[slot] if _blind else slot)
	elif key == KEY_B:
		detonate_blast()
	else:
		return
	_refresh_ui()
	get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- self-test
func _selftest() -> void:
	await get_tree().physics_frame
	# Every slider must reach the live object the game reads.
	for param: Dictionary in PARAMS:
		var target: float = lerpf(float(param.min), float(param.max), 0.37)
		set_param(String(param.id), target)
		await get_tree().physics_frame
		var live: float = _live_value(param)
		_check(absf(live - clampf(target, float(param.min), float(param.max))) < 0.001,
			"slider %s reaches the game (%.3f vs %.3f)" % [param.id, live, target])
	# Behaviour spot checks through real play.
	_reset_po_set()
	var base_jump: float = await _measure_jump()
	set_param("jump_height", 1.0)
	_check(await _measure_jump() > base_jump + 0.3, "jump slider changes the jump apex")
	set_param("gravity", 30.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(absf(_player.get_gravity().y + 30.0) < 0.01, "gravity slider changes world gravity")
	# Boundaries: NaN, out of range and unknown ids are ignored or clamped.
	set_param("run_speed", NAN)
	set_param("run_speed", -50.0)
	set_param("no_such_param", 3.0)
	_check(is_equal_approx(_feel.run_speed, 2.0), "out-of-range slider value is clamped")
	# Reset, candidate file, blind test, rapid station switching.
	_reset_po_set()
	_check(is_equal_approx(_feel.run_speed, BASE_FEEL.run_speed), "reset restores the project set")
	_check(save_candidate() and FileAccess.file_exists(CANDIDATE_PATH), "candidate file is written")
	start_blind_test()
	var picked: int = pick_blind(1)
	_check(picked >= 0 and not _blind, "blind test reveals the picked set")
	_check(pick_blind(5) == -1, "invalid blind pick is ignored")
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in range(50):
		_station = i % 5
		_restart_station()
		await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans,
		"50 station restarts leave no orphan nodes")
	for i: int in range(30):
		_station = 3
		detonate_blast()
		await get_tree().create_timer(0.05).timeout
	_check(_player.global_position.is_finite(), "30 rapid detonations stay finite")
	if FileAccess.file_exists(CANDIDATE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CANDIDATE_PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CANDIDATE_PATH.replace(".json", "_blind.json")))
	print("FEEL_LAB SELFTEST %s (%d failures)" % ["PASS" if _selftest_failures == 0 else "FAIL", _selftest_failures])
	get_tree().quit(0 if _selftest_failures == 0 else 1)


func _live_value(param: Dictionary) -> float:
	var movement: MovementComponent = _player.get_node("Movement") as MovementComponent
	var health: HealthComponent = _player.get_node("Health") as HealthComponent
	match String(param.owner):
		"feel":
			return float(movement.feel_config.get(param.id))
		"weapon":
			return float(_weapon.get(param.id))
		"character":
			return float(health.character_config.get(param.id))
		"world":
			return -_player.get_gravity().y
	return NAN


func _measure_jump() -> float:
	_station = 1
	_restart_station()
	for i: int in range(30):
		await get_tree().physics_frame
	var start: float = _player.global_position.y
	var top: float = start
	var press: InputEventAction = InputEventAction.new()
	press.action = &"p1_jump"
	press.pressed = true
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	var release: InputEventAction = InputEventAction.new()
	release.action = &"p1_jump"
	Input.parse_input_event(release)
	Input.flush_buffered_events()
	for i: int in range(90):
		await get_tree().physics_frame
		top = maxf(top, _player.global_position.y)
	return top - start


func _check(ok: bool, label: String) -> void:
	if not ok:
		_selftest_failures += 1
		printerr("FEEL_LAB FAIL: ", label)
