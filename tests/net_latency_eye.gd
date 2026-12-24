extends Node
## Looks after everything else has been placed (net_latency).

var owner_view: Node


func _ready() -> void:
	process_priority = 1000


func _process(_delta: float) -> void:
	owner_view.call(&"look")
