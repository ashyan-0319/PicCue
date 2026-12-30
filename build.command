#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
OUT="${1:-$PWD/output}"
mkdir -p "$OUT"
app="$OUT/拾图 AI 验证版.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
for resource in Tour/two.webp Tour/slide.webp Compare/index.html Compare/compare.css Compare/compare.js native-icons.json Notes/notes.html Notes/notes.js Notes/notes.css Notes/example.png Notes/reference.png theme.css preferences.js preferences.css Lake.png toolbar.js align.js icons.js index.html; do
    test -s "Web/$resource"
done
# Build both CPU targets regardless of the computer running this script.
# Keep slices separate until both have linked successfully. Always sign after lipo.
deployment="$(/usr/bin/plutil -extract LSMinimumSystemVersion raw Info.plist)"
mkdir -p "$OUT/Slices"
sources=(main.swift Controls.swift Quick*.swift Vendor/HotKey/*.swift)
for cpu in x86_64 arm64; do
  echo "Building $cpu (macOS $deployment+)"
  xcrun swiftc -swift-version 5 -target "$cpu-apple-macosx$deployment" \
    -module-name AshSnap -module-cache-path "$OUT/ModuleCache/$cpu" -O -whole-module-optimization \
    "${sources[@]}" -o "$OUT/Slices/AshSnap-$cpu"
done
xcrun lipo -create "$OUT/Slices/AshSnap-x86_64" "$OUT/Slices/AshSnap-arm64" -output "$app/Contents/MacOS/AshSnap"
cp Info.plist "$app/Contents/"
/usr/bin/plutil -replace CFBundleIdentifier -string local.ashyan.AshSnapWorkspace.testing "$app/Contents/Info.plist"
/usr/bin/plutil -replace CFBundleName -string "拾图 AI 验证版" "$app/Contents/Info.plist"
/usr/bin/plutil -replace CFBundleDisplayName -string "拾图 AI 验证版" "$app/Contents/Info.plist"
cp -R Web Notices AshSnap.icns "$app/Contents/Resources/"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
./Scripts/verify-universal.sh "$app"
echo "$app"
