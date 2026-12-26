#!/bin/bash
# 把對戰伺服器放到一台已經買好的阿里雲 ECS 或輕量應用伺服器（T-742）。步驟見 tools/deploy/README.md。
#   ID=i-xxxx tools/deploy/aliyun.sh up       安裝或更新伺服器，印出位址
#   ID=i-xxxx tools/deploy/aliyun.sh check    用兩個自動玩家連上去測一場（約 25 秒）
#   ID=i-xxxx tools/deploy/aliyun.sh load 8   同時開 8 個房間比賽，看這台機器撐不撐得住
#   ID=i-xxxx tools/deploy/aliyun.sh logs     看伺服器紀錄
#   ID=i-xxxx tools/deploy/aliyun.sh metrics  抓回每場比賽的量測資料並印出報表
# 用 SSH 登入的機器：把 ID=i-xxxx 換成 SSH=root@位址，其餘相同。
# REGION=地域 也可以指定。這個腳本不會購買、關閉或刪除機器，也不會改安全組。
set -euo pipefail

ID="${ID:-}"
SSH="${SSH:-}"
# 已經用密碼登入過的共用連線（ssh -M -S 這個路徑），有就沿用，不必再輸入密碼。
SOCKET="${SOCKET:-$HOME/.ssh/bombgame-aliyun}"
REGION="${REGION:-}"
PORT="${PORT:-43310}"
ROOMS="${ROOMS:-auto}"
GODOT="${GODOT:-godot}"
WORKBENCH="${WORKBENCH:-workbench}"

here="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$here/../.." && pwd)"

die() { echo "錯誤：$*" >&2; exit 1; }

at=(--instance-id "$ID")
[ -z "$REGION" ] || at+=(--region "$REGION")
by=(-o ControlPath="$SOCKET" -o ConnectTimeout=15 -o ServerAliveInterval=15)
run() {
	if [ -n "$SSH" ]; then ssh "${by[@]}" "$SSH" "$1"
	else "$WORKBENCH" exec "${at[@]}" --timeout "${2:-60}" --command "$1"; fi
}
push() {
	if [ -n "$SSH" ]; then scp -q "${by[@]}" "$1" "$SSH:$2"
	else "$WORKBENCH" upload "$1" "$2" "${at[@]}" --force; fi
}
pull() {
	if [ -n "$SSH" ]; then scp -q "${by[@]}" "$SSH:$1" "$2"
	else "$WORKBENCH" download "$1" "$2" "${at[@]}" --force; fi
}

# 阿里雲機器自己問得到的對外位址；綁彈性公網 IP 的在 eipv4。
address() {
	[ -z "${HOST:-}" ] || { echo "$HOST"; return; }
	[ -z "$SSH" ] || { echo "${SSH#*@}"; return; }
	run 'for k in eipv4 public-ipv4; do curl -fs -m 5 http://100.100.100.200/latest/meta-data/$k && break; done; echo' \
		| grep -oE '[0-9]+(\.[0-9]+){3}' | head -1 || true
}

