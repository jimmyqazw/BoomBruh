extends ArenaRegistry
## Explosion look preview (PO review). Blasts go off on a real arena under that arena's own look
## (ArenaLook: light, glow, tone mapping). 1 is the game's own VfxPool blast (the PO picked version 2);
## 2-5 are the candidates, 5 kept for later use.
##   godot --path . res://tests/explosion_preview.tscn -- [--arena=football] [--variant=2]
## 1-5 version · Space blast now · A auto-repeat on/off · S slow motion · G glow on/off
## Left/Right orbit · Up/Down zoom

const PUFF_SHADER: Shader = preload("res://assets/materials/vfx/blast_puff.gdshader")
const SHOCK_SHADER: Shader = preload("res://assets/materials/vfx/blast_shock.gdshader")
const RADIUS: float = 2.5
## Light, thin smoke that is gone in about a second (as in the original game).
const SMOKE := Color(0.84, 0.83, 0.81, 0.6)
const REPEAT_S: float = 3.5
const NAMES: Array[String] = [
	"1 遊戲裡的版本（已換成第二版）",
	"2 寫實火球：翻滾的火團冷卻成淡白煙、閃光照亮地面",
	"3 火球＋衝擊：地面塵土環、熱浪、帶煙尾的碎石、鏡頭震動",
	"4 白煙：短促火光後冒出一股淡白煙很快散掉、火星飄散",
	"5 電影感：連環小爆、強光、塵土、碎石煙尾、火星、白煙",
]

var variant: int = 1
var _auto: bool = true
var _slow: bool = false
var _timer: float = 0.0
var _env: Environment
var _sun: DirectionalLight3D
var _lens: LensEffects
var _camera: Camera3D
var _yaw: float = 0.0
var _distance: float = 7.0
var _shake: float = 0.0
var _ground: Vector3 = Vector3.ZERO
var _pool: VfxPool
var _label: Label
var _fx: Node3D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	var arena_id: String = "football"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--arena="):
			arena_id = arg.trim_prefix("--arena=")
		elif arg.begins_with("--variant="):
			variant = clampi(arg.trim_prefix("--variant=").to_int(), 1, NAMES.size())
	var world := WorldEnvironment.new()
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.55, 0.68, 0.82)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.7, 0.7, 0.75)
	world.environment = _env
	add_child(world)
	_sun = DirectionalLight3D.new()
	var sun := _sun
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	_lens = LensEffects.new()
	add_child(_lens)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	add_child(_camera)
	_pool = VfxPool.new()
	add_child(_pool)
	_fx = Node3D.new()
	add_child(_fx)
	var hud := CanvasLayer.new()
	add_child(hud)
	_label = Label.new()
	_label.position = Vector2(16, 12)
	_label.add_theme_font_size_override(&"font_size", 22)
	_label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_label.add_theme_constant_override(&"outline_size", 6)
	hud.add_child(_label)
	arena_changed.connect(_on_arena)
	if not switch_arena(StringName(arena_id)):
		switch_arena(&"football")
	_refresh()


func _on_arena(id: StringName, _map: Node3D) -> void:
	var look: ArenaLook = ArenaLook.of(id)
	if look != null:
		look.apply(_env, _sun, _lens)
	_refresh()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var query := PhysicsRayQueryParameters3D.create(Vector3(0, 20, 0), Vector3(0, -20, 0))
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	_ground = hit["position"] if not hit.is_empty() else Vector3.ZERO
	# Debris bounces on the ground.
	var floor_box := GPUParticlesCollisionBox3D.new()
	floor_box.size = Vector3(60, 1, 60)
	floor_box.position = _ground - Vector3.UP * 0.5
	add_child(floor_box)
	_timer = 0.6


func _refresh() -> void:
	var glow: bool = _env.glow_enabled
	var lines: PackedStringArray = []
	for i: int in NAMES.size():
		lines.append(("▶ " if i + 1 == variant else "    ") + NAMES[i])
	lines.append("")
	lines.append("1-5 換版本 · 空白鍵 再炸一次 · A 自動重播：%s · S 慢動作：%s · G 光暈：%s" % [
		"開" if _auto else "關", "開" if _slow else "關", "開" if glow else "關"])
	lines.append("←→ 轉鏡頭 · ↑↓ 拉近拉遠")
	_label.text = "\n".join(lines)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	if key.keycode >= KEY_1 and key.keycode < KEY_1 + NAMES.size():
		variant = key.keycode - KEY_1 + 1
		blast()
	elif key.keycode == KEY_SPACE:
		blast()
	elif key.keycode == KEY_A and not key.echo:
		_auto = not _auto
	elif key.keycode == KEY_S and not key.echo:
		_slow = not _slow
		Engine.time_scale = 0.25 if _slow else 1.0
	elif key.keycode == KEY_G and not key.echo:
		_env.glow_enabled = not _env.glow_enabled
	elif key.keycode == KEY_LEFT:
		_yaw -= 0.15
	elif key.keycode == KEY_RIGHT:
		_yaw += 0.15
	elif key.keycode == KEY_UP:
		_distance = maxf(_distance - 1.0, 4.0)
	elif key.keycode == KEY_DOWN:
		_distance = minf(_distance + 1.0, 30.0)
	_refresh()


