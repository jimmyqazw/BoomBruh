class_name PartyRoom
extends RefCounted
## A room and its rules of play (T-708; four teams of two since T-713): who is in it and on which team, what will be
## played, and whether it is played now. The host (whoever made it) starts it.
##   LOBBY (joining, teams, characters, computer players) → PLAY (series after series, or co-op levels) → LOBBY
## `code` is what others type to come in (T-710); a locked room lets nobody else in.
## Everything that changes a room is a command, a plain Dictionary given to apply(); state() is plain data that JSON
## can carry and restore() reads back. So this is what a server will run: today RoomService keeps one on this device.
## No screen, device or file is touched here.
##   room.apply({"do": "join", "seat": 1, "character": "teddy_bear"})    room.apply({"do": "start", "seat": 1})
##   room.apply({"do": "team", "seat": 1, "team": 3})                    room.apply({"do": "bot", "team": 2, "step": 1})

enum Phase { LOBBY, PLAY }

const MAX_MEMBERS: int = 8
const MAX_COOP: int = 4
## Teams are numbered as in TeamManager (1 blue, 2 red, 3 green, 4 yellow); 0 watches.
const TEAMS: int = 4
const TEAM_SIZE: int = 2
const WATCHERS: int = 4
const WATCH: int = 0
## People go to the emptiest team, the first of these when several are; computer players fill from the other end.
const TEAM_ORDER: Array[int] = [2, 1, 4, 3]
const BOT_ORDER: Array[int] = [1, 4, 3, 2]
const NAME_LENGTH: int = 16
## The room's rules and what they are at first. `games` is the list in PlaylistManager's format; `length` the best of
## (teams), `points` the points to win (free-for-all), 0 for the usual. A game's `kind` is coop, teams or ffa (without
## one it is the room's), its `solo` the version for one person alone, and `two_sides` says it cannot take a third team.
## `bots` is how many computer players there are in all; where they stand is in `bots` of the room.
const RULES: Dictionary = {"kind": "teams", "title": "", "games": [], "bots": 0, "shuffle": true, "epic": false, "length": 0, "points": 0}

## Letters and digits that are not mistaken for each other.
const CODE_LETTERS: String = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const CODE_LENGTH: int = 6

var phase: Phase = Phase.LOBBY
var code: String = ""
## Co-op and mixed rooms: which of the games is played now.
var at: int = 0
## What the host calls the room; "" for the usual.
var title: String = ""
var locked: bool = false
## Computer players on team 1, 2, 3 and 4.
var bots: Array[int] = [0, 0, 0, 0]
## Seat -> {seat, profile, name, character, team}, in the order they came. `name` is only used by people from other
## devices, whose profile is not here.
var members: Dictionary[int, Dictionary] = {}
## The seat of the host, 0 in an empty room: the first one in; when they leave, the one who came next.
var _host: int = 0
var rules: Dictionary = RULES.duplicate(true)
## Counts the starts, so a series that begins again is a change too.
var round_number: int = 0


## True when the command was allowed and changed the room.
func apply(command: Dictionary) -> bool:
	var seat: int = int(command.get("seat", 0))
	var member: Dictionary = members.get(seat, {})
	match str(command.get("do", "")):
		"join":
			if not member.is_empty() or seat < 1 or seat > MAX_MEMBERS or phase != Phase.LOBBY or locked:
				return false
			var side: int = _place_for_one()
			if side < 0:
				return false
			members[seat] = {"seat": seat, "profile": str(command.get("profile", "")), "name": str(command.get("name", "")), "character": str(command.get("character", "")),
				"team": side}
			_settle_host()
		"leave":
			if member.is_empty():
				return false
			var side: int = int(member["team"])
			members.erase(seat)
			_settle_host()
			# In the middle of an online match (T-724) a computer player takes the place.
			if bool(command.get("stand_in", false)) and side != WATCH and not coop_only():
				bots[side - 1] = mini(bots[side - 1] + 1, TEAM_SIZE)
				_count_bots()
		"clear":
			members.clear()
			_settle_host()
			phase = Phase.LOBBY
			locked = false
			title = ""
		"character":
			if member.is_empty() or phase != Phase.LOBBY:
				return false
			member["character"] = str(command.get("character", member["character"]))
			member["profile"] = str(command.get("profile", member["profile"]))
			member["name"] = str(command.get("name", member["name"]))
		"team":
			if member.is_empty() or phase != Phase.LOBBY or not _move(member, int(command.get("team", -1))):
				return false
		"bot":
			var team: int = int(command.get("team", 0))
			var step: int = signi(int(command.get("step", 1)))
			if phase != Phase.LOBBY or team < 1 or team > team_limit() or coop_only() or step == 0 \
					or (step > 0 and room_on(team) <= 0) or (step < 0 and bots[team - 1] <= 0):
				return false
			bots[team - 1] += step
			_count_bots()
		"rules":
			if phase != Phase.LOBBY:
				return false
			_set_rules(command.get("rules", {}))
			at = 0
		"lock":
			if locked == bool(command.get("on", true)):
				return false
			locked = bool(command.get("on", true))
		"title":
			title = clean_title(command.get("title", ""))
		"start":
			if phase != Phase.LOBBY or member.is_empty() or seat != host() or not why_not().is_empty():
				return false
			phase = Phase.PLAY
			at = 0
			_shuffle_mixed()
			round_number += 1
		"finished":
			# again: the same once more, with `next` the co-op level after it. Otherwise back to joining.
			if phase != Phase.PLAY:
				return false
			if bool(command.get("again", false)) and why_not().is_empty():
				if bool(command.get("next", false)) and has_next():
					at = (at + 1) % played().size()
					if at == 0:
						_shuffle_mixed()
				round_number += 1
			else:
				phase = Phase.LOBBY
				at = 0
		_:
			return false
	return true


