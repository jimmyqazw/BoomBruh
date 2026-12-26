#!/bin/bash
# 看比賽錄影，或用新版重跑（T-743）。錄影是量測資料夾裡的 tape_*.bgt。
#   tools/net_tape.sh export <錄影或資料夾> [輸出資料夾]   轉成 CSV，並取出每位玩家的真實線路 line_<座位>.json
#   tools/net_tape.sh again <錄影>                       用當時的按鍵在現在這版伺服器重跑，印出差多少
# 用真實線路測試：啟動自動玩家時加上 --line=<line_1.json 的完整路徑>（取代 --lag、--jitter、--loss）。
set -euo pipefail
GODOT="${GODOT:-godot}"
project="$(cd "$(dirname "$0")/.." && pwd)"
export GODOT_MCP_RUNTIME=0
full() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
play() { "$GODOT" --headless "$1" "$2" --path "$project" res://tests/net_replay.tscn -- "${@:3}" 2>&1 | grep -E '^REPLAY|讀不到|不能|SCRIPT ERROR'; }

[ $# -ge 2 ] && [ -e "$2" ] || { sed -n '2,5p' "$0"; exit 1; }
from="$(full "$2")"
case "$1" in
	export)
		if [ -d "$from" ]; then out="${3:-$from/tapes}"; else out="${3:-$(dirname "$from")/tapes}"; fi
		mkdir -p "$out"; out="$(full "$out")"
		find "$from" -maxdepth 1 -name '*.bgt' | sort | while read -r tape; do
			to="$out/$(basename "$tape" .bgt)"
			# 轉過而且錄影沒有再變長的不必重來。
			[ "$to/setup.json" -nt "$tape" ] || play --max-fps 0 "--tape=$tape" "--export=$to" </dev/null
		done ;;
	again) play --fixed-fps 120 "--tape=$from" --port=43990 ;;
	*) sed -n '2,5p' "$0"; exit 1 ;;
esac
