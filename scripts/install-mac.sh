#!/bin/zsh
# 맥 앱을 빌드해 /Applications 에 설치하고 다시 연다. 개발용이라 칸 제한이 없다.
# 배포판처럼 5칸으로 시험하려면 UNLIMITED=0 ./scripts/install-mac.sh
set -euo pipefail
cd "$(dirname "$0")/.."
UNLIMITED=${UNLIMITED:-1} ./scripts/build-app.sh
DEST=/Applications/MacPyeonDeck.app
osascript -e 'if application id "kr.macpyeon.MacPyeonDeck" is running then tell application id "kr.macpyeon.MacPyeonDeck" to quit' >/dev/null 2>&1 || pkill -x MacPyeonDeck || true
for i in {1..30}; do pgrep -x MacPyeonDeck >/dev/null || break; sleep 0.1; done
rm -rf "$DEST"
ditto build/MacPyeonDeck.app "$DEST"
open "$DEST"
echo "✓ $DEST"
