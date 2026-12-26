#!/bin/bash
# 打包前寫下這一版的編號，量測資料才知道是哪一版（T-741）。打包完由呼叫的腳本刪掉。
#   tools/deploy/build_info.sh <專案資料夾>
set -euo pipefail
cd "$1"
id="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
[ -z "$(git --no-optional-locks status --porcelain 2>/dev/null)" ] || id="$id-$(date +%Y%m%d%H%M)"
printf '{"build": "%s"}\n' "$id" >build_info.json
