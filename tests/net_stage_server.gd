extends NetServer
## NetServer that brings about what automatic players seldom do (T-724), a few seconds into each game, so that a test
## can see it at the players: a carried flag, a goal, a runner over the line, a shield and a curse.

var _since: float = 0.0
var _done: bool = false


func _physics_process(delta: float) -> void:
	super(delta)
	var now: MatchDirector = director()
	if now == null or not now.is_playing():
		_since = 0.0
		_done = false
		return
	_since += delta
	var bot: SpazBody = now.teams.members[2].actor() if now.teams.members.size() > 2 else null
	if _since < 2.0 or not is_instance_valid(bot) or not now.teams.members[2].alive:
		return
	var carry: CarryComponent = bot.get_node(^"Carry") as CarryComponent
	var flag: GameFlag = (now.mode as KeepAwayMode).flag if now.mode is KeepAwayMode else null
	if flag != null and carry.held_body() == null:
		flag.global_position = bot.global_position + Vector3.UP * 0.2
		carry._attach(flag)
	if _done:
		return
	_done = true
	EventBus.publish_powerup_pickup(bot, &"shield")
	EventBus.publish_powerup_pickup(bot, &"curse")
	if now.mode is BallSportsMode:
		(now.mode as BallSportsMode).score_goal(1)
	elif now.mode is RaceMode:
		var race: RaceMode = now.mode
		race._finish_runner(now.teams.members[2], race._runner(now.teams.members[2]))