up() {
	case "$PORT" in ''|*[!0-9]*) die "PORT 必須是數字" ;; esac
	case "$ROOMS" in auto) ;; ''|*[!0-9]*) die "ROOMS 必須是 auto 或數字" ;; esac
	command -v "$GODOT" >/dev/null || die "找不到 godot，請用 GODOT=路徑 指定"
	work="$(mktemp -d)"
	trap 'rm -rf "$work" "$project/build_info.json"' EXIT
	mkdir "$work/up"

	echo "1/4 檢查機器…"
	run 'test "$(uname -m)" = x86_64 && command -v apt-get >/dev/null' >/dev/null \
		|| die "連不上機器，或它不是 x86_64 的 Debian／Ubuntu"
	local version file sum
	version="$(sed -n 's/^VERSION=//p' "$here/setup.sh")"
	sum="$(sed -n 's/^SHA512=//p' "$here/setup.sh")"
	file="Godot_v${version}-stable_linux.x86_64"
	# 中國大陸的機器常常連不上 GitHub，所以由這台電腦下載再傳過去。
	if ! run "test -x /opt/bombgame/$file" >/dev/null 2>&1; then
		curl -fsSL --retry 3 -o "$work/up/godot.zip" "https://github.com/godotengine/godot/releases/download/${version}-stable/${file}.zip"
		echo "$sum  $work/up/godot.zip" | shasum -a 512 -c - >/dev/null || die "Godot 下載檔校驗不符"
	fi

	echo "2/4 打包伺服器…"
	"$here/build_info.sh" "$project"
	GODOT_MCP_RUNTIME=0 "$GODOT" --headless --path "$project" --export-pack Server "$work/up/server.pck" \
		>"$work/export.log" 2>&1 || { tail -20 "$work/export.log" >&2; die "打包失敗"; }
	[ -s "$work/up/server.pck" ] || { tail -20 "$work/export.log" >&2; die "打包沒有產生檔案"; }
	echo "BOMBGAME_ARGS=--port=$PORT --rooms=$ROOMS --metrics=/var/lib/bombgame/metrics --region=aliyun-${REGION:-unknown} --machine=${MACHINE:-aliyun} --variant=${VARIANT:-baseline}" >"$work/up/bombgame.env"
	cp "$here/setup.sh" "$here/bombgame.service" "$work/up/"
	COPYFILE_DISABLE=1 tar -C "$work/up" -czf "$work/bombgame-upload.tgz" .

	echo "3/4 上傳…"
	push "$work/bombgame-upload.tgz" /root/

	echo "4/4 安裝並啟動…"
	run 'rm -rf /root/bombgame-upload && mkdir /root/bombgame-upload && tar -C /root/bombgame-upload -xzf /root/bombgame-upload.tgz && bash /root/bombgame-upload/setup.sh; code=$?; rm -rf /root/bombgame-upload /root/bombgame-upload.tgz; exit $code' 600
	local ip
	ip="$(address)"
	echo
	echo "伺服器位址：${ip:-查不到，請看阿里雲控制台}（UDP ${PORT}）"
	echo "安全組（輕量伺服器叫防火牆）要放行 UDP ${PORT} 到 $((PORT + 64))，否則玩家連不上。"
}

probe() {
	local ip
	ip="$(address)"
	[ -n "$ip" ] || die "查不到對外位址，請用 HOST=位址 指定"
	HOST="$ip" PORT="$PORT" GODOT="$GODOT" "$here/gcp.sh" "$@"
}

metrics() {
	local out="$project/build/metrics/aliyun-${ID:-${SSH#*@}}"
	mkdir -p "$out"
	echo '*' >"$project/build/.gitignore"
	touch "$project/build/.gdignore"
	# 只抓上次之後有變動的檔案，多抓一小時以防兩邊時鐘不同。
	local since=0 now
	[ ! -f "$out/.pulled" ] || since=$(($(cat "$out/.pulled") - 3600))
	now="$(date +%s)"
	run "tar -C /var/lib/bombgame/metrics --newer-mtime=@$since --warning=no-file-changed -czf /root/bombgame-metrics.tgz . || [ \$? = 1 ]" 300
	pull /root/bombgame-metrics.tgz "$out.tgz"
	run 'rm -f /root/bombgame-metrics.tgz'
	tar -C "$out" -xzf "$out.tgz"
	rm "$out.tgz"
	echo "$now" >"$out/.pulled"
	echo "錄影 $(find "$out" -name "*.bgt" | wc -l | tr -d " ") 場，轉成 CSV：tools/net_tape.sh export $out"
	python3 "$project/tools/net_report.py" "$out"
}

case "${1:-}" in up|check|load|logs|metrics) ;; *) sed -n '2,9p' "$0"; exit 1 ;; esac
if [ -n "$SSH" ]; then
	case "$SSH" in -*|*[!A-Za-z0-9.@_-]*) die "SSH 要寫成 root@位址" ;; esac
else
	command -v "$WORKBENCH" >/dev/null || die "找不到 workbench，請先安裝阿里雲 Workbench CLI"
	case "$ID" in ''|*[!A-Za-z0-9-]*) die "請用 ID=實例編號 或 SSH=root@位址 指定機器" ;; esac
fi
case "$1" in
	up) up ;;
	check) probe check ;;
	load) probe load "${2:-4}" ;;
	logs) run 'journalctl -u bombgame -n 60 --no-pager' ;;
	metrics) metrics ;;
esac
