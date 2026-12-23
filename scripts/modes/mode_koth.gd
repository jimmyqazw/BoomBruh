class_name KothMode
extends GameMode
## King of the Hill (original kingofthehill.py). A fixed zone in the middle (radius 1.8). Once a
## second the living characters inside are counted per team: exactly one team present gains a
## second, several teams (contested) or nobody freeze the clocks. Team size does not speed it up
## and each member counts once. First to rule.target_score seconds (30) wins; on a time limit the
## most seconds held wins.
## Options: hill_radius (1.8).

const HILL_HEIGHT: float = 2.0
const NEUTRAL_COLOR: Color = Color(0.9, 0.9, 0.9)

var centre: Vector3
var radius: float = 1.8
var owner_team: int = 0
var contested: bool = false
var _second_left: float = 1.0
var _zone: FloorGlow


func setup() -> void:
	radius = rule.option_float(&"hill_radius", 1.8, 0.5, 20.0)
	var items: Array[Node3D] = director.anchors(&"ItemPoints")
	var own: Vector3 = director.flag_point()
	if own.is_finite():
		centre = own
	elif items.is_empty():
		centre = director.arena_centre()
	else:
		centre = Vector3.ZERO
		for marker: Node3D in items:
			centre += marker.global_position
		centre /= float(items.size())


func round_started() -> void:
	owner_team = 0
	contested = false
	_second_left = 1.0
	_zone = FloorGlow.create(radius, NEUTRAL_COLOR, 0.5, 0.6)
	_zone.name = "Hill"
	add_child(_zone)
	_zone.lay(centre + Vector3.DOWN * 0.58)


## Teams with at least one living member inside the hill, each counted once.
func teams_inside() -> Array[int]:
	var inside: Array[int] = []
	for member: TeamManager.Member in director.teams.members:
		var actor: SpazBody = member.actor()
		if not member.alive or actor == null or inside.has(member.team):
			continue
		var health: HealthComponent = actor.get_node_or_null("Health") as HealthComponent
		if health != null and health.is_dead:
			continue
		var offset: Vector3 = actor.global_position - centre
		if Vector2(offset.x, offset.z).length() <= radius and absf(offset.y) <= HILL_HEIGHT:
			inside.append(member.team)
	return inside


func tick(delta: float) -> void:
	_second_left -= delta
	if _second_left > 0.0:
		return
	_second_left += 1.0
	var inside: Array[int] = teams_inside()
	contested = inside.size() > 1
	owner_team = inside[0] if inside.size() == 1 else 0
	if is_instance_valid(_zone):
		_zone.set_color(director.teams.team_color(owner_team) if owner_team != 0 else NEUTRAL_COLOR)
	if owner_team == 0 or director.state != MatchDirector.State.PLAYING:
		return
	director.add_score(owner_team, 1)
	if rule.has_winning_score(director.score(owner_team)):
		director.request_end()


func hud_text() -> String:
	return "CONTESTED" if contested else "HOLD THE HILL %d s" % rule.target_score


func hud_targets() -> Dictionary[Node3D, Color]:
	var out: Dictionary[Node3D, Color] = {}
	if is_instance_valid(_zone):
		out[_zone] = director.teams.team_color(owner_team) if owner_team > 0 and is_instance_valid(director) else NEUTRAL_COLOR
	return out
