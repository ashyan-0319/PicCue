#!/bin/zsh
# Self-test with built-in fixtures and an explicit CPU. Never touches the installed app.
set -euo pipefail
cd "${0:A:h:h}"
cpu="${1:-$(/usr/bin/uname -m)}"
case "$cpu" in x86_64|arm64) ;; *) echo 'Expected x86_64 or arm64' >&2; exit 2;; esac
bundle="$PWD/output/拾图 AI 验证版.app"
./Scripts/verify-universal.sh "$bundle"
app="$bundle/Contents/MacOS/AshSnap"
[[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist")" == local.ashyan.AshSnapWorkspace.testing ]]
mkdir -p qa
out="$(/usr/bin/mktemp -d "$PWD/qa/$cpu.XXXXXXXX")"
echo "$out"
export NSUnbufferedIO=YES
check_case() {
  local name="$1"
  shift
  mkdir -p "$out/$name"
  echo "Checking $cpu / $name"
  (cd "$out/$name"
   /usr/bin/arch "-$cpu" "$app" --self-test "$@" >checks.log 2>&1 || { tail -30 checks.log; exit 1; }
   grep -Fxq "AshSnap self-test cpu=$cpu" checks.log || { tail -20 checks.log; exit 1; }
   tail -1 checks.log)
}
check_case permissions --permissions
check_case keys --keys
check_case selection --quick --check
check_case history --history --photo --dark
check_case settings --settings --photo --dark
check_case compact --settings --photo --compact --large
check_case paired --pin-compare --photo --dark
check_case notes --notes --notes-window --photo --dark
check_case inline --notes --compact
echo "PASS $cpu"
