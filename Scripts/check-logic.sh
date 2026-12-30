#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
for source in Web/*.js Web/Notes/*.js Web/Compare/*.js; do node --check "$source"; done
plutil -lint Info.plist
mkdir -p qa
node Scripts/guide.cjs
node Scripts/notch-preview.cjs
for name in preferences notes compare guide notch-preview; do
  echo "Testing $name"
  node "Tests/$name.cjs"
done
