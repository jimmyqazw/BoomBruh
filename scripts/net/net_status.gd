class_name NetStatus
extends StatusComponent
## The effects of a character on a player's machine (T-724): only what the server says, for the tag above its head.

func _ready() -> void:
	set_physics_process(false)


func show_state(shield: float, curse: float) -> void:
	_shield = shield
	_curse_left = curse


func _physics_process(_delta: float) -> void:
	pass


func _on_powerup_picked_up(_entity: Node3D, _powerup_id: StringName) -> void:
	pass
