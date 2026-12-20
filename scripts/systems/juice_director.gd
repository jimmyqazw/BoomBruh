class_name JuiceDirector
extends Node
## Hitstop, distance-scaled camera shake and slow motion (T-602, DESIGN_ACTIVE §5.4).
## Listens to EventBus only:
## - explosion_occurred: shake of intensity 1 (5 for TNT-sized blasts, as in the original),
##   times `clamp(1 − d/R, 0, 1)²` with d the distance to the camera's focus. Same-frame shakes
##   add up, then the offset is capped at FeelConfig.camera_shake_max. Strength 0 turns it off.
## - entity_damaged: hitstop on the victim's and the attacker's Visuals (light 1/2 ×, heavy 1 ×
##   FeelConfig.hitstop_duration). Only the presentation holds: Engine.time_scale, physics and
##   input keep running. Shake recovery waits for the hitstop. The original has no hitstop, so it
##   can be switched off (`hitstop_enabled`).
## - round_ended: finisher slow motion (0.45× for 0.35 s real time) when not in Epic.
## - round_started: cancels the finisher.
## Epic mode (`set_epic`) runs the whole match at 0.32× speed with audio at 0.4× pitch.
## Engine.time_scale and AudioServer.playback_speed_scale go back to 1.0 on reset(), skip_finisher(),
## on leaving the tree (scene or arena change) and on round_started for the finisher.

signal hitstop_started(entity: Node3D, seconds: float)
signal time_scale_changed(scale: float)

const DEFAULT_FEEL: FeelConfig = preload("res://config/feel_config.tres")
const MIN_TIME_SCALE: float = 0.01
const MAX_STEP: float = 1.0
const REST_SHAKE: float = 0.0005
const VISUALS: NodePath = ^"Visuals"

@export var feel: FeelConfig = DEFAULT_FEEL
## Camera to shake through h_offset / v_offset; the viewport's camera when empty.
@export var camera: Camera3D
@export var hitstop_enabled: bool = true
## Hits dealing at least this much damage use the full (heavy) hitstop.
@export_range(0.0, 10000.0) var heavy_damage: float = 30.0
## Light hits use this share of FeelConfig.hitstop_duration (0.035 → about 17 ms).
@export_range(0.0, 1.0) var light_ratio: float = 0.5
## Player setting: 0 turns shake off, 1 is the default, 2 doubles it.
@export_range(0.0, 2.0) var shake_strength: float = 1.0
## Camera offset in metres for an original shake intensity of 1 at the focus.
@export_range(0.0, 1.0) var shake_unit: float = 0.03
## Intensity per blast: original bs.camerashake 1, and 5 for TNT.
@export_range(0.0, 20.0) var normal_shake: float = 1.0
@export_range(0.0, 20.0) var tnt_shake: float = 5.0
## Blasts at least this wide count as TNT (original TNT is 2.0 × 1.45 = 2.9 m).
@export_range(0.0, 100.0) var tnt_radius: float = 2.75
## R: blasts this far from the focus are not felt.
@export_range(0.1, 500.0) var shake_range: float = 30.0
@export_range(0.0, 5.0) var shake_half_life: float = 0.1
@export_range(0.01, 1.0) var epic_scale: float = 0.32
@export_range(0.01, 4.0) var epic_pitch: float = 0.4
@export var finisher_enabled: bool = true
@export_range(0.01, 1.0) var finisher_scale: float = 0.45
@export_range(0.0, 10.0) var finisher_seconds: float = 0.35
@export var shake_seed: int = 0

var _epic: bool = false
var _finisher_left: float = 0.0
var _shake: float = 0.0
var _pending_shake: float = 0.0
var _hold_left: float = 0.0
## instance id → {"visuals": WeakRef, "left": float, "local": Transform3D, "top": bool}
var _frozen: Dictionary[int, Dictionary] = {}
var _applied_scale: float = 1.0
var _owns_scale: bool = false
var _shaken: WeakRef
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = shake_seed


func _enter_tree() -> void:
	_connect(EventBus.explosion_occurred, _on_explosion)
	_connect(EventBus.entity_damaged, _on_damaged)
	_connect(EventBus.round_ended, _on_round_ended)
	_connect(EventBus.round_started, _on_round_started)


func _exit_tree() -> void:
	reset()
	for pair: Array in [[EventBus.explosion_occurred, _on_explosion], [EventBus.entity_damaged, _on_damaged],
			[EventBus.round_ended, _on_round_ended], [EventBus.round_started, _on_round_started]]:
		var event: Signal = pair[0]
		if event.is_connected(pair[1]):
			event.disconnect(pair[1])


