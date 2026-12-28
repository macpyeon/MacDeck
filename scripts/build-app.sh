#!/bin/zsh
# 맥 앱을 build/MacPyeonDeck.app 으로 묶는다.  CONFIG=debug ./scripts/build-app.sh → 개발용
# UNLIMITED=1 이면 5칸 제한 없이 빌드한다. 배포판에는 쓰지 않는다.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=${CONFIG:-release}
APP=build/MacPyeonDeck.app
FLAGS=()
[[ "${UNLIMITED:-0}" == 1 ]] && FLAGS=(-Xswiftc -DUNLIMITED)
swift build -c "$CONFIG" "${FLAGS[@]}" --product MacPyeonDeck
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c "$CONFIG" --show-bin-path)/MacPyeonDeck" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
# Apple 개발용 인증서(Xcode에 로그인하면 생김)로 서명한다. 자체 서명이나 임시 서명은 다시 빌드할 때마다
# 키체인 암호와 손쉬운 사용 권한을 다시 묻는다. 공개 배포에는 Developer ID를 따로 쓴다.
ID=${SIGN_ID:-$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')}
[[ -n "$ID" ]] || echo "  (개발용 인증서가 없어 임시 서명해요. 권한을 매번 다시 허용해야 할 수 있어요)"
codesign --force --sign "${ID:--}" "$APP"
echo "✓ $APP"
