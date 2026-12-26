#!/bin/bash
# 量這台電腦到各地機房的來回時間，用來決定伺服器放哪裡（T-735）。每個玩家各跑一次，先關掉 VPN 與代理。
# 量的是同城市的 AWS 公開測試端點，用來估計 Google Cloud 同城市機房的延遲。
#   tools/deploy/regions.sh
set -uo pipefail

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
via="$(route -n get 1.1.1.1 2>/dev/null | awk '/interface:/ {print $2}')"
case "$via" in utun*|ppp*|ipsec*) echo "注意：現在走 VPN（${via}），量到的是 VPN 路線。" ;; esac

while read -r aws zone city; do
	(
		url="https://ec2.$aws.amazonaws.com/ping"
		urls=()
		for _ in 1 2 3 4 5 6 7 8 9 10 11; do urls+=(-o /dev/null "$url"); done
		# 同一條連線問很多次，第一次不算：之後就是單純的來回。
		curl --noproxy '*' -sS -m 20 -w '%{http_code} %{time_starttransfer} %{time_pretransfer}\n' "${urls[@]}" 2>/dev/null \
			| awk '$1 == 200 && NR > 1 {print ($2 - $3) * 1000}' | sort -n \
			| awk -v z="$zone" -v c="$city" '{v[NR] = $1} END {if (NR) printf "%d ms\t%s\tZONE=%s\n", v[int((NR + 1) / 2)], c, z; else printf "99999 連不到\t%s\tZONE=%s\n", c, z}' >"$work/$zone"
	) &
done <<'L'
ap-east-2 asia-east1-b 台灣
ap-east-1 asia-east2-a 香港
ap-northeast-1 asia-northeast1-b 東京
ap-northeast-3 asia-northeast2-a 大阪
ap-northeast-2 asia-northeast3-a 首爾
ap-southeast-1 asia-southeast1-b 新加坡
us-west-2 us-west1-b 美國奧勒岡
L
wait
sort -n "$work"/* | sed 's/^99999 //'
