class_name AwardCalc
extends RefCounted
## Results maths from BombSquad 1.8.11, kept free of nodes so any screen or test can use it.
## - FFA placement points (_freeforallsession.py get_ffa_point_awards) and series ends
##   (FFA: first past 24 points with no tie at the top; teams: best of 7, first to 4).
## - Awards (multiteamvictory.py): MVP is the best scorer of the series-winning team (teams only);
##   most kills and most deaths take the LAST player tied at the top, as the original's `>=` scan
##   over the score-sorted list does. Most self-kills is the project's extra fun award (needs >= 1).
## - Stars (coopscore.py, coop/gamebutton.py): rating 10 x (1 - (rank - 1) / (total - 1)), 10 when
##   alone; 3 stars from 9.5, 2 from 7.5, 1 above 0.

const TEAM_SERIES_LENGTH: int = 7
const FFA_SERIES_POINTS: int = 24

const MVP: StringName = &"mvp"
const MOST_KILLS: StringName = &"most_kills"
const MOST_DEATHS: StringName = &"most_deaths"
const MOST_SUICIDES: StringName = &"most_suicides"


## Points for 1st, 2nd... place in a free-for-all game by player count.
static func ffa_point_awards(player_count: int) -> Array[int]:
	if player_count <= 1:
		return []
	if player_count == 2:
		return [6]
	if player_count == 3:
		return [6, 3]
	if player_count <= 6:
		return [8, 4, 2]
	return [8, 4, 2, 1]


## Teams grouped by place: the round's winners first, then the rest by score, ties together.
## A free-for-all where everyone ties is one group (a draw).
static func placements(scores: Dictionary, winners: Array[int]) -> Array:
	var groups: Array = []
	if not winners.is_empty():
		groups.append(winners.duplicate())
	var rest: Array[int] = []
	for team: Variant in scores:
		if int(team) not in winners:
			rest.append(int(team))
	rest.sort_custom(func(a: int, b: int) -> bool: return int(scores[a]) > int(scores[b]))
	for team: int in rest:
		var last: Array = groups.back() if not groups.is_empty() else []
		if groups.size() > (1 if not winners.is_empty() else 0) and int(scores[last[0]]) == int(scores[team]):
			last.append(team)
		else:
			groups.append([team])
	return groups


## Series points earned by each team for one game. Draws (fewer than two places) give nothing.
static func game_points(ffa: bool, player_count: int, scores: Dictionary, winners: Array[int]) -> Dictionary:
	var points: Dictionary = {}
	if not ffa:
		if winners.size() == 1:
			points[winners[0]] = 1
		return points
	var groups: Array = placements(scores, winners)
	if player_count > 1 and groups.size() < 2:
		return points
	var table: Array[int] = ffa_point_awards(player_count)
	for place: int in groups.size():
		for team: Variant in groups[place] as Array:
			points[int(team)] = table[place] if place < table.size() else 0
	return points


## Games a team needs to take the series (best of `length`).
static func team_series_target(length: int = TEAM_SERIES_LENGTH) -> int:
	return (maxi(length, 1) - 1) / 2 + 1


## The series winner, or 0 while it goes on (FFA needs a single leader past the target).
static func series_winner(ffa: bool, totals: Dictionary, target: int) -> int:
	var best: int = 0
	var best_score: int = -1
	var tied: bool = false
	for team: Variant in totals:
		var value: int = int(totals[team])
		if value > best_score:
			best_score = value
			best = int(team)
			tied = false
		elif value == best_score:
			tied = true
	if best_score < target or (ffa and tied) or (not ffa and tied):
		return 0
	return best


## records: Dictionary per player with id, team, score, kills, deaths, suicides.
## Returns [{award, id, value}] in display order.
static func awards(records: Array, winning_team: int, ffa: bool) -> Array[Dictionary]:
	var sorted: Array = records.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("score", 0)) > int(b.get("score", 0)))
	var out: Array[Dictionary] = []
	if not ffa:
		for record: Dictionary in sorted:
			if int(record.get("team", 0)) == winning_team:
				out.append({"award": MVP, "id": int(record.get("id", 0)), "value": int(record.get("score", 0))})
				break
	for pair: Array in [[MOST_KILLS, "kills", 0], [MOST_DEATHS, "deaths", 0], [MOST_SUICIDES, "suicides", 1]]:
		var pick: Dictionary = {}
		var top: int = int(pair[2])
		for record: Dictionary in sorted:
			if int(record.get(pair[1], 0)) >= top:
				top = int(record.get(pair[1], 0))
				pick = record
		if not pick.is_empty():
			out.append({"award": pair[0], "id": int(pick.get("id", 0)), "value": top})
	return out


## Rank 1 of `total` scores is 10; the last is 0.
static func rating(rank: int, total: int) -> float:
	if total <= 1:
		return 10.0 if total == 1 and rank == 1 else 0.0
	var place: int = clampi(rank, 1, total)
	return 10.0 * (1.0 - float(place - 1) / float(total - 1))


static func stars(value: float) -> int:
	if not is_finite(value) or value <= 0.0:
		return 0
	if value >= 9.5:
		return 3
	if value >= 7.5:
		return 2
	return 1
