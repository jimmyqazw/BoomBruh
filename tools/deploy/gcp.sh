#!/bin/bash
# 把對戰伺服器部署到 Google Cloud 的一台虛擬機（T-722、T-724）。步驟見 tools/deploy/README.md。
#   tools/deploy/gcp.sh up       建立或更新伺服器，印出位址
#   tools/deploy/gcp.sh check    用兩個自動玩家連上去測一場（約 25 秒）
#   tools/deploy/gcp.sh load 8   同時開 8 個房間比賽，看這台機器撐不撐得住（約 1 分鐘）
#   tools/deploy/gcp.sh logs     看伺服器紀錄
#   tools/deploy/gcp.sh metrics  抓回每場比賽的量測資料並印出報表（T-741）
#   tools/deploy/gcp.sh stop     關機（只剩硬碟費用）
#   tools/deploy/gcp.sh start    開機（位址會變）
#   tools/deploy/gcp.sh delete   刪除防火牆規則，以及由這個腳本建立的虛擬機
# 用自己已經建好的虛擬機：NAME=機器名稱 ZONE=區域 tools/deploy/gcp.sh up（之後每個指令都要帶上）
# 可用環境變數改設定，例如：MACHINE=e2-standard-8 tools/deploy/gcp.sh up
set -euo pipefail

ZONE="${ZONE:-asia-east1-b}"
MACHINE="${MACHINE:-e2-standard-2}"
NAME="${NAME:-bombgame-server}"
PORT="${PORT:-43310}"
# 最多同時幾個房間。每個房間用一個連接埠，從 PORT 的下一個開始。
# auto：伺服器依機器的核心與記憶體自己決定，防火牆開到最多 64 個房間的範圍。
ROOMS="${ROOMS:-auto}"
MOST_ROOMS=64
# 誰可以連，預設所有人。只限兩個家：ALLOW=1.2.3.4/32,5.6.7.8/32
ALLOW="${ALLOW:-0.0.0.0/0}"
GODOT="${GODOT:-godot}"

here="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$here/../.." && pwd)"
rule="$NAME-udp"

die() { echo "錯誤：$*" >&2; exit 1; }

number() {
	case "$2" in ''|*[!0-9]*) die "$1 必須是數字" ;; esac
}

address() {
	gcloud compute instances describe "$NAME" --zone="$ZONE" \
		--format='value(networkInterfaces[0].accessConfigs[0].natIP)'
}

how_to_join() {
	local ip
	ip="$(address)"
	[ -n "$ip" ] || die "伺服器沒有對外位址，可能還沒開機"
	echo
	echo "伺服器位址：${ip}（UDP ${PORT}）"
	echo "在遊戲按「開始遊戲」，伺服器位址填：$ip$([ "$PORT" = 43310 ] || echo ":$PORT")"
	echo "一個人用「創建房間」打開「線上房間」，再按「邀請」把代碼傳給朋友。"
}

