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
	_where()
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


func _count(room: PartyRoom, team: int) -> int:
	return room.people_on(team).size() + room.bots_on(team)


func _phases() -> void:
	var room: PartyRoom = _room({"bots": 7})
	_check(room.members[1]["team"] == 2 and room.members[2]["team"] != 2, "the first one on red, the next on another team")
	_check([1, 2, 3, 4].all(func(t: int) -> bool: return _count(room, t) == 2) and int(room.rules["bots"]) == 6, "people push bots out, two on each team")
	_check(not room.apply({"do": "start", "seat": 2}) and room.phase == PartyRoom.Phase.LOBBY and room.host() == 1, "only the host starts")
	_check(not room.apply({"do": "bot", "team": 1, "step": 1}) and room.apply({"do": "bot", "team": 1, "step": -1}) and room.bot_total() == 5, "a full team takes no bot; one can go")
	_check(room.apply({"do": "start", "seat": 1}) and room.phase == PartyRoom.Phase.PLAY and room.round_number == 1, "the host starts it")
	_check(not room.apply({"do": "join", "seat": 3}) and not room.apply({"do": "rules", "rules": {"epic": true}}) and not room.apply({"do": "team", "seat": 1, "team": 0}) \
		and not room.apply({"do": "bot", "team": 1, "step": 1}), "nothing changes during play")
	_check(room.apply({"do": "finished", "again": true}) and room.phase == PartyRoom.Phase.PLAY and room.round_number == 2 and room.games().size() == 2, "again: the same list once more")
	var coop: PartyRoom = _room({"kind": "coop", "bots": 3}, 1)
	coop.apply({"do": "start", "seat": 1})
	_check(not room.has_next() and coop.at == 0 and coop.has_next() and coop.bot_total() == 0, "only co-op goes level by level, without bots")
	coop.apply({"do": "finished", "again": true})
	_check(coop.at == 0 and coop.apply({"do": "finished", "again": true, "next": true}) and coop.at == 1 and not coop.has_next(), "again, or the next level")
	_check(coop.apply({"do": "finished", "again": true, "next": true}) and coop.at == 1, "never past the last")
	var mixed: PartyRoom = _room({"kind": "mixed", "bots": 1, "games": [{"arena": "a", "kind": "teams"}, {"arena": "b", "kind": "ffa"}]}, 1)
	mixed.apply({"do": "start", "seat": 1})
	_check(mixed.has_kind("teams") and mixed.has_kind("ffa") and not mixed.has_kind("coop") and mixed.limit() == 8, "a mixed room knows its kinds")
	mixed.apply({"do": "finished", "again": true, "next": true})
	_check(mixed.at == 1 and mixed.has_next() and mixed.apply({"do": "finished", "again": true, "next": true}) and mixed.at == 0, "a mixed room goes round")
	var four: PartyRoom = _room({"kind": "mixed", "games": [{"kind": "coop"}, {"kind": "ffa"}]}, 8)
	_check(four.players() == 4 and four.people_on(PartyRoom.WATCH).size() == 4, "with a co-op level in it four play, the others watch")
	_check(not four.apply({"do": "team", "seat": four.people_on(PartyRoom.WATCH)[0], "team": 3}), "and cannot step in")
	var both: PartyRoom = _room({"games": [{"arena": "a", "kind": "teams", "mode": "t", "solo": {"arena": "a", "kind": "ffa", "mode": "f"}}, {"arena": "b", "kind": "teams", "mode": "x"}]}, 1)
	_check(both.kind() == "ffa" and both.played().size() == 1 and both.played()[0]["mode"] == "f", "one person plays the solo version, where there is one")
	both.apply({"do": "bot", "team": 1, "step": 1})
	_check(both.kind() == "teams" and both.played()[0]["mode"] == "t", "against a bot it is a team series")
	both.apply({"do": "bot", "team": 1, "step": -1})
	both.apply({"do": "join", "seat": 2})
	_check(both.kind() == "teams" and both.played()[0]["mode"] == "t" and not both.played()[0].has("solo"), "a second one makes it teams")
	both.apply({"do": "leave", "seat": 2})
	_check(both.kind() == "ffa", "and back")
	_check(PartyRoom.clean_code(" ab-c 234 ") == "ABC234" and PartyRoom.clean_code("ABC10O") == "" and PartyRoom.clean_code("ABC") == "", "codes are read kindly, but only real ones")
	_check(PartyRoom.clean_code(PartyRoom.new_code()) != "", "a new code is a real one")
	_check(room.apply({"do": "finished"}) and room.phase == PartyRoom.Phase.LOBBY, "otherwise back to the room")
	var empty: PartyRoom = _room({"games": []}, 1)
	_check(empty.why_not() == "games" and not empty.apply({"do": "start", "seat": 1}), "nothing to play, no start")
	_teams()
	_hosts()