func _process(delta: float) -> void:
	if _auto:
		_timer -= delta
		if _timer <= 0.0:
			blast()
	_shake = maxf(_shake - delta * 2.5, 0.0)
	var focus: Vector3 = _ground + Vector3.UP * 1.0
	var from: Vector3 = focus + Vector3(sin(_yaw), 0.62, cos(_yaw)).normalized() * _distance
	_camera.look_at_from_position(from, focus)
	var jolt: float = _shake * _shake * 0.35
	_camera.h_offset = _rng.randf_range(-jolt, jolt)
	_camera.v_offset = _rng.randf_range(-jolt, jolt)


func blast() -> void:
	_timer = REPEAT_S
	var at: Vector3 = _ground + Vector3.UP * 0.3
	match variant:
		1:
			_pool.clear()
			_pool.play_explosion(at, RADIUS)
		2:
			_flash_light(at, 14.0, 0.7, false)
			_fireball(at, 34, 1.0, 0.45, 1.3)
			_sparks(at, 40, false)
			_scorch(at)
		3:
			_flash_light(at, 16.0, 0.6, false)
			_fireball(at, 30, 0.95, 0.45, 1.2)
			_dust_ring(at)
			_shockwave(at)
			_debris(at, 12)
			_sparks(at, 30, false)
			_scorch(at)
			_shake = 0.8
		4:
			_flash_light(at, 10.0, 0.45, false)
			_fireball(at, 18, 0.75, 0.4, 1.0)
			_smoke_column(at)
			_embers(at, 50)
			_scorch(at)
		5:
			_flash_light(at, 22.0, 0.9, true)
			_fireball(at, 34, 1.1, 0.45, 1.4)
			for i: int in 3:
				var off := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.1, 0.8), _rng.randf_range(-1, 1)) * RADIUS * 0.55
				get_tree().create_timer(0.07 + 0.07 * i, false).timeout.connect(_fireball.bind(at + off, 10, 0.5, 0.5, 0.9))
			_dust_ring(at)
			_shockwave(at)
			_debris(at, 14)
			_sparks(at, 45, true)
			_embers(at, 35)
			_smoke_column(at)
			_scorch(at)
			_shake = 1.0


# --- building blocks ----------------------------------------------------------------------------

func _keep(node: Node, seconds: float) -> void:
	_fx.add_child(node)
	get_tree().create_timer(seconds, false).timeout.connect(node.queue_free)


func _curve(points: Array) -> CurveTexture:
	var curve := Curve.new()
	for pt: Vector2 in points:
		curve.add_point(pt)
	var tex := CurveTexture.new()
	tex.curve = curve
	return tex


func _ramp(offsets: Array, colors: Array) -> GradientTexture1D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array(offsets)
	gradient.colors = PackedColorArray(colors)
	var tex := GradientTexture1D.new()
	tex.gradient = gradient
	return tex


func _puff_material(smoke: Color, fire_end: float, strength: float, softness: float = 0.5) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = PUFF_SHADER
	mat.set_shader_parameter(&"smoke_color", smoke)
	mat.set_shader_parameter(&"fire_end", fire_end)
	mat.set_shader_parameter(&"fire_strength", strength)
	mat.set_shader_parameter(&"softness", softness)
	return mat


func _emitter(at: Vector3, amount: int, life: float, process: ParticleProcessMaterial, mesh: Mesh) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 1.0
	p.randomness = 0.3
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-10, -3, -10), Vector3(20, 16, 20))
	p.process_material = process
	p.draw_pass_1 = mesh
	p.position = at
	p.emitting = true
	return p


func _quad() -> QuadMesh:
	var quad := QuadMesh.new()
	return quad