## Everything back to normal speed: no Epic, no finisher, no hitstop, no shake.
func reset() -> void:
	_epic = false
	_finisher_left = 0.0
	_release_all()
	_shake = 0.0
	_pending_shake = 0.0
	_hold_left = 0.0
	_apply_offset(Vector2.ZERO)
	_apply_scale()


func set_epic(on: bool) -> void:
	_epic = on
	if on:
		_finisher_left = 0.0
	_apply_scale()


func is_epic() -> bool:
	return _epic


## Starts the finisher slow motion now (also on round_ended). Ignored in Epic.
func start_finisher() -> bool:
	if not finisher_enabled or _epic or not is_finite(finisher_seconds) or finisher_seconds <= 0.0:
		return false
	_finisher_left = finisher_seconds
	_apply_scale()
	return true


## Skips the finisher (cancel / skip button): back to the match speed at once.
func skip_finisher() -> void:
	_finisher_left = 0.0
	_apply_scale()


func finisher_active() -> bool:
	return _finisher_left > 0.0


func shake_amount() -> float:
	return _shake


func hitstop_left(entity: Node3D) -> float:
	if entity == null:
		return 0.0
	var entry: Dictionary = _frozen.get(entity.get_instance_id(), {})
	return float(entry.get("left", 0.0))


func frozen_count() -> int:
	return _frozen.size()


## Shake for an event of original intensity `intensity` at `world_position`. Returns the added offset.
func add_shake(world_position: Vector3, intensity: float) -> float:
	if not world_position.is_finite() or not is_finite(intensity) or intensity <= 0.0:
		return 0.0
	if not is_finite(shake_strength) or shake_strength <= 0.0:
		return 0.0
	var reach: float = maxf(shake_range, 0.1) if is_finite(shake_range) else 30.0
	var falloff: float = clampf(1.0 - world_position.distance_to(_focus()) / reach, 0.0, 1.0)
	var added: float = intensity * falloff * falloff * shake_unit * shake_strength
	if not is_finite(added) or added <= 0.0:
		return 0.0
	_pending_shake += added
	return added


## Holds `entity`'s Visuals in place for `seconds` of real time while its body keeps moving.
func hitstop(entity: Node3D, seconds: float) -> bool:
	if not hitstop_enabled or not _usable(entity) or not is_finite(seconds) or seconds <= 0.0:
		return false
	seconds = minf(seconds, 1.0)
	var id: int = entity.get_instance_id()
	if _frozen.has(id):
		var entry: Dictionary = _frozen[id]
		entry["left"] = maxf(float(entry["left"]), seconds)
	else:
		var visuals: Node3D = entity.get_node_or_null(VISUALS) as Node3D
		if not _usable(visuals):
			return false
		_frozen[id] = {"visuals": weakref(visuals), "left": seconds, "local": visuals.transform, "top": visuals.top_level, "entity": weakref(entity)}
		visuals.top_level = true
		_hold_pose(entity, true)
	_hold_left = maxf(_hold_left, seconds)
	hitstop_started.emit(entity, seconds)
	return true


func hitstop_seconds(damage: float) -> float:
	var full: float = feel.hitstop_duration if feel != null else 0.035
	if not is_finite(full) or full <= 0.0 or not is_finite(damage) or damage < 0.0:
		return 0.0
	return full if damage >= heavy_damage else full * clampf(light_ratio, 0.0, 1.0)


func _process(delta: float) -> void:
	var scale: float = maxf(Engine.time_scale, MIN_TIME_SCALE)
	var dt: float = delta / scale if is_finite(delta) else 0.0
	advance(clampf(dt, 0.0, MAX_STEP))


## One step of `real_seconds` (public for tests).
func advance(real_seconds: float) -> void:
	var dt: float = clampf(real_seconds, 0.0, MAX_STEP) if is_finite(real_seconds) else 0.0
	_tick_hitstop(dt)
	_tick_shake(dt)
	if _finisher_left > 0.0:
		_finisher_left = maxf(0.0, _finisher_left - dt)
		if _finisher_left <= 0.0:
			_apply_scale()
	elif _owns_scale and not is_equal_approx(Engine.time_scale, _applied_scale):
		_apply_scale()


