class_name GameSettings
extends RefCounted
## The player's settings (T-705), kept by SaveManager and applied at once: volumes (Master, Music and SFX buses,
## made here when the project has none), the character models' quality, full screen, and changed keys for any
## input layout. apply_all() runs once at start; each setter applies and saves.
##   GameSettings.set_volume(&"music", 0.4)    GameSettings.rebind(&"keyboard_main", &"jump", event)

const VOLUME_BUSES: Dictionary[StringName, StringName] = {&"master": &"Master", &"music": &"Music", &"sfx": &"SFX"}
const VOLUME_NAMES: Dictionary[StringName, String] = {&"master": "主音量", &"music": "音樂", &"sfx": "音效"}
const QUALITY_NAMES: Array[String] = ["低", "中", "高"]
const KEY_LAYOUTS: String = "input_layouts"
const KEY_QUALITY: String = "model_quality"
const KEY_FULLSCREEN: String = "fullscreen"
const KEY_LATENCY: String = "show_latency"
const KEY_LOSS: String = "show_loss"
## Another name than before T-743: more is sent now, so everybody is asked again.
const KEY_SHARE: String = "share_match_data"
const DEFAULT_VOLUME: float = 1.0


static func apply_all() -> void:
	_ensure_buses()
	for key: StringName in VOLUME_BUSES:
		_apply_volume(key, volume(key))
	ModelQuality.level = ModelQuality.from_id(StringName(str(SaveManager.get_setting(KEY_QUALITY, "low"))))
	_apply_fullscreen(fullscreen())
	InputHub.clear_custom_layouts()
	var saved: Variant = SaveManager.get_setting(KEY_LAYOUTS, {})
	if saved is Dictionary:
		for id: Variant in saved:
			var layout: InputLayout = _layout_from(str(id), (saved as Dictionary)[id])
			if layout != null:
				InputHub.set_custom_layout(layout)


# ---- volume ---------------------------------------------------------------------------------------------

static func volume(key: StringName) -> float:
	var value: Variant = SaveManager.get_setting("volume_" + String(key), DEFAULT_VOLUME)
	return clampf(float(value), 0.0, 1.0) if (value is float or value is int) and is_finite(float(value)) else DEFAULT_VOLUME


static func set_volume(key: StringName, value: float) -> bool:
	if not VOLUME_BUSES.has(key) or not is_finite(value):
		return false
	value = clampf(value, 0.0, 1.0)
	_apply_volume(key, value)
	return SaveManager.set_setting("volume_" + String(key), value)


static func _apply_volume(key: StringName, value: float) -> void:
	var bus: int = AudioServer.get_bus_index(VOLUME_BUSES[key])
	if bus < 0:
		return
	AudioServer.set_bus_mute(bus, value <= 0.001)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(value, 0.001)))


## Music and effects get their own buses into Master, so each has its own slider.
static func _ensure_buses() -> void:
	for name: StringName in [&"Music", &"SFX"]:
		if AudioServer.get_bus_index(name) < 0:
			AudioServer.add_bus()
			var index: int = AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, name)
			AudioServer.set_bus_send(index, &"Master")


# ---- picture ---------------------------------------------------------------------------------------------

static func quality() -> ModelQuality.Level:
	return ModelQuality.level


## Takes effect on the next models dressed; GameSession re-dresses everyone at once on setting_changed.
static func set_quality(level: int) -> bool:
	var wanted: ModelQuality.Level = clampi(level, ModelQuality.Level.LOW, ModelQuality.Level.HIGH) as ModelQuality.Level
	ModelQuality.level = wanted
	return SaveManager.set_setting(KEY_QUALITY, String(ModelQuality.IDS[wanted]))


static func fullscreen() -> bool:
	return SaveManager.get_setting(KEY_FULLSCREEN, false) == true


static func set_fullscreen(on: bool) -> bool:
	_apply_fullscreen(on)
	return SaveManager.set_setting(KEY_FULLSCREEN, on)


## The delay to the server, shown in online matches (LatencyLabel).
static func show_latency() -> bool:
	return SaveManager.get_setting(KEY_LATENCY, false) == true


static func set_show_latency(on: bool) -> bool:
	return SaveManager.set_setting(KEY_LATENCY, on)


## The share of packets lost on the way, shown in the same corner (T-739).
static func show_loss() -> bool:
	return SaveManager.get_setting(KEY_LOSS, false) == true


static func set_show_loss(on: bool) -> bool:
	return SaveManager.set_setting(KEY_LOSS, on)


## What the player is told before saying yes, in the settings and when first in an online room.
const SHARE_WORDS: String = "傳送操作與畫面紀錄（按鍵時間、角色位置、延遲、丟包、幀率）、裝置與螢幕規格、國家設定給對戰伺服器，並測試到各地機房的速度。不含名字或房間代碼。"


## Whether this machine tells the server how online matches went on it (NetReport, T-741). Off until the player wants it.
static func share_data() -> bool:
	return SaveManager.get_setting(KEY_SHARE, false) == true


static func was_asked_to_share() -> bool:
	return SaveManager.get_setting(KEY_SHARE) != null


