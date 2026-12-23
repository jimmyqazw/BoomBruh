class_name TeamManager
extends Node
## Who plays in the current match and on which team. Free-for-all gives every member its own team
## (team id = member id). Characters carry their team in the `team` meta so damage checks need no
## lookup unless two teammates meet.

const GROUP: StringName = &"team_manager"
const TEAM_META: StringName = &"team"
const MAX_MEMBERS: int = 8
## ASCII-only names: the HUD avoids CJK fallback fonts (memory budget).
const TEAM_NAMES: Array[String] = ["Blue", "Red", "Green", "Yellow", "Purple", "Orange", "Cyan", "Pink"]
const TEAM_COLORS: Array[Color] = [
	Color(0.30, 0.45, 0.85), Color(0.85, 0.30, 0.28), Color(0.30, 0.70, 0.35), Color(0.85, 0.75, 0.25),
	Color(0.60, 0.35, 0.80), Color(0.90, 0.55, 0.20), Color(0.25, 0.75, 0.80), Color(0.90, 0.50, 0.70),
]


## One participant. `seat` 1..8 reads that seat's keyboard/gamepad; 0 is a bot driven by `profile`.
class Member extends RefCounted:
	var id: int = 0
	var team: int = 0
	var seat: int = 0
	## A BotProfile. Typed as Resource: HealthComponent loads this file, and BotProfile → AIBrain →
	## the character scene would make a load cycle.
	var profile: Resource
	var lives_left: int = 0
	var alive: bool = false
	var out: bool = false
	var kills: int = 0
	var deaths: int = 0
	var suicides: int = 0
	var score: int = 0
	var _actor: WeakRef

	func actor() -> SpazBody:
		var body: SpazBody = _actor.get_ref() as SpazBody if _actor != null else null
		return body if is_instance_valid(body) and not body.is_queued_for_deletion() else null

	func set_actor(body: SpazBody) -> void:
		_actor = weakref(body) if is_instance_valid(body) else null

	func is_bot() -> bool:
		return seat <= 0

	func label() -> String:
		return "P%d" % seat if seat > 0 else "Bot%d" % id


var team_mode: bool = false
var team_count: int = 2
var friendly_fire: bool = true
var members: Array[Member] = []
## Team games: the colour and name (a number in TEAM_COLORS) each team goes by, when players picked e.g. red and
## yellow; teams themselves are always 1, 2, 3... Empty: their own numbers.
var looks: Array[int] = []
var _by_actor: Dictionary[int, Member] = {}


func _ready() -> void:
	add_to_group(GROUP)


func configure(rule: GameModeRule) -> void:
	if not is_instance_valid(rule):
		return
	team_mode = rule.team_mode
	team_count = rule.teams()
	friendly_fire = rule.friendly_fire


## Adds a member; team 0 balances onto the smallest team. Returns null when full.
func add_member(seat: int, profile: Resource = null, team: int = 0) -> Member:
	if members.size() >= MAX_MEMBERS:
		return null
	var member: Member = Member.new()
	member.id = members.size() + 1
	member.seat = clampi(seat, 0, ControlSource.MAX_SEATS)
	member.profile = profile
	if team_mode:
		member.team = team if team >= 1 and team <= team_count else _smallest_team()
	else:
		member.team = member.id
	members.append(member)
	return member


func clear() -> void:
	members.clear()
	_by_actor.clear()


## Team ids taking part: 1..team_count in team games, member ids otherwise.
func team_ids() -> Array[int]:
	var ids: Array[int] = []
	if team_mode:
		for team: int in range(1, team_count + 1):
			ids.append(team)
	else:
		for member: Member in members:
			ids.append(member.team)
	return ids


func members_of(team: int) -> Array[Member]:
	var list: Array[Member] = []
	for member: Member in members:
		if member.team == team:
			list.append(member)
	return list


func team_size(team: int) -> int:
	return members_of(team).size()


## Largest team, at least 1 (death-match target and respawn tables).
func largest_team_size() -> int:
	var largest: int = 1
	for team: int in team_ids():
		largest = maxi(largest, team_size(team))
	return largest


func member(id: int) -> Member:
	return members[id - 1] if id >= 1 and id <= members.size() else null


func bind_actor(who: Member, actor: SpazBody) -> void:
	if who == null or not is_instance_valid(actor):
		return
	_forget(who)
	who.set_actor(actor)
	actor.set_meta(TEAM_META, who.team)
	_by_actor[actor.get_instance_id()] = who


func member_of(node: Node) -> Member:
	if not is_instance_valid(node):
		return null
	var character: SpazBody = SpazBody.of(node)
	return _by_actor.get((character if character != null else node).get_instance_id())


func _forget(who: Member) -> void:
	var old: SpazBody = who.actor()
	if old != null:
		_by_actor.erase(old.get_instance_id())
	for key: int in _by_actor.keys():
		if _by_actor[key] == who and not is_instance_id_valid(key):
			_by_actor.erase(key)


func team_name(team: int) -> String:
	if not team_mode:
		var who: Member = member(team)
		return who.label() if who != null else "P%d" % team
	return TEAM_NAMES[clampi(look_of(team) - 1, 0, TEAM_NAMES.size() - 1)]


func team_color(team: int) -> Color:
	return TEAM_COLORS[posmod(look_of(team) - 1, TEAM_COLORS.size())]


func look_of(team: int) -> int:
	return looks[team - 1] if team_mode and team >= 1 and team <= looks.size() else team


## Teammates may not hurt each other when friendly fire is off. Self-hits always count.
func allows_damage(source: Node, target: Node) -> bool:
	if friendly_fire or not team_mode or source == target:
		return true
	return not (is_instance_valid(source) and is_instance_valid(target)
		and source.has_meta(TEAM_META) and target.has_meta(TEAM_META)
		and int(source.get_meta(TEAM_META)) == int(target.get_meta(TEAM_META)))


## HealthComponent calls this for every attributed hit. Without a manager everything counts.
static func damage_allowed(source: Node, target: Node) -> bool:
	if not is_instance_valid(source) or not is_instance_valid(target) or source == target:
		return true
	if not source.has_meta(TEAM_META) or not target.has_meta(TEAM_META):
		return true
	if int(source.get_meta(TEAM_META)) != int(target.get_meta(TEAM_META)) or not target.is_inside_tree():
		return true
	var manager: TeamManager = target.get_tree().get_first_node_in_group(GROUP) as TeamManager
	return manager == null or manager.allows_damage(source, target)


func _smallest_team() -> int:
	var best: int = 1
	var best_size: int = 1 << 30
	for team: int in range(1, team_count + 1):
		var size: int = team_size(team)
		if size < best_size:
			best = team
			best_size = size
	return best
