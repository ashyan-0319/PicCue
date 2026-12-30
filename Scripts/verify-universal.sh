#!/bin/zsh
# Pass an app bundle for a read-only check. The default is the isolated test app.
set -euo pipefail
app="${1:-${0:A:h:h}/output/拾图 AI 验证版.app}"
bin="$app/Contents/MacOS/AshSnap"
minimum="$(/usr/bin/plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")"
[[ -x "$bin" && "$minimum" == 14.0 ]]
targets="$(xcrun lipo -archs "$bin")"
for cpu in x86_64 arm64; do
  [[ " $targets " == *" $cpu "* ]] || { echo "Missing $cpu" >&2; exit 1; }
  target="$(xcrun vtool -arch "$cpu" -show-build "$bin" | /usr/bin/awk '$1=="minos" {print $2}')"
  [[ "$target" == "$minimum" ]] || { echo "$cpu macOS $target inconsistent with $minimum" >&2; exit 1; }
  xcrun otool -arch "$cpu" -L "$bin" | /usr/bin/awk 'NR>1 && $1 !~ /^\/(usr\/lib|System\/Library)\// {print "Unexpected dependency:",$1; exit 1}'
  echo "Verified $cpu, macOS $target+, system libraries only"
done
/usr/bin/codesign --verify --all-architectures --deep --strict "$app"
