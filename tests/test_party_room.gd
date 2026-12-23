extends Node
## T-708, the original's flow since T-709: the room's rules on their own — no screens, no devices. What a server
## will run must hold here: who may do what when, and that a room survives a trip through JSON.
##   godot --headless --path . res://tests/test_party_room.tscn

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	_phases()
	_nonsense()
	_json()
	print("T-708 PARTY ROOM %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _room(rules: Dictionary, people: int = 2) -> PartyRoom:
	var room: PartyRoom = PartyRoom.new()
	var all: Dictionary = {"games": [{"arena": "a", "mode": "x"}, {"arena": "b", "mode": "y"}], "title": "L"}
	all.merge(rules, true)
	room.apply({"do": "rules", "rules": all})
	for seat: int in people:
		room.apply({"do": "join", "seat": seat + 1, "character": "c%d" % seat})
	return room


func _phases() -> void:
	var room: PartyRoom = _room({"bots": 7})
	_check(room.members[1]["team"] == 1 and room.members[2]["team"] == 2, "people join the smaller team")
	_check(int(room.rules["bots"]) == 6, "people push bots out")
	_check(room.apply({"do": "ready", "seat": 1}) and room.phase == PartyRoom.Phase.LOBBY, "one ready of two: it waits")
	_check(not room.apply({"do": "character", "seat": 1, "character": "q"}) and not room.apply({"do": "team", "seat": 1, "team": 2}), "ready fixes character and team")
	_check(room.apply({"do": "ready", "seat": 1, "on": false}) and room.apply({"do": "team", "seat": 1, "team": 2}), "until it is taken back")
	room.apply({"do": "ready", "seat": 1})
	_check(room.apply({"do": "leave", "seat": 2}) and room.phase == PartyRoom.Phase.PLAY and room.round_number == 1, "the last one not ready leaves: it starts")
	_check(not room.apply({"do": "join", "seat": 3}) and not room.apply({"do": "rules", "rules": {"epic": true}}) and not room.apply({"do": "ready", "seat": 1, "on": false}), "nothing changes during play")
	_check(room.apply({"do": "finished", "again": true}) and room.phase == PartyRoom.Phase.PLAY and room.round_number == 2 and room.games().size() == 2, "again: the same list once more")
	var coop: PartyRoom = _room({"kind": "coop"}, 1)
	coop.apply({"do": "ready", "seat": 1})
	_check(not room.has_next() and coop.at == 0 and coop.has_next(), "only co-op goes level by level")
	coop.apply({"do": "finished", "again": true})
	_check(coop.at == 0 and coop.apply({"do": "finished", "again": true, "next": true}) and coop.at == 1 and not coop.has_next(), "again, or the next level")
	_check(coop.apply({"do": "finished", "again": true, "next": true}) and coop.at == 1, "never past the last")
	var mixed: PartyRoom = _room({"kind": "mixed", "games": [{"arena": "a", "kind": "teams"}, {"arena": "b", "kind": "ffa"}]}, 1)
	mixed.apply({"do": "ready", "seat": 1})
	_check(mixed.has_kind("teams") and mixed.has_kind("ffa") and not mixed.has_kind("coop") and mixed.limit() == 8, "a mixed room knows its kinds")
	mixed.apply({"do": "finished", "again": true, "next": true})
	_check(mixed.at == 1 and mixed.has_next() and mixed.apply({"do": "finished", "again": true, "next": true}) and mixed.at == 0, "a mixed room goes round")
	_check(_room({"kind": "mixed", "games": [{"kind": "coop"}, {"kind": "ffa"}]}, 8).members.size() == 4, "with a co-op level in it, four")
	var both: PartyRoom = _room({"games": [{"arena": "a", "kind": "teams", "mode": "t", "solo": {"arena": "a", "kind": "ffa", "mode": "f"}}, {"arena": "b", "kind": "teams", "mode": "x"}]}, 1)
	_check(both.kind() == "mixed" and both.played()[0]["mode"] == "f" and both.played()[1]["mode"] == "x", "one person plays the solo version, where there is one")
	both.apply({"do": "join", "seat": 2})
	_check(both.kind() == "teams" and both.played()[0]["mode"] == "t" and not both.played()[0].has("solo"), "a second one makes it teams")
	both.apply({"do": "leave", "seat": 2})
	_check(both.kind() == "mixed", "and back")
	_check(PartyRoom.clean_code(" ab-c 234 ") == "ABC234" and PartyRoom.clean_code("ABC10O") == "" and PartyRoom.clean_code("ABC") == "", "codes are read kindly, but only real ones")
	_check(PartyRoom.clean_code(PartyRoom.new_code()) != "", "a new code is a real one")
	_check(room.apply({"do": "finished"}) and room.phase == PartyRoom.Phase.LOBBY and not bool(room.members[1]["ready"]), "otherwise back to joining, nobody ready")
	var empty: PartyRoom = _room({"games": []}, 1)
	empty.apply({"do": "ready", "seat": 1})
	_check(empty.phase == PartyRoom.Phase.LOBBY, "nothing to play, no start")
	_check(_room({"kind": "coop"}, 8).members.size() == 4 and _room({}, 8).members.size() == 8, "four in co-op, eight otherwise")


func _nonsense() -> void:
	var room: PartyRoom = _room({}, 0)
	for bad: Dictionary in [{}, {"do": "fly"}, {"do": "join", "seat": 0}, {"do": "join", "seat": 9}, {"do": "leave", "seat": 4},
			{"do": "finished"}, {"do": "ready", "seat": 1}, {"do": "team", "seat": 5, "team": 1}] as Array[Dictionary]:
		_check(not room.apply(bad), "refused: %s" % bad)
	room.apply({"do": "rules", "rules": {"bots": 999, "epic": "yes", "games": "all", "length": NAN, "unknown": 1}})
	_check(int(room.rules["bots"]) == 8 and room.rules["epic"] == false and room.games().is_empty() and room.rules["length"] == 0 and not room.rules.has("unknown"), "rules of a wrong kind are not taken")
	room.apply({"do": "rules", "rules": {"bots": -5, "length": -3}})
	_check(int(room.rules["bots"]) == 0 and room.rules["length"] == 0, "no negative numbers")
	room.apply({"do": "join", "seat": 1})
	_check(not room.apply({"do": "join", "seat": 1}), "a seat is taken once")
	room.restore({"phase": 77, "members": [3, {"seat": 50}, {"seat": 2}], "rules": 5})
	_check(room.members.keys() == [2] and room.phase == PartyRoom.Phase.PLAY, "a broken state is cleaned")


func _json() -> void:
	var room: PartyRoom = _room({"epic": true, "bots": 3, "length": 5}, 3)
	room.apply({"do": "ready", "seat": 2})
	room.code = PartyRoom.new_code()
	var copy: PartyRoom = PartyRoom.new()
	copy.restore(JSON.parse_string(JSON.stringify(room.state())))
	_check(JSON.stringify(copy.state()) == JSON.stringify(room.state()), "a room is the same after a trip through JSON")
	copy.apply({"do": "ready", "seat": 1})
	copy.apply({"do": "ready", "seat": 3})
	_check(copy.phase == PartyRoom.Phase.PLAY, "and goes on from there")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)
