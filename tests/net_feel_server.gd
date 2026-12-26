extends NetServer
## The server for net_feel (T-738): nobody gets hurt unless --case has "hurt", the first player holds a flag with "flag",
## and the second stands next to the first with "near".

var _since: float = 0.0
var _flag: GameFlag


func _physics_process(delta: float) -> void:
	super(delta)
	var now: MatchDirector = director()
	if now == null or not now.is_playing() or now.teams.members.size() < 2:
		return
	var case: String = NetProtocol.argument("case")
	var a: SpazBody = now.teams.members[0].actor()
	var b: SpazBody = now.teams.members[1].actor()
	if not is_instance_valid(a) or not is_instance_valid(b):
		return
	if _since == 0.0:
		a.teleport(Transform3D(Basis.IDENTITY, Vector3(0.0, a.global_position.y, 0.0)))
		b.teleport(Transform3D(Basis.IDENTITY, Vector3(1.5 if case.contains("near") else 7.0, b.global_position.y, 0.0)))
	_since += delta
	if not case.contains("hurt"):
		for body: SpazBody in [a, b]:
			(body.get_node(^"Health") as HealthComponent).grant_spawn_protection(1.0)
	if case.contains("flag"):
		if not is_instance_valid(_flag):
			_flag = (load("res://scenes/items/game_flag.tscn") as PackedScene).instantiate() as GameFlag
			now.mode.add_child(_flag)
		var carry: CarryComponent = a.get_node(^"Carry") as CarryComponent
		if carry.held_body() == null and a.footing:
			_flag.global_position = a.global_position + Vector3.UP * 0.2
			carry._attach(_flag)
