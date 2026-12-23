class_name RaceCannon
extends StaticBody3D
## The cannon in the middle of the race track (T-523). `salute` fires a shell that bursts into confetti, the start of the
## race; `shoot_at` turns the barrel and hands back where and how fast a bomb leaves it, and the mode puts the bomb there.
## Everything that counts is worked out from AXLE and LENGTH (tools/blender/cannon_build.py), never from the model.

## Optional: no file, no bang sound (PO 2026-12-22 removed the synthesized sounds).
const BOOM_PATH: String = "res://assets/audio/sfx/cannon_1.wav"
const AXLE: float = 0.95
const LENGTH: float = 1.35
## Straight ahead (local +z) turned a little to the side, tipped up.
const REST_YAW: float = 0.45
const REST_LIFT: float = 0.95
const SALUTE_LIFT: float = 1.35
const TURN_SECONDS: float = 0.26
const MAX_SPEED: float = 40.0
const BURST_SECONDS: float = 0.55
const BURST_HEIGHT: float = 4.6
const CONFETTI: Array[Color] = [Color(0.72, 0.22, 0.17), Color(0.80, 0.58, 0.26), Color(0.26, 0.42, 0.60), Color(0.87, 0.82, 0.70), Color(0.40, 0.52, 0.30)]

var shots: int = 0
var saluted: bool = false
var _yaw: float = REST_YAW
var _lift: float = REST_LIFT
var _carriage: Node3D
var _barrel: Node3D
var _barrel_home: Vector3 = Vector3.ZERO
var _move: Tween
var _kick: Tween
var _voice: AudioStreamPlayer3D

@onready var _skin: ModelSkin = $Model


func _ready() -> void:
	_voice = AudioStreamPlayer3D.new()
	_voice.unit_size = 34.0
	_voice.max_polyphony = 4
	_voice.position = Vector3.UP * 1.5
	_voice.stream = load(BOOM_PATH) as AudioStream if ResourceLoader.exists(BOOM_PATH) else null
	if AudioServer.get_bus_index(&"SFX") >= 0:
		_voice.bus = &"SFX"
	add_child(_voice)
	_skin.shown.connect(_build)
	_build()


func _build() -> void:
	_carriage = null
	_barrel = null
	if not _skin.has_model():
		return
	var model: Node3D = _skin.get_child(0) as Node3D
	_carriage = model.find_child("Carriage", true, false) as Node3D
	_barrel = model.find_child("Barrel", true, false) as Node3D
	if _carriage == null or _barrel == null:
		push_warning("RaceCannon: the model lacks a part, it stands still")
		_barrel = null
		return
	_barrel.reparent(_carriage)
	var base: GeometryInstance3D = model.find_child("Base", true, false) as GeometryInstance3D
	if base != null:
		base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # flat on the ground
	_barrel_home = _barrel.position
	_pose(Vector2(_yaw, _lift))


## x: turn, y: lift above level.
func _pose(at: Vector2) -> void:
	_yaw = at.x
	_lift = at.y
	if is_instance_valid(_carriage) and is_instance_valid(_barrel):
		_carriage.rotation.y = _yaw
		_barrel.rotation.x = PI * 0.5 - _lift


static func _direction(yaw: float, lift: float) -> Vector3:
	return Vector3(sin(yaw) * cos(lift), sin(lift), cos(yaw) * cos(lift))


## Turns the barrel; the short way round.
func aim(yaw: float, lift: float, seconds: float = TURN_SECONDS) -> void:
	if not is_finite(yaw) or not is_finite(lift) or not is_inside_tree():
		return
	_stop(_move)
	_move = create_tween()
	_move.tween_method(_pose, Vector2(_yaw, _lift), Vector2(_yaw + angle_difference(_yaw, yaw), clampf(lift, 0.2, PI * 0.5)), maxf(seconds, 0.01)).set_trans(Tween.TRANS_SINE)


func rest() -> void:
	aim(REST_YAW, REST_LIFT, 0.9)


## Where a bomb leaves the barrel and its velocity, in world space, so that it comes down at `target` after `flight` seconds.
func launch_for(target: Vector3, flight: float, gravity: float) -> Array[Vector3]:
	var time: float = clampf(flight, 0.4, 5.0) if is_finite(flight) else 1.4
	var pull: Vector3 = Vector3.DOWN * (clampf(gravity, 0.0, 100.0) if is_finite(gravity) else 20.0)
	var goal: Vector3 = to_local(target) if target.is_finite() else Vector3(0.0, 0.0, 5.0)
	var axle: Vector3 = Vector3.UP * AXLE
	var from: Vector3 = axle + Vector3.UP * LENGTH
	var speed: Vector3 = Vector3.ZERO
	for pass_index: int in 4:  # the mouth moves with the direction
		speed = (goal - from - 0.5 * pull * time * time) / time
		if speed.length_squared() < 0.0001:
			speed = Vector3.UP
		from = axle + speed.normalized() * LENGTH
	return [to_global(from), (global_basis * speed).limit_length(MAX_SPEED)]


## Points the barrel along a launch from `launch_for`.
func aim_along(velocity: Vector3) -> void:
	var local: Vector3 = global_basis.inverse() * velocity
	if local.is_finite() and local.length_squared() > 0.0001:
		aim(atan2(local.x, local.z), atan2(local.y, Vector2(local.x, local.z).length()))


