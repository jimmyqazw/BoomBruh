extends Area3D
## Reports each character's entry into the hazard to the round logic.


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	# A character is out when its head is (DESIGN_ACTIVE §1.6).
	var character: SpazBody = SpazBody.of(body)
	if character != null:
		if body != character.head():
			return
		body = character
	# Let subscribers change collision state after Jolt flushes its queries.
	_publish_fall.call_deferred(weakref(body))


func _publish_fall(body_ref: WeakRef) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var body: Node3D = body_ref.get_ref() as Node3D
	EventBus.publish_entity_fell_out(body)
