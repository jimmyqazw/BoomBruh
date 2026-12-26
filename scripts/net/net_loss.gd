class_name NetLoss
extends RefCounted
## The share of numbered packets that never came (T-739), over the last `span` of them. Those that come late count as
## soon as they are here, so the newest few are not judged yet.

const GRACE: int = 30
const LEAST: int = 40

var _span: int
var _got: Dictionary[int, bool] = {}
var _top: int = -1
var _first: int = -1


func _init(span: int) -> void:
	_span = span


## `number` may be a 16-bit one that starts again.
func note(number: int) -> void:
	var at: int = number if _top < 0 else _top + NetProtocol.apart(number, _top)
	if _top < 0 or absi(at - _top) > _span:   # the first, or after a hole in the line that is told otherwise
		_got.clear()
		_first = at
		_top = at
	_got[at] = true
	for old: int in range(_top - _span, at - _span):
		_got.erase(old)
	_top = maxi(_top, at)


## 0..1, or 0 while too few have come.
func share() -> float:
	var from: int = maxi(_first, _top - _span + 1)
	var to: int = _top - GRACE
	if _top < 0 or to - from < LEAST:
		return 0.0
	var came: int = 0
	for number: int in range(from, to + 1):
		came += int(_got.has(number))
	return 1.0 - float(came) / (to - from + 1)
