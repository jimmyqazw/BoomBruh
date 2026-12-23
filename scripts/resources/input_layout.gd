class_name InputLayout
extends Resource
## One way to hold the game (T-701): config/input/<id>.tres. Keyboard layouts are zones of the one keyboard, so two
## or more players can share it; the gamepad layout serves every pad (InputHub sets the pad's device when a player
## joins with it). Actions are ControlSource's: move_up/down/left/right, run, jump, punch, grab, bomb.
## A new layout (or new keys) is a new or edited file; T-705's key settings save their changes per player.

enum Kind { KEYBOARD, GAMEPAD, TOUCH }

const ACTIONS: Array[StringName] = [&"move_up", &"move_down", &"move_left", &"move_right", &"run", &"jump", &"punch", &"grab", &"bomb"]

@export var layout_id: StringName = &""
@export var display_name: String = ""
@export var kind: Kind = Kind.KEYBOARD
@export var order: int = 0
## Action (one of ACTIONS) -> its events.
@export var bindings: Dictionary[StringName, Array] = {}


func is_valid() -> bool:
	if String(layout_id).is_empty():
		return false
	if kind == Kind.TOUCH:
		return true
	for action: StringName in ACTIONS:
		if not bindings.has(action) or (bindings[action] as Array).is_empty():
			return false
	return true


func title() -> String:
	return display_name if not display_name.is_empty() else String(layout_id)


## Whether this layout uses the event (a key of this zone, or any pad button / stick for a gamepad layout).
func owns(event: InputEvent) -> bool:
	if event is InputEventKey:
		return kind == Kind.KEYBOARD and _action_of(event) != &""
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return kind == Kind.GAMEPAD
	return kind == Kind.TOUCH and (event is InputEventScreenTouch or event is InputEventScreenDrag)


func _action_of(event: InputEvent) -> StringName:
	for action: StringName in bindings:
		for bound: Variant in bindings[action]:
			if bound is InputEventKey and _same_key(bound as InputEventKey, event as InputEventKey):
				return action
	return &""


static func _same_key(a: InputEventKey, b: InputEventKey) -> bool:
	if a.physical_keycode != KEY_NONE and a.physical_keycode == b.physical_keycode:
		return true
	return a.keycode != KEY_NONE and a.keycode == b.keycode
