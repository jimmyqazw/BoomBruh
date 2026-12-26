#!/bin/bash
# 把遊戲打包成可以連線的 Mac App（Apple 晶片），放在 build/。用電腦裡的 Godot 4.8，不必下載匯出範本。
#   tools/deploy/build_mac.sh
set -euo pipefail

GODOT_APP="${GODOT_APP:-/Applications/Godot.app}"
here="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$here/../.." && pwd)"
out="$project/build"
app="$out/Bombgame.app"

die() { echo "錯誤：$*" >&2; exit 1; }
[ -x "$GODOT_APP/Contents/MacOS/Godot" ] || die "找不到 ${GODOT_APP}，請用 GODOT_APP=路徑 指定"

mkdir -p "$out"
echo '*' >"$out/.gitignore"      # 產生的檔案不進版本庫
touch "$out/.gdignore"          # Godot 也不要匯入它
work="$(mktemp -d)"
trap 'rm -rf "$work" "$project/build_info.json"' EXIT

echo "1/3 打包遊戲內容…"
"$here/build_info.sh" "$project"
GODOT_MCP_RUNTIME=0 "$GODOT_APP/Contents/MacOS/Godot" --headless --path "$project" --export-pack Game "$work/Bombgame.pck" \
	>"$work/export.log" 2>&1 || { tail -20 "$work/export.log" >&2; die "打包失敗"; }
[ -s "$work/Bombgame.pck" ] || { tail -20 "$work/export.log" >&2; die "打包沒有產生檔案"; }

echo "2/3 組成 App…"
new="$work/Bombgame.app"
mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources"
cp "$GODOT_APP/Contents/MacOS/Godot" "$new/Contents/MacOS/Bombgame"
cp "$work/Bombgame.pck" "$new/Contents/Resources/Bombgame.pck"
cat >"$new/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>Bombgame</string>
	<key>CFBundleIdentifier</key><string>game.bombgame.test</string>
	<key>CFBundleName</key><string>Bombgame</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>0.1</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>LSApplicationCategoryType</key><string>public.app-category.action-games</string>
	<key>LSMinimumSystemVersion</key><string>13.0</string>
	<key>NSHighResolutionCapable</key><true/>
	<key>NSPrincipalClass</key><string>NSApplication</string>
	<key>NSLocalNetworkUsageDescription</key><string>連到同一個網路裡的對戰伺服器。</string>
</dict>
</plist>
P
codesign --force --sign - "$new" 2>/dev/null || die "簽章失敗"
codesign --verify --strict "$new" || die "簽章不正確"

echo "3/3 壓縮…"
rm -rf "$app" "$out/Bombgame-mac.zip"
mv "$new" "$app"
ditto -c -k --keepParent "$app" "$out/Bombgame-mac.zip"
echo "完成：$app"
echo "傳給朋友：$out/Bombgame-mac.zip"
