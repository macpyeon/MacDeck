#!/bin/zsh
# 맥 앱을 build/MacPyeonDeck.app 으로 묶는다.
# CONFIG=debug(개발용 옵션 포함)나 UNLIMITED=1(칸 제한 없음)은 배포판과 섞이지 않게 build/dev/ 에 따로 만든다.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=${CONFIG:-release}
APP=build/MacPyeonDeck.app
[[ "$CONFIG" == release && "${UNLIMITED:-0}" != 1 ]] || APP=build/dev/MacPyeonDeck.app
FLAGS=()
[[ "${UNLIMITED:-0}" == 1 ]] && FLAGS=(-Xswiftc -DUNLIMITED)
swift build -c "$CONFIG" "${FLAGS[@]}" --product MacPyeonDeck
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c "$CONFIG" --show-bin-path)/MacPyeonDeck" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
[[ "$APP" != build/dev/* ]] || plutil -insert MacPyeonDeckDevBuild -bool YES "$APP/Contents/Info.plist"
# Apple 개발용 인증서(Xcode에 로그인하면 생김)로 서명한다. 자체 서명이나 임시 서명은 다시 빌드할 때마다
# 키체인 암호와 손쉬운 사용 권한을 다시 묻는다. 공개 배포에는 Developer ID를 따로 쓴다.
ID=${SIGN_ID:-$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')}
[[ -n "$ID" ]] || echo "  (개발용 인증서가 없어 임시 서명해요. 권한을 매번 다시 허용해야 할 수 있어요)"
# 강화된 런타임: 다른 프로그램이 이 앱에 코드를 끼워 넣어 권한을 빌려 쓰지 못하게 한다.
codesign --force --options runtime --sign "${ID:--}" "$APP"
echo "✓ $APP"