up() {
	number PORT "$PORT"
	local most="$MOST_ROOMS"
	if [ "$ROOMS" != auto ]; then
		number ROOMS "$ROOMS"
		[ "$ROOMS" -ge 1 ] && [ "$ROOMS" -le "$MOST_ROOMS" ] || die "ROOMS 必須是 auto，或 1 到 $MOST_ROOMS"
		most="$ROOMS"
	fi
	local ports="udp:$PORT-$((PORT + most))"
	command -v "$GODOT" >/dev/null || die "找不到 godot，請用 GODOT=路徑 指定"
	work="$(mktemp -d)"
	trap 'rm -rf "$work" "$project/build_info.json"' EXIT

	echo "1/4 打包伺服器…"
	"$here/build_info.sh" "$project"
	GODOT_MCP_RUNTIME=0 "$GODOT" --headless --path "$project" --export-pack Server "$work/server.pck" \
		>"$work/export.log" 2>&1 || { tail -20 "$work/export.log" >&2; die "打包失敗"; }
	[ -s "$work/server.pck" ] || { tail -20 "$work/export.log" >&2; die "打包沒有產生檔案"; }
	write_env() { echo "BOMBGAME_ARGS=--port=$PORT --rooms=$ROOMS --metrics=/var/lib/bombgame/metrics --region=$ZONE --machine=$1 --variant=${VARIANT:-baseline}" >"$work/bombgame.env"; }
	cp "$here/setup.sh" "$here/bombgame.service" "$work/"

	echo "2/4 準備虛擬機…"
	gcloud services enable compute.googleapis.com
	if ! gcloud compute instances describe "$NAME" --zone="$ZONE" >/dev/null 2>&1; then
		# 不給虛擬機任何 Google Cloud 權限，被入侵也碰不到專案的其他東西。
		gcloud compute instances create "$NAME" --zone="$ZONE" --machine-type="$MACHINE" \
			--image-family=debian-12 --image-project=debian-cloud --boot-disk-size=10GB \
			--tags="$NAME" --labels=made-by=bombgame --no-service-account --no-scopes
	else
		# 已經有的機器（也可以是自己在網頁上建立的）：只加上防火牆要用的標籤。
		gcloud compute instances add-tags "$NAME" --zone="$ZONE" --tags="$NAME"
		if [ "$(gcloud compute instances describe "$NAME" --zone="$ZONE" --format='value(status)')" != RUNNING ]; then
			gcloud compute instances start "$NAME" --zone="$ZONE"
		fi
	fi
	# 自己買的機器不一定是 MACHINE 那一種。
	write_env "$(gcloud compute instances describe "$NAME" --zone="$ZONE" --format='value(machineType.basename())')"
	local network
	network="$(gcloud compute instances describe "$NAME" --zone="$ZONE" --format='value(networkInterfaces[0].network.basename())')"

	if ! gcloud compute firewall-rules describe "$rule" >/dev/null 2>&1; then
		gcloud compute firewall-rules create "$rule" --network="$network" --direction=INGRESS --action=ALLOW \
			--rules="$ports" --source-ranges="$ALLOW" --target-tags="$NAME"
	else
		gcloud compute firewall-rules update "$rule" --rules="$ports" --source-ranges="$ALLOW"
	fi

	echo "3/4 等待虛擬機可以登入…"
	local tries=0
	until gcloud compute ssh "$NAME" --zone="$ZONE" --command='mkdir -p bombgame-upload' 2>"$work/ssh.log"; do
		tries=$((tries + 1))
		[ "$tries" -lt 12 ] || { cat "$work/ssh.log" >&2; die "無法登入虛擬機"; }
		sleep 5
	done

	echo "4/4 上傳並啟動…"
	gcloud compute scp "$work/server.pck" "$work/bombgame.env" "$work/setup.sh" "$work/bombgame.service" \
		"$NAME:bombgame-upload/" --zone="$ZONE"
	gcloud compute ssh "$NAME" --zone="$ZONE" --command='sudo bash bombgame-upload/setup.sh'
	how_to_join
}