func games() -> Array:
	return rules.get("games", []) as Array


## Co-op plays one level at a time: is there one after this? A mixed room (T-711) goes round and round.
func has_next() -> bool:
	if kind() == "mixed":
		return played().size() > 1
	return kind() == "coop" and at + 1 < played().size()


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


static func clean_title(text: Variant) -> String:
	return str(text).replace("\n", " ").strip_edges().left(NAME_LENGTH) if text is String else ""


## People who may play at once; everyone else watches.
func limit() -> int:
	return MAX_COOP if games().any(func(game: Dictionary) -> bool: return str(game.get("kind", rules["kind"])) == "coop") else MAX_MEMBERS


## The one who starts the game, 0 in an empty room. Always a person: computer players are no members.
func host() -> int:
	return _host


## The host stays the host while in the room, whoever else comes with a lower seat.
func _settle_host() -> void:
	if not members.has(_host):
		_host = int(members.keys()[0]) if not members.is_empty() else 0


## The seats on a team (WATCH for those who watch), lowest first.
func people_on(team: int) -> Array[int]:
	var out: Array[int] = []
	for seat: int in members:
		if int(members[seat]["team"]) == team:
			out.append(seat)
	out.sort()
	return out


## Computer players stay away from co-op.
func bots_on(team: int) -> int:
	return bots[team - 1] if team >= 1 and team <= TEAMS and not coop_only() else 0


func bot_total() -> int:
	var sum: int = 0
	for team: int in range(1, TEAMS + 1):
		sum += bots_on(team)
	return sum


## Free places on a team, or among those who watch.
func room_on(team: int) -> int:
	if team == WATCH:
		return WATCHERS - people_on(WATCH).size()
	return TEAM_SIZE - people_on(team).size() - bots_on(team) if team >= 1 and team <= team_limit() else 0


## Two when nothing in the list can take a third team, else all four.
func team_limit() -> int:
	return 2 if not games().is_empty() and games().all(func(game: Dictionary) -> bool: return bool(game.get("two_sides", false))) else TEAMS


## The teams someone (a computer player too) plays on, in order.
func sides() -> Array[int]:
	var out: Array[int] = []
	for team: int in range(1, TEAMS + 1):
		if not people_on(team).is_empty() or bots_on(team) > 0:
			out.append(team)
	return out


func players() -> int:
	return members.size() - people_on(WATCH).size()


func coop_only() -> bool:
	return kind_in(games(), str(rules["kind"])) == "coop"


## One person at most and nobody else, no computer player either: games are played in their `solo` version. With any
## opponent it is a team series of the chosen length (T-718).
func alone() -> bool:
	return players() <= 1 and sides().size() <= 1 and range(1, TEAMS + 1).all(func(team: int) -> bool: return people_on(team).size() + bots_on(team) <= 1)


## The games as they are played with those in the room now. Left out: team games while there is one side only, and
## games for two sides (flags, goals) while there are more.
func played() -> Array[Dictionary]:
	var count: int = sides().size()
	return versions(games(), alone()).filter(func(game: Dictionary) -> bool:
		return str(game.get("kind", rules["kind"])) != "teams" or count == 2 or (count > 2 and not bool(game.get("two_sides", false))))


## Why it cannot start: "games" (none chosen), "players" (nobody plays), "sides" (nothing can be played with these
## teams); "" when it can.
func why_not() -> String:
	if games().is_empty():
		return "games"
	if players() == 0:
		return "players"
	return "sides" if played().is_empty() else ""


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
	return {"code": code, "title": title, "locked": locked, "at": at, "phase": int(phase), "host": _host, "members": people, "bots": bots.duplicate(),
		"rules": rules.duplicate(true), "round": round_number}


