class_name ModelMotion
extends Resource
## How a character model moves: looks only, never speed, hits or collision. ModelAnimator reads it every
## frame, so sliders act at once. The defaults are the floppy page's 原版風 preset.
## The factors (1 = default) scale parts of the gait; angles are degrees. Elbows, arm hang and leg swing
## only exist on the 8-bone plush rig.

@export_group("Softness")
@export_range(0, 100) var head_stiffness: float = 55.0
@export_range(0, 100) var arm_stiffness: float = 38.0
@export_range(0, 100) var body_stiffness: float = 62.0
## More bounce = less damping.
@export_range(0, 100) var bounce: float = 45.0
## How much gravity pulls the head and arms.
@export_range(0, 100) var droop: float = 45.0
## How hard a hit throws the victim's head, arms and body (m/s per 60 damage).
@export_range(0.0, 10.0) var flinch_strength: float = 3.0

@export_group("Gait")
@export_range(0.0, 3.0) var arm_swing: float = 1.0
@export_range(0.0, 3.0) var body_sway: float = 1.0
@export_range(0.0, 3.0) var body_bob: float = 1.0
@export_range(0.0, 3.0) var run_lean: float = 1.0
@export_range(0.0, 3.0) var step_height: float = 1.0
@export_range(0.5, 2.0) var step_time: float = 1.0
@export_range(0.0, 60.0) var leg_swing: float = 37.0

@export_group("Arms")
@export_range(0.0, 40.0) var arm_hang: float = 22.0
@export_range(0.0, 120.0) var elbow_idle: float = 9.0
@export_range(0.0, 120.0) var elbow_run: float = 66.0
@export_range(0.0, 130.0) var elbow_punch: float = 97.0

@export_group("Punch")
## The punch is drawn this many times slower than the real hit timing.
@export_range(1.0, 3.0) var punch_slowdown: float = 1.8
## Body turn, lunge and lean of the punch.
@export_range(0.0, 2.0) var punch_size: float = 1.0


func is_valid() -> bool:
	for value: float in [head_stiffness, arm_stiffness, body_stiffness, bounce, droop, flinch_strength, arm_swing,
			body_sway, body_bob, run_lean, step_height, leg_swing, arm_hang, elbow_idle, elbow_run, elbow_punch, punch_size]:
		if not is_finite(value) or value < 0.0 or value > 130.0:
			return false
	return bounce <= 100.0 and is_finite(step_time) and step_time >= 0.1 and is_finite(punch_slowdown) and punch_slowdown >= 0.1