func _tick_hitstop(dt: float) -> void:
	_hold_left = maxf(0.0, _hold_left - dt)
	for id: int in _frozen.keys():
		var entry: Dictionary = _frozen[id]
		var left: float = float(entry["left"]) - dt
		var visuals: Node3D = (entry["visuals"] as WeakRef).get_ref() as Node3D
		if not is_instance_valid(visuals) or visuals.is_queued_for_deletion():
			_frozen.erase(id)
		elif left <= 0.0:
			_release(id)
		else:
			entry["left"] = left


func _tick_shake(dt: float) -> void:
	var cap: float = feel.camera_shake_max if feel != null else 0.15
	cap = clampf(cap, 0.0, 10.0) if is_finite(cap) else 0.15
	if _pending_shake > 0.0:
		_shake = minf(_shake + _pending_shake, cap)
		_pending_shake = 0.0
	elif _hold_left <= 0.0:
		_shake *= 1.0 - GroupCamera.ease_alpha(dt, shake_half_life)
	if not is_finite(_shake) or _shake < REST_SHAKE or shake_strength <= 0.0:
		_shake = 0.0
		_apply_offset(Vector2.ZERO)
		return
	var angle: float = _rng.randf() * TAU
	_apply_offset(Vector2(cos(angle), sin(angle)) * _shake)


func _apply_offset(offset: Vector2) -> void:
	var target: Camera3D = _camera()
	var previous: Camera3D = _shaken.get_ref() as Camera3D if _shaken != null else null
	if is_instance_valid(previous) and previous != target:
		previous.h_offset = 0.0
		previous.v_offset = 0.0
	if not is_instance_valid(target):
		_shaken = null
		return
	if offset == Vector2.ZERO and _shaken == null:
		return
	target.h_offset = offset.x
	target.v_offset = offset.y
	_shaken = weakref(target) if offset != Vector2.ZERO else null


func _apply_scale() -> void:
	var scale: float = 1.0
	if _epic:
		scale = clampf(epic_scale, MIN_TIME_SCALE, 1.0) if is_finite(epic_scale) else 0.32
	elif _finisher_left > 0.0:
		scale = clampf(finisher_scale, MIN_TIME_SCALE, 1.0) if is_finite(finisher_scale) else 0.45
	var pitch: float = 1.0
	if _epic:
		pitch = clampf(epic_pitch, 0.01, 4.0) if is_finite(epic_pitch) else 0.4
	var changed: bool = not is_equal_approx(Engine.time_scale, scale)
	Engine.time_scale = scale
	AudioServer.playback_speed_scale = pitch
	_applied_scale = scale
	_owns_scale = scale != 1.0
	if changed:
		time_scale_changed.emit(scale)


func _release(id: int) -> void:
	var entry: Dictionary = _frozen.get(id, {})
	_frozen.erase(id)
	if entry.is_empty():
		return
	var visuals: Node3D = (entry["visuals"] as WeakRef).get_ref() as Node3D
	_hold_pose((entry["entity"] as WeakRef).get_ref() as Node3D, false)
	if is_instance_valid(visuals):
		visuals.top_level = bool(entry["top"])
		visuals.transform = entry["local"]


## Characters are drawn from their bodies' poses, so holding the node alone would not stop them.
func _hold_pose(entity: Node3D, on: bool) -> void:
	var character: SpazBody = SpazBody.of(entity)
	if character != null and is_instance_valid(character.visual):
		character.visual.hold = on


func _release_all() -> void:
	for id: int in _frozen.keys():
		_release(id)


func _focus() -> Vector3:
	var target: Camera3D = _camera()
	if target is GroupCamera:
		return (target as GroupCamera).goal_focus()
	if is_instance_valid(target) and target.is_inside_tree():
		return target.global_position
	return Vector3.ZERO


func _camera() -> Camera3D:
	if is_instance_valid(camera):
		return camera
	if is_inside_tree():
		return get_viewport().get_camera_3d()
	return null


func _on_explosion(world_position: Vector3, radius: float) -> void:
	var big: bool = is_finite(radius) and radius >= tnt_radius
	add_shake(world_position, tnt_shake if big else normal_shake)


func _on_damaged(entity: Node3D, damage: float, _stun: float, source: Node3D, _weapon: StringName) -> void:
	var seconds: float = hitstop_seconds(damage)
	if seconds <= 0.0:
		return
	hitstop(entity, seconds)
	if source != entity:
		hitstop(source, seconds)


func _on_round_ended(_winners: Array[int]) -> void:
	start_finisher()


func _on_round_started(_round: int) -> void:
	skip_finisher()


func _connect(event: Signal, handler: Callable) -> void:
	if not event.is_connected(handler):
		event.connect(handler)


static func _usable(node: Node) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()
