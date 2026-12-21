class_name ModelQuality
extends RefCounted
## Which version of a model to load, so players can match the picture to their phone.
## The plain file (teddy_bear.glb) is the low version that every phone can run; finer ones stand beside it
## as teddy_bear_medium.glb and teddy_bear_high.glb. Only looks differ: bodies, collision and rules are the same.
## A model without a finer version falls back to the next lower one, so callers never have to know which exist.
## The settings panel (T-705) sets `level`; whoever shows models loads them again through `path()`.

enum Level { LOW, MEDIUM, HIGH }

const SUFFIXES: Array[String] = ["", "_medium", "_high"]
const IDS: Array[StringName] = [&"low", &"medium", &"high"]

static var level: Level = Level.LOW


## The file to load for `base` (the plain model) at the current level.
static func path(base: String) -> String:
	return path_at(base, level)


static func path_at(base: String, wanted: Level) -> String:
	for step: int in range(clampi(wanted, Level.LOW, Level.HIGH), Level.LOW, -1):
		var finer: String = "%s%s.%s" % [base.get_basename(), SUFFIXES[step], base.get_extension()]
		if ResourceLoader.exists(finer):
			return finer
	return base


## "low", "medium" or "high" to a level; anything else is low.
static func from_id(id: StringName) -> Level:
	return maxi(IDS.find(id), Level.LOW) as Level
