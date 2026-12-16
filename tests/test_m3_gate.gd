extends Node3D
## T-399 M3 M-GATE: eight mixed AI on every arena of the playable match (scenes/arena_match.tscn),
## whose two seated players are the targets. Two laps over the six maps (12 matches) also serve as
## the multi-match soak: node and memory counts must come back between laps.
## Checks: GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m3_gate.tscn
## Perf:   M3_GATE_MAP=<shroom|bridgit|hockey|football|crag|rampage> GODOT_MCP_RUNTIME=0 godot --path .
##         --disable-vsync --max-fps 0 --script res://tests/perf_audit.gd -- --profile m1
##         --scene res://tests/test_m3_gate.tscn
## With M3_GATE_MAP set the scene keeps eight bots fighting on that map and never quits.

const MATCH: PackedScene = preload("res://scenes/arena_match.tscn")
## Seven kinds plus a second brawler: eight bots.
const BOTS: Array[String] = [
	"res://config/bots/tier1_brawler.tres", "res://config/bots/tier1_bomber.tres",
	"res://config/bots/tier1_charger.tres", "res://config/bots/tier2_sticky.tres",
	"res://config/bots/tier2_impact.tres", "res://config/bots/tier2_explodey.tres",
	"res://config/bots/tier2_heavy.tres", "res://config/bots/tier1_brawler.tres",
]
const BOT_COUNT: int = 8
const LAPS: int = 2
const SECONDS_PER_MAP: float = 20.0
const LONG_SECONDS: int = 120
const STUCK_TRAVEL_M: float = 1.0
const MEMORY_DRIFT_BYTES: float = 4.0 * 1_048_576.0

var _playable: ArenaRegistry
var _checks: int = 0
var _failures: int = 0
var _bot_hits: int = 0
var _punches: int = 0
var _bombs: int = 0


func _ready() -> void:
	_playable = MATCH.instantiate() as ArenaRegistry
	var perf_map: String = OS.get_environment("M3_GATE_MAP")
	if not perf_map.is_empty():
		_playable.starting_arena = StringName(perf_map)
	add_child(_playable)
	if perf_map.is_empty():
		_run.call_deferred()
	else:
		_brawl_forever.call_deferred()


