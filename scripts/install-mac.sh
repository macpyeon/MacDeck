#!/bin/zsh
# 맥 앱을 빌드해 /Applications 에 설치하고 다시 연다.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(./scripts/build-app.sh | tee /dev/stderr | sed -n 's/^✓ //p')
DEST=/Applications/MacPyeonDeck.app
osascript -e 'if application id "kr.macpyeon.MacPyeonDeck" is running then tell application id "kr.macpyeon.MacPyeonDeck" to quit' >/dev/null 2>&1 || pkill -x MacPyeonDeck || true
for i in {1..30}; do pgrep -x MacPyeonDeck >/dev/null || break; sleep 0.1; done
rm -rf "$DEST"
ditto "$OUT" "$DEST"
open "$DEST"
echo "✓ $DEST"