## Takes over a state() (one from a server, through JSON). Wrong or missing parts fall back to an empty room's.
func restore(from: Dictionary) -> void:
	phase = clampi(int(from.get("phase", 0)), 0, Phase.PLAY) as Phase
	members.clear()
	for item: Variant in from.get("members", []) as Array:
		if item is Dictionary and int((item as Dictionary).get("seat", 0)) in range(1, MAX_MEMBERS + 1):
			var seat: int = int(item["seat"])
			members[seat] = {"seat": seat, "profile": str(item.get("profile", "")), "name": str(item.get("name", "")), "character": str(item.get("character", "")),
				"team": clampi(int(item.get("team", WATCH)), WATCH, TEAMS)}
	_host = int(from.get("host", 0)) if from.get("host") is int or from.get("host") is float else 0
	_settle_host()
	rules = RULES.duplicate(true)
	_set_rules(from.get("rules", {}))
	var stand: Variant = from.get("bots")
	if stand is Array and (stand as Array).size() == TEAMS:
		for i: int in TEAMS:
			bots[i] = clampi(int(stand[i]), 0, TEAM_SIZE) if stand[i] is float or stand[i] is int else 0
	_settle()
	round_number = maxi(int(from.get("round", 0)), 0)
	code = clean_code(str(from.get("code", "")))
	title = clean_title(from.get("title", ""))
	locked = bool(from.get("locked", false))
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
	if given.has("bots"):
		_deal_bots(int(rules["bots"]))
	_settle()


## Spreads `count` computer players over the free places.
func _deal_bots(count: int) -> void:
	bots.assign([0, 0, 0, 0])
	for i: int in clampi(count, 0, TEAMS * TEAM_SIZE):
		var best: int = 0
		for team: int in BOT_ORDER:
			var free: int = TEAM_SIZE - people_on(team).size() - bots[team - 1] if team <= team_limit() else 0
			if free > 0 and (best == 0 or free > TEAM_SIZE - people_on(best).size() - bots[best - 1]):
				best = team
		if best == 0:
			break
		bots[best - 1] += 1


## After new rules: nobody on a team that is closed now or over the limit, no computer player without a place.
func _settle() -> void:
	var homeless: Array[int] = []
	var playing: int = 0
	var each: Array = members.keys()
	each.sort()
	for seat: int in each:
		var team: int = int(members[seat]["team"])
		if team == WATCH:
			continue
		playing += 1
		if team > team_limit() or playing > limit() or people_on(team).find(seat) >= TEAM_SIZE:
			homeless.append(seat)
	for i: int in TEAMS:
		bots[i] = clampi(bots[i], 0, maxi(TEAM_SIZE - people_on(i + 1).size(), 0)) if i < team_limit() else 0
	for seat: int in homeless:
		members[seat]["team"] = WATCH
	for seat: int in homeless:
		var side: int = _place_for_one()
		if side > 0:
			members[seat]["team"] = side
	_count_bots()


func _count_bots() -> void:
	rules["bots"] = bots.reduce(func(sum: int, one: int) -> int: return sum + one, 0)


## Where a newcomer goes: the emptiest open team, else a computer player's place, else to those who watch; -1 when
## the room is full.
func _place_for_one() -> int:
	if players() < limit():
		var best: int = 0
		for team: int in TEAM_ORDER:
			if room_on(team) > 0 and (best == 0 or room_on(team) > room_on(best) \
					or (room_on(team) == room_on(best) and people_on(team).size() < people_on(best).size())):
				best = team
		if best > 0:
			return best
		for team: int in TEAM_ORDER:
			if team <= team_limit() and bots_on(team) > 0 and (best == 0 or people_on(team).size() < people_on(best).size()):
				best = team
		if best > 0:
			bots[best - 1] -= 1
			_count_bots()
			return best
	return WATCH if room_on(WATCH) > 0 else -1


## To another team, or to those who watch. In a full team a computer player gives up its place and takes the one left.
func _move(member: Dictionary, to: int) -> bool:
	var from: int = int(member["team"])
	if to == from or to < WATCH or to > team_limit() or (from == WATCH and players() >= limit()):
		return false
	if room_on(to) <= 0:
		if bots_on(to) <= 0:
			return false
		bots[to - 1] -= 1
		if from != WATCH:
			bots[from - 1] += 1
		_count_bots()
	member["team"] = to
	return true


## A series shuffles its own list; a mixed room is played from here, so its order is made here.
func _shuffle_mixed() -> void:
	if kind() == "mixed" and bool(rules["shuffle"]):
		games().shuffle()
