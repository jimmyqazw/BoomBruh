class_name RoomService
extends Node
## The one door between the menus and a room (T-708). Screens read `room` and call send(); they never change a room
## themselves, and redraw on `changed`. This one keeps the room on this device and answers at once. An online one
## extends it, sends the command to the server in send(), and calls take_state() when the server's answer comes;
## the screens stay as they are.
## Joining is here too because it is about this device: which keyboard zone or pad plays which seat (InputHub), and
## the profiles saved here. Those never leave the device; the room only knows seats, characters and teams.

signal changed
signal phase_changed(phase: PartyRoom.Phase)
## A command the room did not allow.
signal refused(command: Dictionary)
## join_room() did not work: words for the player.
signal join_failed(reason: String)

const GUEST: String = ""

var room: PartyRoom = PartyRoom.new()
## Seats played from this device: seat -> device id.
var local: Dictionary[int, StringName] = {}


## False here: this room lives on this device, so nobody can come in from elsewhere.
func is_online() -> bool:
	return false


## Opens a new room with these rules; it is there when `changed` comes.
func create_room(rules: Dictionary) -> void:
	leave_all()
	room.code = PartyRoom.new_code()
	send({"do": "rules", "rules": rules})


## Into someone else's room by its code: the room comes with take_state(), or join_failed says why not.
func join_room(text: String) -> void:
	if PartyRoom.clean_code(text).is_empty():
		join_failed.emit("房間代碼是 %d 個英文字母或數字" % PartyRoom.CODE_LENGTH)
	else:
		join_failed.emit("連線功能還沒開放，目前只能在同一台電腦一起玩")


## Asks for a change. True when it was made (an online room answers later, through `changed`).
func send(command: Dictionary) -> bool:
	var before: PartyRoom.Phase = room.phase
	if not room.apply(command):
		refused.emit(command)
		return false
	_tell(before)
	return true


## A whole room from elsewhere.
func take_state(state: Dictionary) -> void:
	var before: PartyRoom.Phase = room.phase
	room.restore(state)
	_tell(before)


# ---- this device's players --------------------------------------------------------------------------------

## Seats `device` in the lowest free place with the first free profile; the seat, or 0.
func join(device: StringName) -> int:
	if InputHub.seat_of(device) > 0 or room.phase != PartyRoom.Phase.LOBBY:
		return 0
	for seat: int in range(1, PartyRoom.MAX_MEMBERS + 1):
		if room.members.has(seat):
			continue
		if not InputHub.assign(seat, device):
			return 0
		var profile: String = free_profile(GUEST, 1, seat)
		local[seat] = device
		if not send({"do": "join", "seat": seat, "profile": profile, "character": String(own_character(profile, seat))}):
			local.erase(seat)
			InputHub.release(seat)
			return 0
		return seat
	return 0


func leave(seat: int) -> void:
	if local.has(seat):
		local.erase(seat)
		InputHub.release(seat)
	send({"do": "leave", "seat": seat})


## Everyone here goes, and the room is empty again.
func leave_all() -> void:
	for seat: int in local.keys():
		InputHub.release(seat)
	local.clear()
	if not room.members.is_empty() or room.phase != PartyRoom.Phase.LOBBY:
		send({"do": "clear"})


## The seat's next (+1) or previous (-1) profile no one else has, guests included.
func step_profile(seat: int, step: int) -> void:
	if not room.members.has(seat):
		return
	var profile: String = free_profile(str(room.members[seat]["profile"]), step, seat)
	send({"do": "character", "seat": seat, "profile": profile, "character": String(own_character(profile, seat))})


## Puts the seat in a character; its profile keeps it for next time, a guest only has it now.
func wear(seat: int, character: StringName) -> void:
	if not room.members.has(seat) or ContentCatalog.character(character) == null:
		return
	if send({"do": "character", "seat": seat, "character": String(character)}) and str(room.members[seat]["profile"]) != GUEST:
		SaveManager.set_character(str(room.members[seat]["profile"]), character)


func step_character(seat: int, step: int) -> void:
	var all: Array[CharacterEntry] = ContentCatalog.characters()
	if all.is_empty() or not room.members.has(seat):
		return
	wear(seat, all[posmod(character_index(seat) + (1 if step >= 0 else -1), all.size())].character_id)


## Where the seat's character stands in the catalog's list.
func character_index(seat: int) -> int:
	var all: Array[CharacterEntry] = ContentCatalog.characters()
	for i: int in all.size():
		if room.members.has(seat) and String(all[i].character_id) == str(room.members[seat]["character"]):
			return i
	return 0


## Guests, then every profile, in a ring; profiles another seat uses are passed over. Guest may repeat.
func free_profile(from: String, step: int, seat: int) -> String:
	var ring: Array[String] = [GUEST]
	for item: Dictionary in SaveManager.profiles():
		ring.append(item["id"])
	var at: int = maxi(ring.find(from), 0)
	for i: int in range(1, ring.size() + 1):
		var next: String = ring[posmod(at + i * signi(step if step != 0 else 1), ring.size())]
		var taken: bool = false
		for other: int in room.members:
			taken = taken or (other != seat and str(room.members[other]["profile"]) == next)
		if next == GUEST or not taken:
			return next
	return GUEST


## A profile's own character, else one by seat so players start different.
func own_character(profile: String, seat: int) -> StringName:
	var own: CharacterEntry = ContentCatalog.character(StringName(str(SaveManager.profile(profile).get("character", ""))))
	if own != null:
		return own.character_id
	var all: Array[CharacterEntry] = ContentCatalog.characters()
	return all[posmod(seat - 1, all.size())].character_id if not all.is_empty() else &""


# ---- who is who -------------------------------------------------------------------------------------------

func seats() -> Array[int]:
	var out: Array[int] = []
	out.assign(room.members.keys())
	out.sort()
	return out


func bot_count() -> int:
	return 0 if room.kind() == String(GameSetup.COOP) else int(room.rules["bots"])


func name_of(seat: int) -> String:
	return str(SaveManager.profile(str(room.members.get(seat, {}).get("profile", ""))).get("name", "訪客"))


func _tell(before: PartyRoom.Phase) -> void:
	changed.emit()
	if room.phase != before:
		phase_changed.emit(room.phase)
