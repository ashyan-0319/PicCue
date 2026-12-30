#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-build}" in
build) ./build.command ;;
test) shift; ./build.command; mkdir -p qa; cd qa; "../output/拾图 AI 验证版.app/Contents/MacOS/AshSnap" --self-test "$@" ;;
*) echo '请使用 build 或 test' >&2; exit 2;;
esac
