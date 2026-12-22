class_name PartyRoom
extends RefCounted
## A room and its rules of play (T-708; the original's flow since T-709): who is in it, what will be played, and
## whether it is played now. Everyone who joined says ready and the game starts, as in the original's join screen.
##   LOBBY (joining, teams, characters, ready) → PLAY (series after series, or co-op levels) → LOBBY
## `code` is what others type to come in (T-710).
## Everything that changes a room is a command, a plain Dictionary given to apply(); state() is plain data that JSON
## can carry and restore() reads back. So this is what a server will run: today RoomService keeps one on this device.
## No screen, device or file is touched here.
##   room.apply({"do": "join", "seat": 1, "character": "teddy_bear"})    room.apply({"do": "ready", "seat": 1, "on": true})

enum Phase { LOBBY, PLAY }

const MAX_MEMBERS: int = 8
const MAX_COOP: int = 4
## The room's rules and what they are at first. `games` is the list in PlaylistManager's format; `length` the best of
## (teams), `points` the points to win (free-for-all), 0 for the usual. A game's `kind` is coop, teams or ffa (without
## one it is the room's), and its `solo` the version for one person alone.
const RULES: Dictionary = {"kind": "teams", "title": "", "games": [], "bots": 0, "shuffle": true, "epic": false, "length": 0, "points": 0}

## Letters and digits that are not mistaken for each other.
const CODE_LETTERS: String = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const CODE_LENGTH: int = 6

var phase: Phase = Phase.LOBBY
var code: String = ""
## Co-op and mixed rooms: which of the games is played now.
var at: int = 0
## Seat -> {seat, profile, character, team, ready}.
var members: Dictionary[int, Dictionary] = {}
var rules: Dictionary = RULES.duplicate(true)
## Counts the starts, so a series that begins again is a change too.
var round_number: int = 0


## True when the command was allowed and changed the room.
func apply(command: Dictionary) -> bool:
	var seat: int = int(command.get("seat", 0))
	var member: Dictionary = members.get(seat, {})
	match str(command.get("do", "")):
		"join":
			if not member.is_empty() or seat < 1 or seat > MAX_MEMBERS or phase != Phase.LOBBY or members.size() >= limit():
				return false
			members[seat] = {"seat": seat, "profile": str(command.get("profile", "")), "character": str(command.get("character", "")),
				"team": clampi(int(command.get("team", 0)), 1, 2) if int(command.get("team", 0)) > 0 else _smaller_team(), "ready": false}
			_fit_bots()
		"leave":
			if member.is_empty():
				return false
			members.erase(seat)
			_start_if_ready()
		"clear":
			members.clear()
			phase = Phase.LOBBY
		"character":
			if member.is_empty() or bool(member["ready"]) or phase != Phase.LOBBY:
				return false
			member["character"] = str(command.get("character", member["character"]))
			member["profile"] = str(command.get("profile", member["profile"]))
		"team":
			if member.is_empty() or bool(member["ready"]) or phase != Phase.LOBBY:
				return false
			member["team"] = clampi(int(command.get("team", 1)), 1, 2)
		"rules":
			if phase != Phase.LOBBY:
				return false
			_set_rules(command.get("rules", {}))
			at = 0
		"ready":
			if member.is_empty() or phase != Phase.LOBBY or bool(member["ready"]) == bool(command.get("on", true)):
				return false
			member["ready"] = bool(command.get("on", true))
			_start_if_ready()
		"finished":
			# again: the same once more, with `next` the co-op level after it. Otherwise back to joining.
			if phase != Phase.PLAY:
				return false
			if bool(command.get("again", false)) and not members.is_empty():
				if bool(command.get("next", false)) and has_next():
					at = (at + 1) % games().size()
					if at == 0:
						_shuffle_mixed()
				round_number += 1
			else:
				phase = Phase.LOBBY
				at = 0
				for each: int in members:
					members[each]["ready"] = false
		_:
			return false
	return true


func games() -> Array:
	return rules.get("games", []) as Array


## Co-op plays one level at a time: is there one after this? A mixed room (T-711) goes round and round.
func has_next() -> bool:
	if kind() == "mixed":
		return games().size() > 1
	return kind() == "coop" and at + 1 < games().size()


## What is typed becomes a code: capitals, nothing else than its letters; "" when it cannot be one.
static func clean_code(text: String) -> String:
	var out: String = text.strip_edges().to_upper().replace(" ", "").replace("-", "")
	if out.length() != CODE_LENGTH:
		return ""
	for letter: String in out:
		if not CODE_LETTERS.contains(letter):
			return ""
	return out


