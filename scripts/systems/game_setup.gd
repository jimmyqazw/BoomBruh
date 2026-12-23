class_name GameSetup
extends RefCounted
## What to play (T-703): the menus fill one in, GameSession plays it. All choices come from data: the playlists in
## config/playlists/ (a new JSON adds a list) and every arena's matches in config/arena_modes.json (a new arena or
## match adds a card). Each choice is sorted into co-op, teams or free-for-all by the rule it builds, not by name.
##   var all := GameSetup.choices(GameSetup.TEAMS)     setup.use(all[0])

const COOP: StringName = &"coop"
const TEAMS: StringName = &"teams"
const FFA: StringName = &"ffa"
const KINDS: Array[StringName] = [COOP, TEAMS, FFA]
## A room with games of more than one kind (T-711): they are played one by one, each with its own result.
const MIXED: StringName = &"mixed"
const PLAYLIST_FOLDER: String = "res://config/playlists/"
## Bots that fill a game by default, so a single player has company.
const DEFAULT_BOTS: Dictionary[StringName, int] = {COOP: 0, TEAMS: 3, FFA: 3}

## Games in PlaylistManager's format: mode, arena, team_mode, rule, options.
var games: Array[Dictionary] = []
var series: StringName = TEAMS
var shuffle: bool = false
var epic: bool = false
## Best of this many games (teams) or points to win (free-for-all); 0 takes the original's 7 and 24.
var length: int = 0
## Co-op: another level comes after this one, so its result offers it.
var has_next: bool = false
## One game out of a MIXED room: going on means the next game, of whatever kind.
var mixed: bool = false
var title: String = ""
## Who plays: {seat, device, profile} for each person (profile "" is a guest).
var players: Array[Dictionary] = []
var bots: int = 0
## Teams picked in a room: which of them each bot plays on, and the colour (TeamManager.looks) each goes by.
var bot_sides: Array[int] = []
var looks: Array[int] = []


## Takes a choice from choices().
func use(choice: Dictionary) -> void:
	games.assign(choice.get("games", []))
	series = StringName(str(choice.get("kind", TEAMS)))
	shuffle = bool(choice.get("shuffle", false))
	title = str(choice.get("title", ""))
	bots = DEFAULT_BOTS.get(series, 0)


func is_valid() -> bool:
	return not games.is_empty() and not players.is_empty()