func _brawl_forever() -> void:
	await _frames(20)
	var bots: Array = []
	while true:
		_refill(bots)
		print("M3_GATE brawl %s: %d bots alive, %d in group, %d nodes" % [_playable.active_id, bots.size(),
			get_tree().get_nodes_in_group(&"ai_bots").size(), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
		await get_tree().create_timer(1.0).timeout


## Replace dead bots so eight keep fighting, as a wave mode would.
func _refill(bots: Array) -> int:
	if not is_instance_valid(_playable.arena):
		return 0
	for i: int in range(bots.size() - 1, -1, -1):
		if not _alive(bots[i]):
			bots.remove_at(i)
	var added: int = 0
	var index: int = bots.size()
	while bots.size() < BOT_COUNT:
		var bot: CharacterBody3D = _spawn_bot(load(BOTS[index % BOTS.size()]) as BotProfile)
		index += 1
		if bot == null:
			break
		bots.append(bot)
		added += 1
	return added


## One long match with dead bots replaced: bodies must go (original: 2 s after death), so the
## scene does not grow however long the fight lasts.
func _long_brawl() -> void:
	await _switch(&"shroom")
	await _frames(20)
	var bots: Array = []
	var spawned: int = 0
	var most_in_group: int = 0
	var nodes_mid: int = 0
	for second: int in LONG_SECONDS:
		spawned += _refill(bots)
		await _frames(Engine.physics_ticks_per_second)
		most_in_group = maxi(most_in_group, get_tree().get_nodes_in_group(&"ai_bots").size())
		if second == LONG_SECONDS / 2:
			nodes_mid = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var nodes_end: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	_check(spawned > 2 * BOT_COUNT, "long match: dead bots were replaced (%d spawned)" % spawned)
	_check(most_in_group <= 2 * BOT_COUNT, "long match: bodies are removed (at most %d bots in the tree)" % most_in_group)
	_check(nodes_end < nodes_mid + 150, "long match: node count stays bounded (%d -> %d)" % [nodes_mid, nodes_end])


func _run() -> void:
	EventBus.entity_damaged.connect(_on_damaged)
	EventBus.punch_thrown.connect(_on_punch)
	get_tree().node_added.connect(_on_node_added)
	var ids: Array[StringName] = ArenaRegistry.MAPS.keys()
	var lap_nodes: Array[int] = []
	var lap_orphans: Array[int] = []
	var lap_memory: Array[float] = []
	for lap: int in LAPS:
		for id: StringName in ids:
			await _map_brawl(id, lap)
		# Measure on a fresh copy of the first map so both laps hold the same scene.
		await _switch(ids[0])
		await _frames(30)
		lap_nodes.append(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
		lap_orphans.append(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)))
		lap_memory.append(Performance.get_monitor(Performance.MEMORY_STATIC))
	_check(lap_nodes[1] == lap_nodes[0], "12 matches: node count returns (%d -> %d)" % [lap_nodes[0], lap_nodes[1]])
	_check(lap_orphans[1] <= lap_orphans[0], "12 matches: no orphan growth (%d -> %d)" % [lap_orphans[0], lap_orphans[1]])
	_check(lap_memory[1] - lap_memory[0] < MEMORY_DRIFT_BYTES,
		"12 matches: static memory steady (%+.2f MB)" % ((lap_memory[1] - lap_memory[0]) / 1_048_576.0))
	await _long_brawl()
	await _decoupling()
	EventBus.entity_damaged.disconnect(_on_damaged)
	EventBus.punch_thrown.disconnect(_on_punch)
	get_tree().node_added.disconnect(_on_node_added)
	print("T-399 M3_GATE %d/%d checks passed (bot hits %d, punches %d, bombs %d)" % [
		_checks - _failures, _checks, _bot_hits, _punches, _bombs])
	get_tree().quit(1 if _failures > 0 else 0)


func _map_brawl(id: StringName, lap: int) -> void:
	await _switch(id)
	await _frames(20)
	var bots: Array = []
	for i: int in BOT_COUNT:
		var bot: CharacterBody3D = _spawn_bot(load(BOTS[i]) as BotProfile)
		if bot != null:
			bots.append(bot)
	var label: String = "%s lap %d" % [id, lap + 1]
	_check(bots.size() == BOT_COUNT, "%s: %d bots spawned on safe anchors" % [label, bots.size()])
	var hits_before: int = _bot_hits
	var last: Dictionary = {}
	var travel: Dictionary = {}
	for i: int in bots.size():  # all alive right after spawning
		last[i] = (bots[i] as CharacterBody3D).global_position
		travel[i] = 0.0
	var finite: bool = true
	var frames: int = roundi(SECONDS_PER_MAP * Engine.physics_ticks_per_second)
	for frame: int in frames:
		await get_tree().physics_frame
		if frame % 6 != 0:
			continue
		for node: Node in get_tree().get_nodes_in_group(&"ai_bots"):
			var body: CharacterBody3D = node as CharacterBody3D
			if body != null and is_instance_valid(body) and not (body.global_position.is_finite() and body.velocity.is_finite()):
				finite = false
		for i: int in bots.size():
			if _alive(bots[i]):
				var bot: CharacterBody3D = bots[i]
				travel[i] += Vector2(bot.global_position.x - last[i].x, bot.global_position.z - last[i].z).length()
				last[i] = bot.global_position
		for slot: int in [1, 2]:
			var player: CharacterBody3D = _match().get_actor(slot) if _match() != null else null
			if player != null and is_instance_valid(player) and not player.global_position.is_finite():
				finite = false
	var stuck: int = 0
	for i: int in bots.size():
		if _alive(bots[i]) and travel[i] < STUCK_TRAVEL_M:
			stuck += 1
	_check(finite, "%s: every position and velocity stays finite" % label)
	_check(stuck == 0, "%s: no living bot stands still (%d stuck)" % [label, stuck])
	_check(_bot_hits > hits_before, "%s: bots land hits (%d)" % [label, _bot_hits - hits_before])


## Extension check: a profile built at run time (no .tres, no script change) spawns and fights.
func _decoupling() -> void:
	await _switch(&"football")
	await _frames(20)
	var custom: Tier2BotProfile = Tier2BotProfile.new()
	custom.tactic = Tier1BotProfile.Tactic.BOMBER
	custom.bomb_scene = load("res://scenes/weapons/bomb_ice.tscn") as PackedScene
	custom.bomb_capacity = 2
	custom.throw_min = 2.0
	custom.throw_max = 7.0
	custom.health_multiplier = 1.5
	custom.run_min_distance = 6.0
	var bombs_before: int = _bombs
	var bot: CharacterBody3D = _spawn_bot(custom)
	_check(bot != null, "a run-time bot profile spawns")
	await _frames(roundi(12.0 * Engine.physics_ticks_per_second))
	_check(_bombs > bombs_before, "the run-time profile throws its own bombs (%d)" % (_bombs - bombs_before))


func _spawn_bot(profile: BotProfile) -> CharacterBody3D:
	if profile == null or not is_instance_valid(_playable.arena):
		return null
	for kind: ArenaRegistry.Kind in [ArenaRegistry.Kind.FREE_FOR_ALL, ArenaRegistry.Kind.WAVE, ArenaRegistry.Kind.ITEM]:
		var marker: Marker3D = _playable.reserve_spawn(kind)
		if marker != null:
			return AIBrain.spawn(_playable.arena, marker.position, profile)
	return null


func _switch(id: StringName) -> void:
	_playable.switch_arena(id)
	for i: int in 30:
		await get_tree().physics_frame
		if _playable.active_id == id and is_instance_valid(_playable.arena) and _match() != null:
			return


func _match() -> GrayboxLoop:
	if not is_instance_valid(_playable.arena):
		return null
	for child: Node in _playable.arena.get_children():
		if child is GrayboxLoop:
			return child
	return null


func _alive(bot: Variant) -> bool:
	if not is_instance_valid(bot) or not (bot as Node).is_inside_tree():
		return false
	var health: HealthComponent = (bot as Node).get_node_or_null("Health") as HealthComponent
	return health != null and not health.is_dead


func _on_damaged(entity: Node3D, damage: float, _stun: float, source: Node3D, _weapon: StringName) -> void:
	if damage > 0.0 and is_instance_valid(source) and source.is_in_group(&"ai_bots") \
			and is_instance_valid(entity) and not entity.is_in_group(&"ai_bots"):
		_bot_hits += 1


func _on_punch(attacker: Node3D) -> void:
	if is_instance_valid(attacker) and attacker.is_in_group(&"ai_bots"):
		_punches += 1


func _on_node_added(node: Node) -> void:
	if node is BombBase:
		_bombs += 1


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("T-399 %s: %s" % ["PASS" if ok else "FAIL", label])