## Light that flares in 0.03 s and dies over `seconds`, flickering; `shadows` for the big one.
func _flash_light(at: Vector3, energy: float, seconds: float, shadows: bool) -> void:
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.62, 0.3)
	lamp.omni_range = RADIUS * 5.0
	lamp.omni_attenuation = 1.4
	lamp.shadow_enabled = shadows
	lamp.position = at + Vector3.UP * 0.6
	lamp.light_energy = 0.0
	_keep(lamp, seconds + 0.2)
	var tween := lamp.create_tween()
	tween.tween_property(lamp, ^"light_energy", energy, 0.03)
	tween.tween_property(lamp, ^"light_energy", energy * 0.35, seconds * 0.25).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tween.tween_method(func(v: float) -> void: lamp.light_energy = v * _rng.randf_range(0.7, 1.0),
		energy * 0.35, 0.0, seconds * 0.75)


## Billowing fire puffs that burst out, stall, rise and cool into dark smoke.
func _fireball(at: Vector3, amount: int, size: float, fire_end: float, life: float) -> void:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.35 * size
	pm.direction = Vector3.UP
	pm.spread = 180.0
	pm.initial_velocity_min = 4.0 * size
	pm.initial_velocity_max = 9.0 * size
	pm.damping_min = 10.0
	pm.damping_max = 16.0
	pm.gravity = Vector3(0, 1.6, 0)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -40.0
	pm.angular_velocity_max = 40.0
	pm.scale_min = 1.4 * size
	pm.scale_max = 2.4 * size
	pm.scale_curve = _curve([Vector2(0, 0.35), Vector2(0.12, 0.85), Vector2(1, 1.6)])
	pm.color_ramp = _ramp([0.0, 0.05, 0.5, 1.0], [Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0.4), Color(1, 1, 1, 0)])
	pm.lifetime_randomness = 0.35
	var p := _emitter(at, amount, life, pm, _quad())
	p.material_override = _puff_material(SMOKE, fire_end, 3.6)
	_keep(p, life + 0.5)


func _sparks(at: Vector3, amount: int, long: bool) -> void:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_align_y = true
	pm.direction = Vector3.UP
	pm.spread = 180.0
	pm.initial_velocity_min = 7.0
	pm.initial_velocity_max = 18.0
	pm.gravity = Vector3(0, -14, 0)
	pm.damping_min = 2.0
	pm.damping_max = 5.0
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	pm.scale_curve = _curve([Vector2(0, 1), Vector2(1, 0)])
	pm.lifetime_randomness = 0.6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(4.0, 2.2, 0.8)
	var box := BoxMesh.new()
	box.size = Vector3(0.035, 0.45 if long else 0.3, 0.035)
	box.material = mat
	_keep(_emitter(at, amount, 1.0 if long else 0.7, pm, box), 1.6)


func _embers(at: Vector3, amount: int) -> void:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.8
	pm.direction = Vector3.UP
	pm.spread = 70.0
	pm.initial_velocity_min = 1.5
	pm.initial_velocity_max = 5.0
	pm.gravity = Vector3(0, 0.5, 0)
	pm.damping_min = 0.8
	pm.damping_max = 1.6
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 2.0
	pm.turbulence_noise_scale = 2.5
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.15
	pm.scale_min = 0.4
	pm.scale_max = 1.0
	pm.color_ramp = _ramp([0.0, 0.1, 0.7, 1.0], [Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 0.5, 0.3, 0.8), Color(1, 0.3, 0.2, 0)])
	pm.lifetime_randomness = 0.5
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(3.0, 1.3, 0.4)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	var quad := QuadMesh.new()
	quad.size = Vector2(0.06, 0.06)
	quad.material = mat
	var p := _emitter(at, amount, 3.0, pm, quad)
	p.explosiveness = 0.7
	_keep(p, 3.6)