## T-713: four teams of two and a bench.
func _teams() -> void:
	var room: PartyRoom = _room({}, 8)
	_check([1, 2, 3, 4].all(func(t: int) -> bool: return room.people_on(t).size() == 2), "eight people fill four teams of two")
	_check(not room.apply({"do": "team", "seat": 1, "team": 1}) and room.members[1]["team"] == 2, "a third one does not fit")
	_check(room.apply({"do": "team", "seat": room.people_on(1)[0], "team": 0}) and room.apply({"do": "team", "seat": 1, "team": 1}) and room.people_on(2).size() == 1, "after one goes to watch, there is room")
	for bad: int in [-1, 5, 99]:
		_check(not room.apply({"do": "team", "seat": 1, "team": bad}), "no team %d" % bad)
	var swap: PartyRoom = _room({"bots": 7}, 1)
	_check(_count(swap, 3) == 2 and swap.apply({"do": "team", "seat": 1, "team": 3}) and _count(swap, 3) == 2 and swap.bots_on(2) == 2, "in a full team a bot changes places")
	var lone: PartyRoom = _room({}, 2)
	lone.apply({"do": "team", "seat": 2, "team": 2})
	_check(lone.why_not() == "sides" and not lone.apply({"do": "start", "seat": 1}), "everyone on one team: no game")
	lone.apply({"do": "team", "seat": 1, "team": 0})
	lone.apply({"do": "team", "seat": 2, "team": 0})
	_check(lone.why_not() == "players", "everyone watching: no game")
	var flags: PartyRoom = _room({"bots": 3, "games": [{"kind": "teams", "mode": "flag", "two_sides": true}, {"kind": "teams", "mode": "fight"}]}, 2)
	_check(flags.sides().size() == 4 and flags.played().size() == 1 and flags.played()[0]["mode"] == "fight", "with more than two teams the games for two sides are left out")
	flags.apply({"do": "rules", "rules": {"games": [{"kind": "teams", "mode": "flag", "two_sides": true}]}})
	_check(flags.team_limit() == 2 and flags.sides() == [1, 2] and flags.why_not().is_empty() and not flags.apply({"do": "team", "seat": 1, "team": 4}), "only such games: two teams, nobody left on the others")
	var shut: PartyRoom = _room({}, 1)
	_check(shut.apply({"do": "lock", "on": true}) and not shut.apply({"do": "join", "seat": 2}) and shut.apply({"do": "lock", "on": false}) and shut.apply({"do": "join", "seat": 2}), "a locked room lets nobody in")
	shut.apply({"do": "title", "title": "  一起玩\n吧這是一個非常非常非常非常長的名字 "})
	_check(shut.title.begins_with("一起玩 吧") and shut.title.length() <= PartyRoom.NAME_LENGTH, "a name on one line, not too long")


