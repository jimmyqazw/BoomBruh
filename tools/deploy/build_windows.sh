#!/bin/bash
# 在 Mac 上打包可以連線的 Windows 版（64 位元），放在 build/。用官方的 Windows 版 Godot 4.8，不必下載匯出範本。
#   tools/deploy/build_windows.sh
# 第一次會從 Godot 官方 GitHub 下載約 70 MB；已經有檔案的話：GODOT_ZIP=路徑 tools/deploy/build_windows.sh
set -euo pipefail

FILE="Godot_v4.8-stable_win64.exe"
SHA512=77434f7784af1cdec189904028a8ba1fe491c101d95eed480f9fe09d960eb33c06bd1115b03f5ad70a644315973b869296eb1cc9b8be45940b0acce4a0dd9b7a
GODOT="${GODOT:-godot}"
here="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$here/../.." && pwd)"
out="$project/build"
zip="${GODOT_ZIP:-$out/godot-windows/$FILE.zip}"

die() { echo "錯誤：$*" >&2; exit 1; }

mkdir -p "$out"
echo '*' >"$out/.gitignore"      # 產生的檔案不進版本庫
touch "$out/.gdignore"          # Godot 也不要匯入它
work="$(mktemp -d)"
trap 'rm -rf "$work" "$project/build_info.json"' EXIT

echo "1/3 準備 Windows 版 Godot…"
if [ ! -f "$zip" ]; then
	mkdir -p "$(dirname "$zip")"
	curl -fL --retry 3 -o "$work/godot.zip" "https://github.com/godotengine/godot/releases/download/4.8-stable/$FILE.zip"
	mv "$work/godot.zip" "$zip"
fi
[ "$(shasum -a 512 "$zip" | cut -d' ' -f1)" = "$SHA512" ] || die "$zip 和官方檔案不符，請刪除後重試"

echo "2/3 打包遊戲內容…"
"$here/build_info.sh" "$project"
new="$work/Bombgame"
mkdir -p "$new"
unzip -q -j "$zip" "$FILE" -d "$work"
mv "$work/$FILE" "$new/Bombgame.exe"
GODOT_MCP_RUNTIME=0 "$GODOT" --headless --path "$project" --export-pack Game "$new/Bombgame.pck" \
	>"$work/export.log" 2>&1 || { tail -20 "$work/export.log" >&2; die "打包失敗"; }
[ -s "$new/Bombgame.pck" ] || { tail -20 "$work/export.log" >&2; die "打包沒有產生檔案"; }
printf '\xef\xbb\xbf先把整個資料夾解壓縮，再打開 Bombgame.exe（Bombgame.pck 要放在旁邊）。\r\n出現「Windows 已保護您的電腦」時，按「其他資訊」→「仍要執行」。\r\n出現防火牆詢問時，按「允許」。\r\n' >"$new/README.txt"

echo "3/3 壓縮…"
rm -rf "$out/Bombgame-windows" "$out/Bombgame-windows.zip"
(cd "$work" && zip -q -r "$out/Bombgame-windows.zip" Bombgame)
mv "$new" "$out/Bombgame-windows"
echo "完成，傳給朋友：$out/Bombgame-windows.zip"
