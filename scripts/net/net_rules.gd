class_name NetRules
extends RefCounted
## What an online room may do (T-723). The server checks everything here again, whatever a client's screen allowed.

## One person alone plays on their own machine (PO 2026-12-23, RoomService.needs_server).
const MIN_PLAYERS: int = 2
const LONGEST_SERIES: int = 99
## Only the host may do these; the rest anyone for their own seat.
const HOST_ONLY: Array[String] = ["bot", "rules", "lock", "title", "start", "next", "again", "back"]
const OWN_SEAT: Array[String] = ["team", "character"]


## Every mode on every arena (T-724), without the versions for one person alone.
static func modes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for mode: Dictionary in GameSetup.all_modes():
		for game: Dictionary in mode["games"]:
			game.erase("solo")
		out.append(mode)
	return out


static func may(command: Dictionary, seat: int, host: int) -> bool:
	var what: String = str(command.get("do", ""))
	if HOST_ONLY.has(what):
		return seat > 0 and seat == host
	return OWN_SEAT.has(what) and seat > 0 and int(command.get("seat", 0)) == seat


## Why an online room cannot start; "" when it can. PartyRoom's reasons, and "people" for fewer than two of them.
static func why_not(room: PartyRoom) -> String:
	return "people" if room.players() < MIN_PLAYERS else room.why_not()


## Room rules from what a client sent. The games are made here from the ticks: a client names modes and arenas, it
## never hands over a file name or a rule. Empty when the ticks make no game.
static func clean_rules(given: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not given is Dictionary:
		return out
	var from: Dictionary = given
	if from.has("picks"):
		var made: Dictionary = GameSetup.from_picks(from["picks"], modes())
		if made.is_empty():
			return out
		out["games"] = made["games"]
		out["title"] = made["title"]
	if from.get("shuffle") is bool:
		out["shuffle"] = from["shuffle"]
	if from.get("length") is int or (from.get("length") is float and is_finite(from["length"])):
		out["length"] = clampi(int(from["length"]), 1, LONGEST_SERIES)
	return out
