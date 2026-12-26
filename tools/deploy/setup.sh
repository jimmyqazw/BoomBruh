#!/bin/bash
# 在虛擬機上安裝並啟動對戰伺服器（由 gcp.sh 或 aliyun.sh 執行，可重複執行）。
set -euo pipefail

VERSION=4.8
SHA512=3b56f9fe8f0ea24c9af9ed820d6f7897664aef4aa0fba5fa8cfc2ed6022782bba1a7a1ca69b940e680b0e942b3e154c651db1609c9eb9c96f31f2fad8352193b
FILE="Godot_v${VERSION}-stable_linux.x86_64"
here="$(cd "$(dirname "$0")" && pwd)"

[ "$(uname -m)" = x86_64 ] || { echo "這台虛擬機是 $(uname -m)，伺服器需要 x86_64（例如 E2、N2、N2D 機型）" >&2; exit 1; }
command -v apt-get >/dev/null || { echo "需要 Debian 或 Ubuntu 的虛擬機" >&2; exit 1; }

mkdir -p /opt/bombgame
if [ ! -x "/opt/bombgame/$FILE" ]; then
	apt-get update -q
	DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends ca-certificates curl unzip libfontconfig1
	work="$(mktemp -d)"
	trap 'rm -rf "$work"' EXIT
	if [ -f "$here/godot.zip" ]; then
		cp "$here/godot.zip" "$work/godot.zip"
	else
		curl -fsSL --retry 3 -o "$work/godot.zip" "https://github.com/godotengine/godot/releases/download/${VERSION}-stable/${FILE}.zip"
	fi
	echo "$SHA512  $work/godot.zip" | sha512sum -c -
	unzip -q "$work/godot.zip" -d "$work"
	install -m 755 "$work/$FILE" "/opt/bombgame/$FILE"
fi
ln -sfn "/opt/bombgame/$FILE" /opt/bombgame/godot
install -m 644 "$here/server.pck" /opt/bombgame/server.pck.new
mv /opt/bombgame/server.pck.new /opt/bombgame/server.pck
install -m 644 "$here/bombgame.env" /etc/bombgame.env
install -m 644 "$here/bombgame.service" /etc/systemd/system/bombgame.service
systemctl daemon-reload
systemctl enable -q bombgame
systemctl restart bombgame
# Only what this start wrote, not an earlier one.
run="$(systemctl show -p InvocationID --value bombgame)"
for _ in $(seq 30); do
	sleep 1
	said="$(journalctl _SYSTEMD_INVOCATION_ID="$run" --no-pager -o cat || true)"
	case "$said" in
		*連線伺服器已啟動*) echo "$said"; exit 0 ;;
	esac
done
journalctl -u bombgame -n 40 --no-pager
echo "伺服器沒有正常啟動" >&2
exit 1