## T-718: who made the room is its host until they leave it, then whoever came next.
func _hosts() -> void:
	var room: PartyRoom = _room({"bots": 2}, 0)
	_check(room.host() == 0, "bots alone have no host")
	for seat: int in [3, 1, 2]:
		room.apply({"do": "join", "seat": seat})
	_check(room.host() == 3, "the first one in is the host, whatever the seat")
	room.apply({"do": "leave", "seat": 2})
	room.apply({"do": "team", "seat": 3, "team": 0})
	_check(room.host() == 3, "still, when others leave or they only watch")
	room.apply({"do": "join", "seat": 2})
	room.apply({"do": "leave", "seat": 3})
	_check(room.host() == 1 and room.apply({"do": "join", "seat": 3}) and room.host() == 1, "then the one who came next, and coming back does not take it back")
	var copy: PartyRoom = PartyRoom.new()
	room.apply({"do": "leave", "seat": 1})
	copy.restore(JSON.parse_string(JSON.stringify(room.state())))
	_check(room.host() == 2 and copy.host() == 2, "a copy knows the host")
	copy.restore({"host": 7, "members": [{"seat": 4, "team": 1}]})
	_check(copy.host() == 4, "a host who is not there is replaced")
	room.apply({"do": "clear"})
	_check(room.host() == 0, "an empty room has none")


func _nonsense() -> void:
	var room: PartyRoom = _room({}, 0)
	for bad: Dictionary in [{}, {"do": "fly"}, {"do": "join", "seat": 0}, {"do": "join", "seat": 9}, {"do": "leave", "seat": 4},
			{"do": "finished"}, {"do": "start", "seat": 0}, {"do": "start", "seat": 1}, {"do": "team", "seat": 5, "team": 1}, {"do": "bot", "team": 0},
			{"do": "bot", "team": 5}, {"do": "bot", "team": 1, "step": 0}, {"do": "bot", "team": 1, "step": -1}] as Array[Dictionary]:
		_check(not room.apply(bad), "refused: %s" % bad)
	room.apply({"do": "rules", "rules": {"bots": 999, "epic": "yes", "games": "all", "length": NAN, "unknown": 1}})
	_check(int(room.rules["bots"]) == 8 and room.rules["epic"] == false and room.games().is_empty() and room.rules["length"] == 0 and not room.rules.has("unknown"), "rules of a wrong kind are not taken")
	room.apply({"do": "rules", "rules": {"bots": -5, "length": -3}})
	_check(int(room.rules["bots"]) == 0 and room.rules["length"] == 0, "no negative numbers")
	room.apply({"do": "join", "seat": 1})
	_check(not room.apply({"do": "join", "seat": 1}), "a seat is taken once")
	room.restore({"phase": 77, "members": [3, {"seat": 50}, {"seat": 2, "team": 1}, {"seat": 3, "team": 1}, {"seat": 4, "team": 1}], "bots": [2, "x", 9, null], "rules": 5})
	_check(room.members.keys() == [2, 3, 4] and room.phase == PartyRoom.Phase.PLAY and [1, 2, 3, 4].all(func(t: int) -> bool: return _count(room, t) <= 2), "a broken state is cleaned")


## The physics of a match run here until someone from another device is in the room.
func _where() -> void:
	var service: RoomService = RoomService.new()
	service.local = {1: &"kb:a"}
	service.take_state(_room({"bots": 3}, 1).state())
	_check(service.room.members.size() == 1 and not service.needs_server(), "one person with bots plays on this device")
	service.take_state(_room({}, 2).state())
	_check(service.needs_server(), "someone from another device brings in the server")
	service.local[2] = &"pad:0"
	_check(not service.needs_server(), "two on the same device need no server")
	service.free()


func _json() -> void:
	var room: PartyRoom = _room({"epic": true, "bots": 3, "length": 5}, 3)
	room.apply({"do": "team", "seat": 2, "team": 0})
	room.apply({"do": "title", "title": "測試"})
	room.apply({"do": "lock", "on": true})
	room.code = PartyRoom.new_code()
	var copy: PartyRoom = PartyRoom.new()
	copy.restore(JSON.parse_string(JSON.stringify(room.state())))
	_check(JSON.stringify(copy.state()) == JSON.stringify(room.state()), "a room is the same after a trip through JSON")
	_check(copy.apply({"do": "start", "seat": 1}) and copy.phase == PartyRoom.Phase.PLAY, "and goes on from there")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)
