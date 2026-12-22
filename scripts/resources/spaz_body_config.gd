class_name SpazBodyConfig
extends Resource
## Numbers of the active ragdoll body. Defaults are BombSquad v1.8.7 with its limbs in the main
## simulation. Source lines are local `ballistica-ref` paths: T = scene_v1/node/spaz_physics_tuning.h,
## N = scene_v1/node/spaz_node.cc, P = scene_v1/node/spaz_pose.cc, R = tools/bacommon/characterrig.py.

@export_group("Shapes")
@export var head_radius: float = 0.23  ## R:39
@export var torso_radius: float = 0.15  ## N:7077
@export var pelvis_size: Vector3 = Vector3(0.25, 0.16, 0.1)  ## N:307, N:1479, R:42
@export var roller_radius: float = 0.3  ## R:46
@export var arm_radius: float = 0.06  ## R:49, R:55
@export var upper_arm_length: float = 0.16  ## R:52
@export var lower_arm_length: float = 0.13  ## R:58
@export var thigh_radius: float = 0.04  ## N:7272
@export var thigh_length: float = 0.12  ## R:62
@export var ankle_radius: float = 0.07  ## N:7273
@export var lower_leg_span: float = 0.26  ## R:67
@export var foot_radius: float = 0.075  ## R:70

@export_group("Density")
@export var head_density: float = 1.0  ## T:195
@export var torso_density: float = 3.0  ## T:196
@export var pelvis_density: float = 5.0  ## T:197
@export var roller_density: float = 0.1  ## T:199
@export var limb_density: float = 2.0  ## N:281, N:285, N:293, N:295
@export var foot_density: float = 0.5  ## N:289

@export_group("Core springs")
## x stiffness, y damping.
@export var roller_spring: Vector2 = Vector2(1000.0, 0.2)  ## T:201
@export var jump_push: float = 0.3  ## T:203
@export var jump_seconds: float = 0.056  ## T:204, 7 steps of 8 ms
@export var jump_spring_scale: Vector2 = Vector2(0.6, 0.2)  ## T:205
@export var pelvis_linear: Vector2 = Vector2(300.0, 20.0)  ## T:208
@export var pelvis_angular: Vector2 = Vector2(1.5, 0.06)  ## T:210
@export var neck_linear: Vector2 = Vector2(500.0, 1.0)  ## T:212
@export var neck_angular: Vector2 = Vector2(13.0, 0.8)  ## T:214
@export var neck_out_linear: Vector2 = Vector2(400.0, 1.0)  ## T:216
@export var neck_out_angular: Vector2 = Vector2(5.0, 0.3)  ## T:218

@export_group("Balance")
@export var stand_angular: Vector2 = Vector2(180.0, 3.0)  ## T:221
@export var stand_scale: float = 0.6  ## T:223
@export var stand_scale_holding: float = 0.9  ## T:224
@export var lean_amount: float = 0.4  ## T:225

@export_group("Locomotion")
@export var motor_force: float = 15.0  ## T:227
@export var walk_spin: float = 7.68  ## T:230
@export var run_spin_add: float = 15.0  ## T:231
@export var gear_up_speed: float = 7.0  ## T:232
@export var speed_smoothing_up: float = 0.985  ## T:233
@export var speed_smoothing_down: float = 0.94  ## T:234
@export var uphill_slow: float = 0.2  ## T:235
@export var downhill_boost: float = 0.1  ## T:236
@export_range(0.0, 1.0) var walk_start: float = 0.93  ## Fitted to the measured original walk start (0.30 s to 90%)
@export_range(0.0, 1.0) var walk_release: float = 0.9  ## Fitted to the measured original walk stop (0.178 m)
@export var brake_force: float = 10.0  ## T:237
@export var brake_idle_scale: float = 0.4  ## T:238
## A character standing still while another one's body presses on it holds its ball with this share of
## the motor and brake force, so walking into it pushes it along (1 = the original's full hold).
@export_range(0.0, 1.0) var pushed_hold_scale: float = 0.1
## Walking into a character pushes it along at this speed (m/s); running into it, at shove_run_speed
## (SpazBody._take_shove).
@export var shove_walk_speed: float = 1.0
@export var shove_run_speed: float = 2.0
## Force per m/s the pushed body is short of that speed, and the most force a push gives.
@export var shove_gain: float = 60.0
@export var shove_force: float = 40.0
@export var body_friction: float = 0.36  ## T:247 x dynamics.cc:1117 (0.3 x 1.2)
@export var roller_friction: float = 1.2  ## scene_v1/dynamics/dynamics.cc:1117
## Arms. The original gives limb contacts stiffness 10 and damping 1 (spaz_node.cc:5733), so soft that
## a limb barely presses on the floor and drags little: a downed body rolls on its head and torso.
## Jolt contacts are hard, so the arms' friction is lowered instead. The legs keep body_friction: with
## slippery feet a knocked-out character stood balanced for half a second instead of crumpling.
@export var arm_friction: float = 0.1
@export var wall_kick: float = 100.0  ## T:246
@export var max_speed: float = 17.32  ## N:2371, sqrt(300)
@export var max_spin: float = 20.0  ## N:2370, sqrt(400)
@export var ice_spin: float = 21.76  ## N:3152, 0.17 x 128
@export var ice_motor_force: float = 30.0  ## N:3148
@export var ice_friction: float = 0.11  ## Fitted to the measured original hockey run (T-398)
@export var ice_stop_scale: float = 1.7  ## Extra grip without input, fitted to the original slide of 5.0 m