static func set_share_data(on: bool) -> bool:
	if on and not share_data():
		SaveManager.set_setting(NetReport.PLAYER_KEY, NetLog.uid())
	elif not on:
		NetReport.forget()
	return SaveManager.set_setting(KEY_SHARE, on)


static func _apply_fullscreen(on: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var want: DisplayServer.WindowMode = DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != want and (on or DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN):
		DisplayServer.window_set_mode(want)


# ---- keys ------------------------------------------------------------------------------------------------

## `action` of layout `layout_id` now answers to `event` alone. An action of the same layout that used it takes the
## first old key instead (a swap), so no action is left without one. Seats on that layout change at once.
static func rebind(layout_id: StringName, action: StringName, event: InputEvent) -> bool:
	var current: InputLayout = InputHub.layout(layout_id)
	if current == null or current.kind == InputLayout.Kind.TOUCH or not InputLayout.ACTIONS.has(action) \
			or encode(event).is_empty() or not _fits(current, event):
		return false
	var changed: InputLayout = current.duplicate(true) as InputLayout
	var old: Array = changed.bindings.get(action, []).duplicate()
	for other: StringName in InputLayout.ACTIONS:
		if other == action:
			continue
		var events: Array = changed.bindings.get(other, [])
		for i: int in range(events.size() - 1, -1, -1):
			if _same(events[i] as InputEvent, event):
				events.remove_at(i)
				if events.is_empty() and not old.is_empty() and not _same(old[0] as InputEvent, event):
					events.append((old[0] as InputEvent).duplicate())
		changed.bindings[other] = events
	var copy: InputEvent = event.duplicate() as InputEvent
	copy.device = -1
	if copy is InputEventKey:
		(copy as InputEventKey).pressed = false
	changed.bindings[action] = [copy]
	if not changed.is_valid():
		return false
	InputHub.set_custom_layout(changed)
	return _save_layouts()


static func reset_keys() -> bool:
	InputHub.clear_custom_layouts()
	return SaveManager.set_setting(KEY_LAYOUTS, {})


## A key for a keyboard layout, a pad button or stick / trigger for the gamepad one.
static func _fits(layout: InputLayout, event: InputEvent) -> bool:
	if layout.kind == InputLayout.Kind.KEYBOARD:
		return event is InputEventKey
	return event is InputEventJoypadButton or event is InputEventJoypadMotion


static func _same(a: InputEvent, b: InputEvent) -> bool:
	return encode(a) == encode(b)


static func _save_layouts() -> bool:
	var out: Dictionary = {}
	for layout: InputLayout in InputHub.layouts():
		if InputHub.is_custom(layout.layout_id):
			var actions: Dictionary = {}
			for action: StringName in InputLayout.ACTIONS:
				actions[String(action)] = (layout.bindings.get(action, []) as Array).map(func(e: InputEvent) -> Dictionary: return encode(e))
			out[String(layout.layout_id)] = actions
	return SaveManager.set_setting(KEY_LAYOUTS, out)


static func _layout_from(id: String, saved: Variant) -> InputLayout:
	var shipped: InputLayout = InputHub.layout(StringName(id))
	if shipped == null or not saved is Dictionary:
		return null
	var layout: InputLayout = shipped.duplicate(true) as InputLayout
	for action: StringName in InputLayout.ACTIONS:
		var list: Variant = (saved as Dictionary).get(String(action))
		if not list is Array:
			continue
		var events: Array = []
		for item: Variant in list:
			var event: InputEvent = decode(item)
			if event != null and _fits(layout, event):
				events.append(event)
		if not events.is_empty():
			layout.bindings[action] = events
	return layout if layout.is_valid() else null


## A plain description of a key, pad button or stick direction for the save file; empty for anything else.
static func encode(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		var key: InputEventKey = event
		var code: Key = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		return {"key": int(code)} if code != KEY_NONE else {}
	if event is InputEventJoypadButton:
		return {"button": (event as InputEventJoypadButton).button_index}
	if event is InputEventJoypadMotion:
		var motion: InputEventJoypadMotion = event
		return {"axis": motion.axis, "sign": 1 if motion.axis_value >= 0.0 else -1}
	return {}


static func decode(item: Variant) -> InputEvent:
	if not item is Dictionary:
		return null
	var data: Dictionary = item
	if data.get("key") is float or data.get("key") is int:
		var key: InputEventKey = InputEventKey.new()
		key.physical_keycode = int(data["key"]) as Key
		return key if int(data["key"]) > 0 else null
	if data.get("button") is float or data.get("button") is int:
		var button: InputEventJoypadButton = InputEventJoypadButton.new()
		button.button_index = clampi(int(data["button"]), 0, JOY_BUTTON_MAX - 1) as JoyButton
		return button
	if data.get("axis") is float or data.get("axis") is int:
		var motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
		motion.axis = clampi(int(data["axis"]), 0, JOY_AXIS_MAX - 1) as JoyAxis
		motion.axis_value = 1.0 if float(data.get("sign", 1)) >= 0.0 else -1.0
		return motion
	return null
