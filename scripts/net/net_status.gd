class_name NetStatus
extends StatusComponent
## The effects of a character on a player's machine (T-724): only what the server says, for the tag above its head
## and the gloves and shield it wears (StatusLook).

const SPEED: PowerupResource = preload("res://config/powerups/speed.tres")

var _gloves: bool = false
var _gloves_ending: bool = false
var _fast: bool = false


func _ready() -> void:
	set_physics_process(false)


func show_state(shield: float, curse: float, gloves: bool = false, ending: bool = false, fast: bool = false) -> void:
	_shield = shield
	_curse_left = curse
	_gloves = gloves
	_gloves_ending = ending
	_fast = fast


func wears_gloves() -> bool:
	return _gloves


func gloves_ending() -> bool:
	return _gloves_ending


## As StatusComponent, for the swing shown before the server answers.
func punch_cooldown(base_seconds: float) -> float:
	if _gloves:
		for powerup: PowerupResource in DEFAULT_CATALOG:
			if powerup.powerup_id == &"gloves" and powerup.punch_cooldown_seconds >= 0.0:
				return clampf(powerup.punch_cooldown_seconds, 0.0, 5.0)
	return base_seconds


func speed_multiplier() -> float:
	return SPEED.magnitude if _fast else 1.0


func _physics_process(_delta: float) -> void:
	pass


func _on_powerup_picked_up(_entity: Node3D, _powerup_id: StringName) -> void:
	pass