# 會用掉一個房間約半分鐘，別的房間照常玩。
check() {
	local ip="${HOST:-}" out first second make
	[ -n "$ip" ] || ip="$(address)"
	[ -n "$ip" ] || die "伺服器沒有對外位址，可能還沒開機"
	out="$(mktemp -d)"
	echo "連到 ${ip}，兩個自動玩家對打…"
	for who in a b; do
		make=--join; [ "$who" = b ] || make=--make
		GODOT_MCP_RUNTIME=0 "$GODOT" --headless --path "$project" --log-file "$out/$who.log" res://tests/net_probe.tscn -- \
			--host="$ip" --port="$PORT" "$make" --code-file="$out/code" --seconds=20 --report="$out/$who.json" >/dev/null 2>&1 &
		if [ "$who" = a ]; then first=$!; else second=$!; fi
	done
	wait "$first" "$second" || true
	python3 - "$out" <<'P'
import json, os, sys
good = True
for who in "ab":
    path = os.path.join(sys.argv[1], who + ".json")
    data = json.load(open(path)) if os.path.exists(path) else {}
    states = len(data.get("states", {}))
    ok = data.get("seat", 0) > 0 and states > 200
    good = good and ok
    print("玩家 %s：%s，收到 %d 個狀態，按鍵來回 %.0f ms，畫面緩衝 %.0f ms" % (
        who, "正常" if ok else "失敗", states, data.get("trip", -0.001) * 1000, data.get("behind", 0) * 1000))
for who in "ab":
    log = os.path.join(sys.argv[1], who + ".log")
    for line in open(log, errors="replace") if os.path.exists(log) else []:
        if line.startswith("PROBE "):
            print("玩家 %s：%s" % (who, line[6:].strip()))
print("連線測試通過" if good else "連線測試失敗，紀錄在 " + sys.argv[1])
sys.exit(0 if good else 1)
P
}

# 每個房間兩個自動玩家加兩個電腦。會佔用房間，別在有人玩的時候跑。
load() {
	local ip="${HOST:-}" rooms="${1:-4}"
	number 房間數 "$rooms"
	[ -n "$ip" ] || ip="$(address)"
	[ -n "$ip" ] || die "伺服器沒有對外位址，可能還沒開機"
	echo "連到 ${ip}，同時開 ${rooms} 個房間…"
	GODOT_MCP_RUNTIME=0 "$GODOT" --headless --path "$project" res://tests/net_crowd.tscn -- \
		--host="$ip" --port="$PORT" --rooms="$rooms" --seconds=40 2>&1 | grep -E '^房間|^CROWD'
}

metrics() {
	local out="$project/build/metrics/$NAME"
	mkdir -p "$out"
	echo '*' >"$project/build/.gitignore"
	touch "$project/build/.gdignore"
	# 只抓上次之後有變動的檔案，多抓一小時以防兩邊時鐘不同。
	local since=0 now
	[ ! -f "$out/.pulled" ] || since=$(($(cat "$out/.pulled") - 3600))
	now="$(date +%s)"
	gcloud compute ssh "$NAME" --zone="$ZONE" --command="sudo tar -C /var/lib/bombgame/metrics --newer-mtime=@$since --warning=no-file-changed -czf - . || [ \$? = 1 ]" >"$out.tgz"
	tar -C "$out" -xzf "$out.tgz"
	rm "$out.tgz"
	echo "$now" >"$out/.pulled"
	echo "錄影 $(find "$out" -name "*.bgt" | wc -l | tr -d " ") 場，轉成 CSV：tools/net_tape.sh export $out"
	python3 "$project/tools/net_report.py" "$out"
}

{ [ "${1:-}" = check ] || [ "${1:-}" = load ]; } && [ -n "${HOST:-}" ] || command -v gcloud >/dev/null || die "找不到 gcloud，請先安裝 Google Cloud CLI"
case "${1:-}" in
	up) up ;;
	check) check ;;
	load) load "${2:-4}" ;;
	logs) gcloud compute ssh "$NAME" --zone="$ZONE" --command='sudo journalctl -u bombgame -n 60 --no-pager' ;;
	metrics) metrics ;;
	stop) gcloud compute instances stop "$NAME" --zone="$ZONE" ;;
	start) gcloud compute instances start "$NAME" --zone="$ZONE"; how_to_join ;;
	delete)
		if [ "$(gcloud compute instances describe "$NAME" --zone="$ZONE" --format='value(labels.made-by)')" = bombgame ]; then
			gcloud compute instances delete "$NAME" --zone="$ZONE"
		else
			echo "$NAME 不是這個腳本建立的，保留虛擬機，只刪防火牆規則。"
		fi
		gcloud compute firewall-rules delete "$rule"
		;;
	*) sed -n '2,13p' "$0"; exit 1 ;;
esac