## Bang, flash, smoke and kick; nothing that hurts.
func bang(velocity: Vector3) -> void:
	shots += 1
	if DisplayServer.get_name() != "headless" and _voice.is_inside_tree() and _voice.stream != null:
		_voice.pitch_scale = randf_range(0.94, 1.06)
		_voice.play()
	if not is_inside_tree() or not velocity.is_finite() or velocity.length_squared() < 0.0001:
		return
	var along: Vector3 = velocity.normalized()
	_flash(to_global(Vector3.UP * AXLE) + along * (LENGTH + 0.1), along)
	if is_instance_valid(_barrel):
		_stop(_kick)
		_barrel.position = _barrel_home
		_kick = _barrel.create_tween()
		_kick.tween_property(_barrel, "position", _barrel_home - _barrel.basis.y * 0.24, 0.05)
		_kick.tween_property(_barrel, "position", _barrel_home, 0.30).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## The shot into the sky that starts the race.
func salute() -> void:
	if saluted:
		return
	saluted = true
	_stop(_move)
	_pose(Vector2(REST_YAW, SALUTE_LIFT))
	var along: Vector3 = global_basis * _direction(REST_YAW, SALUTE_LIFT)
	bang(along)
	if not is_inside_tree():
		return
	var from: Vector3 = to_global(Vector3.UP * AXLE) + along * LENGTH
	var shell: MeshInstance3D = MeshInstance3D.new()
	var ball: SphereMesh = SphereMesh.new()
	ball.radius = 0.2
	ball.height = 0.4
	ball.radial_segments = 12
	ball.rings = 6
	var paint: StandardMaterial3D = StandardMaterial3D.new()
	paint.albedo_color = Color(0.62, 0.20, 0.16)
	ball.material = paint
	shell.mesh = ball
	add_child(shell)
	shell.global_position = from
	var fly: Tween = shell.create_tween()
	fly.tween_property(shell, "global_position", from + along * BURST_HEIGHT, BURST_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	fly.tween_callback(_burst.bind(from + along * BURST_HEIGHT))
	fly.tween_callback(shell.queue_free)
	var back: Tween = create_tween()
	back.tween_interval(1.2)
	back.tween_callback(rest)


func _burst(at: Vector3) -> void:
	var bits: CPUParticles3D = _spray(56, 2.0, at)
	var paper: QuadMesh = QuadMesh.new()
	paper.size = Vector2(0.17, 0.11)
	var paint: StandardMaterial3D = StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	paper.material = paint
	bits.mesh = paper
	bits.spread = 180.0
	bits.initial_velocity_min = 2.0
	bits.initial_velocity_max = 6.0
	bits.damping_min = 2.5
	bits.damping_max = 4.0
	bits.gravity = Vector3(0.0, -3.2, 0.0)
	bits.angle_min = -180.0
	bits.angle_max = 180.0
	bits.angular_velocity_min = -360.0
	bits.angular_velocity_max = 360.0
	var colors: Gradient = Gradient.new()
	colors.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	colors.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8])
	colors.colors = PackedColorArray(CONFETTI)
	bits.color_initial_ramp = colors
	var shrink: Curve = Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(0.75, 1.0))
	shrink.add_point(Vector2(1.0, 0.0))
	bits.scale_amount_curve = shrink
	bits.emitting = true


func _flash(at: Vector3, along: Vector3) -> void:
	if not at.is_finite():
		return
	var glow: MeshInstance3D = MeshInstance3D.new()
	glow.mesh = _puff_mesh(1.7, Color(1.0, 0.80, 0.42), true)
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glow)
	glow.global_position = at
	var gone: Tween = glow.create_tween()
	gone.tween_interval(0.09)
	gone.tween_callback(glow.queue_free)
	var smoke: CPUParticles3D = _spray(16, 1.1, at)
	smoke.mesh = _puff_mesh(0.85, Color(0.80, 0.80, 0.80), false)
	smoke.direction = global_basis.inverse() * along
	smoke.spread = 22.0
	smoke.initial_velocity_min = 0.8
	smoke.initial_velocity_max = 3.6
	smoke.damping_min = 2.2
	smoke.damping_max = 3.2
	smoke.gravity = Vector3(0.0, 0.35, 0.0)
	var grow: Curve = Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(1.0, 1.0))
	smoke.scale_amount_curve = grow
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.7))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	smoke.color_ramp = fade
	smoke.emitting = true


## One burst of particles that frees itself.
func _spray(amount: int, seconds: float, at: Vector3) -> CPUParticles3D:
	var spray: CPUParticles3D = CPUParticles3D.new()
	spray.emitting = false
	spray.one_shot = true
	spray.amount = amount
	spray.lifetime = seconds
	spray.explosiveness = 0.94
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(spray)
	spray.global_position = at
	# Its own clock instead of `finished`, which never comes without a screen.
	var gone: Tween = spray.create_tween()
	gone.tween_interval(seconds * 2.0)
	gone.tween_callback(spray.queue_free)
	return spray


## A soft round spot that faces the camera.
static func _puff_mesh(size: float, color: Color, glowing: bool) -> QuadMesh:
	var soft: Gradient = Gradient.new()
	soft.set_color(0, Color.WHITE)
	soft.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var spot: GradientTexture2D = GradientTexture2D.new()
	spot.gradient = soft
	spot.width = 32
	spot.height = 32
	spot.fill = GradientTexture2D.FILL_RADIAL
	spot.fill_from = Vector2(0.5, 0.5)
	spot.fill_to = Vector2(0.5, 0.0)
	var paint: StandardMaterial3D = StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if glowing else BaseMaterial3D.BLEND_MODE_MIX
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	paint.billboard_keep_scale = true
	paint.vertex_color_use_as_albedo = not glowing
	paint.albedo_color = color
	paint.albedo_texture = spot
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(size, size)
	quad.material = paint
	return quad


func _stop(tween: Tween) -> void:
	if tween != null and tween.is_valid():
		tween.kill()