## Everything that can be played as `kind`: the playlists of that kind first, then each arena's own matches.
## A choice: {kind, title, subtitle, arena (for its picture), games, shuffle, playlist (path or "")}.
static func choices(kind: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for path: String in _playlists():
		var data: Dictionary = _read(path)
		var list_kind: StringName = StringName(str(data.get("series", TEAMS)))
		var usable: Array[Dictionary] = _usable(data.get("games", []))
		if usable.is_empty():
			continue
		if list_kind == COOP:
			# Each co-op level is played on its own, as in the original's co-op screen.
			if kind != COOP:
				continue
			for game: Dictionary in usable:
				var rule: GameModeRule = PlaylistManager.build_rule(game)
				out.append(_choice(COOP, str(game.get("title", rule.display_name if rule != null else "")),
					_arena_title(game), [game], path))
		elif list_kind == kind:
			var choice: Dictionary = _choice(kind, str(data.get("title", path.get_file().get_basename())),
				"%d 場比賽輪流" % usable.size(), usable, path)
			choice["arena"] = str(usable[0].get("arena", ""))
			choice["shuffle"] = bool(data.get("shuffle", true))
			out.append(choice)
	for entry: ArenaEntry in ContentCatalog.arenas():
		for match: Dictionary in ArenaModes.matches(entry.arena_id):
			var game: Dictionary = match.duplicate(true)
			game["arena"] = String(entry.arena_id)
			if kind_of(game) == kind:
				out.append(_choice(kind, str(game.get("title", "")), entry.title(), [game], ""))
	return out


## The modes that can be ticked for `kind` (T-706): one per game title, each with every arena it is played on.
## {title, goal, games: [one game per arena]}. Built from the same data as choices(), so a new arena, match or
## co-op level appears here without code.
static func modes(kind: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var at: Dictionary[String, int] = {}
	for choice: Dictionary in choices(kind):
		if (choice["games"] as Array).size() != 1:
			continue
		var game: Dictionary = (choice["games"] as Array)[0]
		var key: String = str(choice["title"])
		if not at.has(key):
			at[key] = out.size()
			out.append({"title": key, "goal": str(game.get("goal", "")), "games": [] as Array[Dictionary]})
		var entry: Dictionary = out[at[key]]
		if str(entry["goal"]).is_empty():
			entry["goal"] = str(game.get("goal", ""))
		var known: bool = false
		for other: Dictionary in entry["games"]:
			known = known or str(other.get("arena", "")) == str(game.get("arena", ""))
		if not known:
			(entry["games"] as Array[Dictionary]).append(game)
	return out


## Every mode once, by its title (T-712): {title, goal, solo_goal, games: [one per arena]}. A game that is played both
## ways carries its free-for-all version as `solo`; PartyRoom takes that one when a single person plays. A mode with
## one version only (flags and goals need two sides, survival is co-op) is played that way by any number.
static func all_modes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for kind: StringName in [TEAMS, FFA, COOP]:
		for mode: Dictionary in modes(kind):
			var same: Array = out.filter(func(m: Dictionary) -> bool: return m["title"] == mode["title"])
			var into: Dictionary = same[0] if not same.is_empty() else {"title": mode["title"], "goal": mode["goal"], "solo_goal": "", "games": [] as Array[Dictionary]}
			if same.is_empty():
				out.append(into)
			elif kind == FFA:
				into["solo_goal"] = mode["goal"]
			for game: Dictionary in mode["games"]:
				game["kind"] = String(kind)
				if kind == TEAMS and two_sided(game):
					game["two_sides"] = true
				var both: Variant = _game_on(into, StringName(str(game["arena"])))
				if both == null:
					(into["games"] as Array[Dictionary]).append(game)
				elif kind == FFA:
					(both as Dictionary)["solo"] = game
	return out


## What a room in PLAY plays (T-708): the people in it decide between free-for-all and teams (T-712).
static func from_room(room: PartyRoom) -> GameSetup:
	var setup: GameSetup = GameSetup.new()
	setup.series = StringName(room.kind())
	setup.games.assign(room.played())
	if setup.series == COOP or setup.series == MIXED:
		# One game at a time; its result offers the next.
		setup.games.assign(room.played().slice(room.at, room.at + 1))
		setup.has_next = room.has_next()
	setup.length = int(room.rules["points" if setup.series == FFA else "length"])
	if setup.series == MIXED:
		setup.mixed = true
		setup.length = 1
		if not setup.games.is_empty():
			setup.series = StringName(str(setup.games[0].get("kind", kind_of(setup.games[0]))))
	setup.title = str(room.rules["title"])
	setup.shuffle = bool(room.rules["shuffle"])
	setup.epic = bool(room.rules["epic"])
	setup.bots = 0 if setup.series == COOP else room.bot_total()
	var seats: Array = room.members.keys()
	seats.sort()
	for seat: int in seats:
		if int(room.members[seat]["team"]) != PartyRoom.WATCH:
			setup.players.append(room.members[seat].duplicate())
	if setup.series == TEAMS:
		# Only the teams with someone on them play, numbered from 1; they keep their colours.
		setup.looks = room.sides()
		for player: Dictionary in setup.players:
			player["team"] = setup.looks.find(int(player["team"])) + 1
		for side: int in setup.looks.size():
			for i: int in room.bots_on(setup.looks[side]):
				setup.bot_sides.append(side + 1)
		for game: Dictionary in setup.games:
			var fields: Dictionary = (game.get("rule", {}) as Dictionary).duplicate()
			fields["team_count"] = setup.looks.size()
			game["rule"] = fields
	return setup


func look_of(team: int) -> int:
	return looks[team - 1] if team >= 1 and team <= looks.size() else team


## Flags and goals: each side has its own end of the arena, so a third team has no place.
static func two_sided(game: Dictionary) -> bool:
	var rule: GameModeRule = PlaylistManager.build_rule(game)
	var script: Script = rule.mode_script if rule != null else null
	while script != null:
		if script == CtfMode or script == BallSportsMode:
			return true
		script = script.get_base_script()
	return false


## The games of a room from what was ticked for it ({modes: titles, arenas: ids}): {title, games}; {} when nothing of
## it can be played. `from` saves reading all_modes() again.
static func from_picks(picks: Variant, from: Array[Dictionary] = all_modes()) -> Dictionary:
	if not picks is Dictionary:
		return {}
	var titles: Variant = (picks as Dictionary).get("modes", [])
	var places: Variant = (picks as Dictionary).get("arenas", [])
	if not titles is Array or not places is Array:
		return {}
	var games_made: Array[Dictionary] = []
	for place: Variant in places:
		for mode: Dictionary in from:
			var game: Variant = _game_on(mode, StringName(str(place))) if (titles as Array).has(str(mode["title"])) else null
			if game != null:
				games_made.append((game as Dictionary).duplicate(true))
	if games_made.is_empty():
		return {}
	return {"title": str(games_made[0].get("title", "")) if games_made.size() == 1 else "%d 種玩法" % games_made.size(), "games": games_made}


## The arenas that host at least one of `ticked` modes, in catalog order.
static func arenas_for(ticked: Array[Dictionary]) -> Array[StringName]:
	var out: Array[StringName] = []
	for entry: ArenaEntry in ContentCatalog.arenas():
		for mode: Dictionary in ticked:
			if _game_on(mode, entry.arena_id) != null and not out.has(entry.arena_id):
				out.append(entry.arena_id)
	return out


static func _game_on(mode: Dictionary, arena: StringName) -> Variant:
	for game: Dictionary in mode.get("games", []):
		if StringName(str(game.get("arena", ""))) == arena:
			return game
	return null


## Teams for `bots` computer players next to people who picked teams (1 or 2): each bot joins the smaller side.
static func bot_teams(players: Array[Dictionary], bots: int) -> Array[int]:
	var size: Array[int] = [0, 0, 0]
	for player: Dictionary in players:
		size[clampi(int(player.get("team", 1)), 1, 2)] += 1
	var out: Array[int] = []
	for i: int in maxi(bots, 0):
		var side: int = 1 if size[1] <= size[2] else 2
		size[side] += 1
		out.append(side)
	return out


## co-op, teams or ffa, from the rule the game builds; &"" when it does not build.
static func kind_of(game: Dictionary) -> StringName:
	var rule: GameModeRule = PlaylistManager.build_rule(game)
	if rule == null:
		return &""
	if rule.team_mode and rule.teams() == 1:
		return COOP
	return TEAMS if rule.team_mode else FFA


static func _choice(kind: StringName, choice_title: String, subtitle: String, list: Array[Dictionary], path: String) -> Dictionary:
	return {"kind": kind, "title": choice_title, "subtitle": subtitle, "arena": str(list[0].get("arena", "")),
		"games": list, "shuffle": false, "playlist": path}


static func _arena_title(game: Dictionary) -> String:
	var entry: ArenaEntry = ContentCatalog.arena(StringName(str(game.get("arena", ""))))
	return entry.title() if entry != null else str(game.get("arena", ""))


static func _usable(list: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not list is Array:
		return out
	for game: Variant in list:
		if game is Dictionary and ResourceLoader.exists(str((game as Dictionary).get("mode", ""))) \
				and ArenaRegistry.MAPS.has(StringName(str((game as Dictionary).get("arena", "")))):
			out.append(game)
	return out


static func _playlists() -> Array[String]:
	var out: Array[String] = []
	if not DirAccess.dir_exists_absolute(PLAYLIST_FOLDER):
		return out
	for file: String in DirAccess.get_files_at(PLAYLIST_FOLDER):
		if file.get_extension() == "json":
			out.append(PLAYLIST_FOLDER + file)
	out.sort()
	return out


static func _read(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}