@export_group("Holding")
@export var hold_linear: Vector2 = Vector2(180.0, 10.0)  ## N:7975
@export var hold_angular: Vector2 = Vector2(4.0, 0.3)  ## N:7978
@export var hold_hands: Vector2 = Vector2(40.0, 1.0)  ## P:623
## Hands on a held character pull this much harder than hold_hands, so the short plush arms stretch
## to touch the part they hold (the original's drawn arms are long enough without it).
@export var hold_reach_scale: float = 3.0

@export_group("Limb springs")
@export var upper_leg_linear: Vector2 = Vector2(300.0, 5.0)  ## P:24
@export var upper_leg_angular: Vector2 = Vector2(0.12, 0.004)  ## P:26
@export var lower_leg_linear: Vector2 = Vector2(200.0, 5.0)  ## P:29
@export var lower_leg_angular: Vector2 = Vector2(0.12, 0.004)  ## P:31
@export var foot_linear: Vector2 = Vector2(50.0, 1.0)  ## P:34
@export var foot_angular: Vector2 = Vector2(0.015, 0.0005)  ## P:36
@export var upper_arm_linear: Vector2 = Vector2(30.0, 1.2)  ## P:39
@export var upper_arm_angular: Vector2 = Vector2(0.08, 0.008)  ## P:41
@export var lower_arm_linear: Vector2 = Vector2(80.0, 1.0)  ## P:44
@export var lower_arm_angular: Vector2 = Vector2(0.08, 0.008)  ## P:46
@export var leg_ik_linear: Vector2 = Vector2(80.0, 2.0)  ## P:19
@export var leg_ik_angular: Vector2 = Vector2(0.2, 0.002)  ## P:21
@export var step_separation: float = 0.08  ## N:7274
@export var arm_swing: float = 0.6  ## spaz_node.h:706
@export var idle_sway: float = 0.05  ## spaz_node.h:707

@export_group("Liveliness")
## Asked for by the PO (2026-12-20). The original breathes and looks around too, but less visibly.
@export var breath_rate: float = 3.2  ## Radians per second, one breath in 2 s (original 5.0, N:2488)
@export var breath_lift: float = 0.02  ## Metres the body rises and sinks (N:3131)
@export var breath_swell: float = 0.035  ## How much the drawn chest grows; no physics
@export var look_yaw: float = 0.75  ## Farthest idle look to a side, radians (P:918-927)
@export var look_pause: Vector2 = Vector2(1.4, 4.0)  ## Shortest and longest wait between idle looks, seconds
@export var turn_look: float = 1.0  ## Farthest the head turns ahead of the body, radians (P:907-914)
@export var head_speed: float = 30.0  ## How fast the head goes to where it should look, per second
@export var body_turn_speed: float = 0.0  ## Radians per second the body comes round behind the head; 0 = at once, as the original stand body faces the stick each step (N:2972-2995), so circling the stick spins up to max_spin
@export_range(0.0, 1.0) var idle_stride: float = 0.15  ## Feet drawn together at rest, else the split stance tips the pelvis (original 1, N:2430)
@export_range(0.0, 1.0) var drawn_pelvis_sway: float = 0.5  ## Share of a hard fold at the waist that a model shows; while walking the belly stays in line with the chest
@export var step_toe: float = 0.35  ## How far the toes tip up and down in a step, radians
@export var foot_level_speed: float = 18.0  ## How fast the feet turn level, per second


func is_valid() -> bool:
	for property: Dictionary in get_property_list():
		if not (int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var value: Variant = get(property["name"])
		if value is float and (not is_finite(value) or float(value) < 0.0):
			return false
		if value is Vector2 and (not (value as Vector2).is_finite() or (value as Vector2).x <= 0.0 or (value as Vector2).y <= 0.0):
			return false
	return pelvis_size.is_finite() and minf(pelvis_size.x, minf(pelvis_size.y, pelvis_size.z)) > 0.0 \
		and minf(head_radius, minf(torso_radius, roller_radius)) > 0.0 \
		and minf(arm_radius, minf(thigh_radius, minf(ankle_radius, foot_radius))) > 0.0 \
		and lower_leg_span > 2.0 * ankle_radius \
		and minf(head_density, minf(torso_density, minf(pelvis_density, minf(roller_density, minf(limb_density, foot_density))))) > 0.0
