class_name RailTrain
extends AnimatableBody3D
## The railway arena's toy train (T-527), run by RailLine. It pushes bombs and bodies aside like any moving wall, and
## a character it touches dies and is thrown off the track. Parked out of sight and out of the world between runs.
## LENGTH (an engine and six wagons, as scenes/items/rail_train.tscn strings them) and WIDTH match tools/blender/train_build.py.

const LENGTH: float = 22.194
const WIDTH: float = 1.6
const PARK := Vector3(0.0, -40.0, 0.0)
## How far past the tunnel mouth the train starts and stops, so that all of it is inside the hill.
const HIDE: float = 0.4
## Thrown along the way it runs (times speed), up and to the side, in m/s.
const THROW_ALONG: float = 0.8
const THROW_UP: float = 7.0
const THROW_SIDE: float = 4.0
const PASS: AudioStream = preload("res://assets/audio/sfx/rail_pass_1.wav")

@export_range(1.0, 60.0) var speed: float = 15.0
var running: bool = false
var victims: int = 0
var _heading: float = 1.0
var _end: float = 0.0
var _rail_z: float = 0.0
var _hit: Dictionary[SpazBody, bool] = {}
var _voice: AudioStreamPlayer3D

@onready var _zone: Area3D = $KillZone
@onready var _light: MeshInstance3D = $Headlight


func _ready() -> void:
	sync_to_physics = false
	_zone.body_entered.connect(_on_body_entered)
	_voice = AudioStreamPlayer3D.new()
	_voice.stream = PASS
	_voice.unit_size = 30.0
	if AudioServer.get_bus_index(&"SFX") >= 0:
		_voice.bus = &"SFX"
	add_child(_voice)


## Runs along x on the track whose middle line is z = `rail_z`, from one mouth (x = -way * mouth) to the other.
func run(rail_z: float, way: float, mouth: float) -> bool:
	if not is_inside_tree() or not is_finite(rail_z) or not is_finite(way) or is_zero_approx(way) or not is_finite(mouth) or mouth <= 0.0:
		return false
	_heading = signf(way)
	_rail_z = rail_z
	var reach: float = mouth + LENGTH / 2.0 + HIDE
	_end = _heading * reach
	_hit.clear()
	global_transform = Transform3D(Basis.looking_at(Vector3(_heading, 0.0, 0.0), Vector3.UP), Vector3(-_heading * reach, 0.0, rail_z))
	visible = true
	collision_layer = 1
	_zone.monitoring = true
	running = true
	if DisplayServer.get_name() != "headless":
		_voice.play()
	return true


func park() -> void:
	running = false
	visible = false
	collision_layer = 0
	if is_instance_valid(_zone):
		_zone.set_deferred(&"monitoring", false)
	global_position = PARK


func _physics_process(delta: float) -> void:
	if not running or not is_finite(delta) or delta <= 0.0:
		return
	var x: float = global_position.x + _heading * clampf(speed, 1.0, 60.0) * delta
	if (x - _end) * _heading >= 0.0:
		park()
		return
	global_position = Vector3(x, 0.0, _rail_z)


func _on_body_entered(body: Node3D) -> void:
	var character: SpazBody = SpazBody.of(body)
	if character == null or not is_instance_valid(character) or _hit.has(character):
		return
	_hit[character] = true
	var health: HealthComponent = character.get_node_or_null(^"Health") as HealthComponent
	if health != null and not health.is_dead:
		health.kill()
		victims += 1
	var side: float = signf(character.global_position.z - _rail_z)
	if is_zero_approx(side):
		side = 1.0
	var throw := Vector3(_heading * clampf(speed, 1.0, 60.0) * THROW_ALONG, THROW_UP, side * THROW_SIDE)
	for part: int in character.parts.size():
		character.apply_part_velocity(part, throw)
