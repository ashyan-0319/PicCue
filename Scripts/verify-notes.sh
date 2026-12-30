#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/output/拾图 AI 验证版.app/Contents/MacOS/AshSnap"
[[ -x "$app" ]] || ./Scripts/dev.sh build
out="$PWD/qa/${1:-notes}"
mkdir -p "$out"
stage() {
 local name=$1
 shift
 mkdir -p "$out/$name"
 echo "Checking $name"
 (cd "$out/$name"; "$app" --self-test --notes --photo "$@" > checks.log 2>&1 || { tail -45 checks.log; exit 1; }; tail -1 checks.log)
}
stage text-light --text-tools
stage text-dark --text-tools --dark
stage text-small --text-tools --compact --dark
stage popup-light --notes-window
stage popup-dark --notes-window --default-theme
stage popup-small --notes-window --dark --compact --large
stage popup-mask --notes-window --notes-key
stage popup-both --notes-window --notes-key --both-visible
stage overlay
stage dense --compact --dark --large
stage masked --notes-key
stage sample --notes-sample
stage night --dark
stage sample-dark --notes-sample --dark
if [[ "${CHECK_PINYIN:-0}" == 1 ]]; then
 stage pinyin-text --text-tools --notes-ime
 stage pinyin-sticker --text-tools --notes-ime --pin-level
 stage pinyin-inline --notes-ime
 stage pinyin-inline-pin --notes-ime --pin-level
 stage pinyin-window --notes-window --notes-ime
fi
echo 'PASS all notes windows'