func _dust_ring(at: Vector3) -> void:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = 0.5
	pm.emission_ring_inner_radius = 0.3
	pm.emission_ring_height = 0.1
	pm.direction = Vector3.UP
	pm.spread = 10.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 1.0
	pm.radial_velocity_min = 3.0
	pm.radial_velocity_max = 5.5
	pm.damping_min = 7.0
	pm.damping_max = 10.0
	pm.gravity = Vector3(0, 0.25, 0)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 1.6
	pm.scale_max = 2.6
	pm.scale_curve = _curve([Vector2(0, 0.4), Vector2(0.3, 1.0), Vector2(1, 1.8)])
	pm.color_ramp = _ramp([0.0, 0.08, 0.5, 1.0], [Color(1, 1, 1, 0), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
	pm.lifetime_randomness = 0.3
	var p := _emitter(at - Vector3.UP * 0.25, 44, 2.0, pm, _quad())
	p.material_override = _puff_material(Color(0.52, 0.46, 0.38, 0.9), 0.0, 0.0, 0.3)
	_keep(p, 2.5)


func _shockwave(at: Vector3) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = SHOCK_SHADER
	mat.render_priority = 3
	var sphere := SphereMesh.new()
	sphere.material = mat
	var ball := MeshInstance3D.new()
	ball.mesh = sphere
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball.position = at
	ball.scale = Vector3.ONE * 0.1
	_keep(ball, 0.4)
	ball.set_instance_shader_parameter(&"strength", 1.0)
	var tween := ball.create_tween().set_parallel()
	tween.tween_property(ball, ^"scale", Vector3.ONE * RADIUS * 2.2, 0.3).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tween.tween_method(func(v: float) -> void: ball.set_instance_shader_parameter(&"strength", v), 1.0, 0.0, 0.3)


## Rock chunks that fly out trailing smoke.
func _debris(at: Vector3, amount: int) -> void:
	var trail_pm := ParticleProcessMaterial.new()
	trail_pm.gravity = Vector3(0, 0.6, 0)
	trail_pm.angle_min = -180.0
	trail_pm.angle_max = 180.0
	trail_pm.scale_min = 0.22
	trail_pm.scale_max = 0.38
	trail_pm.scale_curve = _curve([Vector2(0, 0.6), Vector2(1, 1.6)])
	trail_pm.color_ramp = _ramp([0.0, 0.1, 1.0], [Color(1, 1, 1, 0), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0)])
	var trail := _emitter(Vector3.ZERO, 300, 0.5, trail_pm, _quad())
	trail.one_shot = false
	trail.emitting = false
	trail.explosiveness = 0.0
	trail.material_override = _puff_material(SMOKE, 0.3, 3.0, 0.2)
	_keep(trail, 3.0)
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_rotate_y = true
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.25
	pm.direction = Vector3.UP
	pm.spread = 70.0
	pm.initial_velocity_min = 5.0
	pm.initial_velocity_max = 11.0
	pm.angular_velocity_min = -720.0
	pm.angular_velocity_max = 720.0
	pm.gravity = Vector3(0, -18, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.6
	pm.sub_emitter_mode = ParticleProcessMaterial.SUB_EMITTER_CONSTANT
	pm.sub_emitter_frequency = 28.0
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_friction = 0.6
	pm.collision_bounce = 0.25
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 0.17, 0.15)
	mat.roughness = 1.0
	var box := BoxMesh.new()
	box.size = Vector3(0.11, 0.08, 0.09)
	box.material = mat
	var chunks := _emitter(at, amount, 1.6, pm, box)
	chunks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	chunks.emitting = false
	_keep(chunks, 2.0)
	chunks.sub_emitter = chunks.get_path_to(trail)
	chunks.emitting = true


func _smoke_column(at: Vector3) -> void:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.7
	pm.direction = Vector3.UP
	pm.spread = 25.0
	pm.initial_velocity_min = 1.5
	pm.initial_velocity_max = 3.5
	pm.damping_min = 0.6
	pm.damping_max = 1.2
	pm.gravity = Vector3(0, 0.8, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.0
	pm.turbulence_noise_scale = 4.0
	pm.turbulence_influence_min = 0.02
	pm.turbulence_influence_max = 0.06
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -20.0
	pm.angular_velocity_max = 20.0
	pm.scale_min = 1.8
	pm.scale_max = 2.8
	pm.scale_curve = _curve([Vector2(0, 0.5), Vector2(1, 2.2)])
	pm.color_ramp = _ramp([0.0, 0.12, 0.45, 1.0], [Color(1, 1, 1, 0), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.25), Color(1, 1, 1, 0)])
	pm.lifetime_randomness = 0.3
	var p := _emitter(at + Vector3.UP * 0.4, 18, 1.8, pm, _quad())
	p.explosiveness = 0.75
	p.material_override = _puff_material(SMOKE, 0.12, 1.8, 0.6)
	_keep(p, 2.4)


func _scorch(at: Vector3) -> void:
	var decal := Decal.new()
	decal.texture_albedo = VfxPool._scorch_image()
	decal.size = Vector3(RADIUS * 1.5, 0.8, RADIUS * 1.5)
	decal.upper_fade = 0.2
	decal.lower_fade = 0.2
	decal.position = _ground
	decal.rotation.y = _rng.randf_range(0.0, TAU)
	_keep(decal, REPEAT_S - 0.05)
