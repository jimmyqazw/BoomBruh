extends Node
## Quitting the game in the middle of a match (Cmd+Q, closing the window) must not crash. The match is still
## queued for deletion when the world goes, and the characters' physics joints must not be touched then.
## The run's exit code is the result (a crash ends it with 134):
##   godot --headless --path . res://tests/test_quit_in_match.tscn; echo $?


func _ready() -> void:
	var setup: GameSetup = GameSetup.new()
	setup.use(GameSetup.choices(GameSetup.FFA)[1])
	setup.players = [{"seat": 1, "device": &"kb:keyboard_main", "profile": ""}]
	setup.bots = 3
	var session: GameSession = GameSession.create(setup)
	add_child(session)
	var limit: int = Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < limit and session.find_children("*", "SpazBody", true, false).size() < 4:
		await get_tree().physics_frame
	await get_tree().create_timer(0.5).timeout
	session.pause()
	print("T-705 QUIT IN MATCH: quitting with %d characters and the pause menu open" % session.find_children("*", "SpazBody", true, false).size())
	get_tree().quit()
