class_name DeathmatchMode
extends GameMode
## Death Match and Elimination (original deathmatch.py / elimination.py).
## lives == 0: kill scoring. Target = kills_per_player x largest team (at least 1). An enemy kill
##   gives the killer's team +1. Free-for-all suicides cost 1 (not below 0 unless
##   allow_negative_scores). In team games a suicide or team kill gives every other team +1.
## lives > 0: Elimination. No points for kills; a team is out when all its lives are spent, and its
##   score is the whole seconds it lasted. The round ends when fewer than two teams remain.
## Options: kills_per_player (5), allow_negative_scores (false), balance_total_lives (false),
##   solo_mode (false: one player per team on the field, the next enters when one is out).

## Original deathmatch.py: a free-for-all suicide costs 1 point, floored at 0.
const SUICIDE_DELTA: int = -1
const SUICIDE_FLOOR: int = 0

var target: int = 5
var _eliminated_at: Dictionary[int, float] = {}


func elimination() -> bool:
	return rule.lives_per_player() > 0


func setup() -> void:
	target = maxi(1, rule.option_int(&"kills_per_player", 5, 1, 1000)) * director.teams.largest_team_size()


func round_started() -> void:
	_eliminated_at.clear()
	if elimination() and rule.team_mode and rule.option_bool(&"balance_total_lives", false):
		_balance_lives()


## Original "Balance Total Lives": every team gets the same total, smaller teams get extra lives.
func _balance_lives() -> void:
	var total: int = rule.lives_per_player() * director.teams.largest_team_size()
	for team: int in director.teams.team_ids():
		var members: Array[TeamManager.Member] = director.teams.members_of(team)
		for i: int in members.size():
			members[i].lives_left = total / members.size() + (1 if i < total % members.size() else 0)


func joins_at_start(member: TeamManager.Member) -> bool:
	if not (elimination() and rule.team_mode and rule.option_bool(&"solo_mode", false)):
		return true
	return director.teams.members_of(member.team).front() == member


func on_member_died(member: TeamManager.Member, killer: TeamManager.Member, suicide: bool) -> void:
	if elimination():
		_eliminate(member)
		return
	if killer != null and killer.team != member.team:
		director.add_score(killer.team, 1)
	elif suicide or killer != null:
		if rule.team_mode:
			for team: int in director.teams.team_ids():
				if team != member.team:
					director.add_score(team, 1)
		else:
			var score: int = director.score(member.team) + SUICIDE_DELTA
			director.set_score(member.team, score if rule.option_bool(&"allow_negative_scores", false) else maxi(score, SUICIDE_FLOOR))
	for team: int in director.teams.team_ids():
		if director.score(team) >= target:
			director.request_end()
			return


func _eliminate(member: TeamManager.Member) -> void:
	if member.lives_left > 0:
		return
	if rule.team_mode and rule.option_bool(&"solo_mode", false):
		for next: TeamManager.Member in director.teams.members_of(member.team):
			if next != member and next.lives_left > 0 and not next.alive and not director.is_waiting(next):
				director.schedule_spawn(next, respawn_delay(next))
				return
	if _team_has_lives(member.team) or _eliminated_at.has(member.team):
		return
	_eliminated_at[member.team] = director.round_seconds()
	director.set_score(member.team, int(director.round_seconds()))
	var remaining: int = 0
	for team: int in director.teams.team_ids():
		if _team_has_lives(team):
			remaining += 1
	if remaining < 2:
		director.request_end()


func _team_has_lives(team: int) -> bool:
	for member: TeamManager.Member in director.teams.members_of(team):
		if member.alive or member.lives_left > 0:
			return true
	return false


func time_up() -> void:
	director.request_end()


func decide_winners() -> Array[int]:
	if not elimination():
		return director.top_teams()
	var survivors: Array[int] = []
	var best_lives: int = -1
	for team: int in director.teams.team_ids():
		if not _team_has_lives(team):
			continue
		var lives: int = 0
		for member: TeamManager.Member in director.teams.members_of(team):
			lives += member.lives_left + (1 if member.alive else 0)
		# Survivors outlast every eliminated team; on a time limit the most lives left wins.
		director.set_score(team, int(director.round_seconds()) + 1)
		if lives > best_lives:
			best_lives = lives
			survivors = [team]
		elif lives == best_lives:
			survivors.append(team)
	var none: Array[int] = []
	if not survivors.is_empty():
		var everyone: bool = survivors.size() > 1 and survivors.size() == director.teams.team_ids().size()
		return none if everyone else survivors
	# Everyone went out in the same moment: the latest elimination wins, a shared second is a draw.
	var last: float = -1.0
	var latest: Array[int] = []
	for team: int in _eliminated_at:
		if _eliminated_at[team] > last:
			last = _eliminated_at[team]
			latest = [team]
		elif _eliminated_at[team] == last:
			latest.append(team)
	return latest if latest.size() == 1 else none


func hud_text() -> String:
	return "LAST ONE STANDING" if elimination() else "FIRST TO %d" % target
