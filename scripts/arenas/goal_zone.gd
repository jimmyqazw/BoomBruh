class_name GoalZone
extends Area3D
## Sport balls use the existing throwable layer and opt in to the sport_ball group.
@export_range(1, 2) var defending_team: int = 1

func _ready() -> void:
	body_entered.connect(_on_entered)

func _on_entered(body: Node3D) -> void:
	if is_instance_valid(body) and body.is_inside_tree() and not body.is_queued_for_deletion() and body.is_in_group(&"sport_ball"):
		EventBus.publish_goal_entry(defending_team, body)