static func new_code() -> String:
	var out: String = ""
	for i: int in CODE_LENGTH:
		out += CODE_LETTERS[randi_range(0, CODE_LETTERS.length() - 1)]
	return out


func limit() -> int:
	return MAX_COOP if has_kind("coop") else MAX_MEMBERS


## One person (or nobody yet): games are played in their `solo` version. More: in teams (T-712). Computer players do
## not count.
func alone() -> bool:
	return members.size() <= 1


## The games as they are played with the people in the room now.
func played() -> Array[Dictionary]:
	return versions(games(), alone())


static func versions(list: Array, solo: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for game: Dictionary in list:
		var it: Dictionary = (game["solo"] if solo and game.get("solo") is Dictionary else game).duplicate(true)
		it.erase("solo")
		out.append(it)
	return out


## The one kind of all these games, "mixed" for several: those are played one by one, each with its own result.
static func kind_in(list: Array, fallback: String = "teams") -> String:
	var found: String = ""
	for game: Dictionary in list:
		var one: String = str(game.get("kind", fallback))
		if not found.is_empty() and found != one:
			return "mixed"
		found = one
	return found if not found.is_empty() else fallback


func kind() -> String:
	return kind_in(played(), str(rules["kind"]))


## Is this kind of game among those played with the people here now?
func has_kind(which: String) -> bool:
	return played().any(func(game: Dictionary) -> bool: return str(game.get("kind", rules["kind"])) == which)


## The whole room as plain data (JSON-safe: string keys only).
func state() -> Dictionary:
	var people: Array = []
	for seat: int in members:
		people.append(members[seat].duplicate())
	return {"code": code, "at": at, "phase": int(phase), "members": people, "rules": rules.duplicate(true), "round": round_number}


## Takes over a state() (one from a server, through JSON). Wrong or missing parts fall back to an empty room's.
func restore(from: Dictionary) -> void:
	phase = clampi(int(from.get("phase", 0)), 0, Phase.PLAY) as Phase
	members.clear()
	for item: Variant in from.get("members", []) as Array:
		if item is Dictionary and int((item as Dictionary).get("seat", 0)) in range(1, MAX_MEMBERS + 1):
			var seat: int = int(item["seat"])
			members[seat] = {"seat": seat, "profile": str(item.get("profile", "")), "character": str(item.get("character", "")),
				"team": clampi(int(item.get("team", 1)), 1, 2), "ready": bool(item.get("ready", false))}
	rules = RULES.duplicate(true)
	_set_rules(from.get("rules", {}))
	round_number = maxi(int(from.get("round", 0)), 0)
	code = clean_code(str(from.get("code", "")))
	at = clampi(int(from.get("at", 0)), 0, maxi(games().size() - 1, 0))


## Only known rules, each of its own type.
func _set_rules(what: Variant) -> void:
	if not what is Dictionary:
		return
	var given: Dictionary = what
	for key: String in RULES:
		if not given.has(key):
			continue
		var value: Variant = given[key]
		match typeof(RULES[key]):
			TYPE_ARRAY:
				var list: Array[Dictionary] = []
				if value is Array:
					for game: Variant in value:
						if game is Dictionary:
							list.append((game as Dictionary).duplicate(true))
				rules[key] = list
			TYPE_BOOL:
				rules[key] = bool(value) if value is bool else rules[key]
			TYPE_INT:
				rules[key] = maxi(int(value), 0) if value is int or (value is float and is_finite(value)) else rules[key]
			_:
				rules[key] = str(value)
	_fit_bots()


func _fit_bots() -> void:
	rules["bots"] = clampi(int(rules["bots"]), 0, MAX_MEMBERS - members.size())


func _smaller_team() -> int:
	var blue: int = 0
	for seat: int in members:
		blue += 1 if int(members[seat]["team"]) == 1 else -1
	return 1 if blue <= 0 else 2


func _start_if_ready() -> void:
	if phase != Phase.LOBBY or members.is_empty() or games().is_empty():
		return
	for seat: int in members:
		if not bool(members[seat]["ready"]):
			return
	phase = Phase.PLAY
	_shuffle_mixed()
	round_number += 1


## A series shuffles its own list; a mixed room is played from here, so its order is made here.
func _shuffle_mixed() -> void:
	if kind() == "mixed" and bool(rules["shuffle"]):
		games().shuffle()
