#!/bin/zsh
# 맥 앱을 build/MacPyeonDeck.app 으로 묶는다.  CONFIG=debug ./scripts/build-app.sh → 개발용
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=${CONFIG:-release}
APP=build/MacPyeonDeck.app
swift build -c "$CONFIG" --product MacPyeonDeck
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c "$CONFIG" --show-bin-path)/MacPyeonDeck" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
# 같은 인증서로 계속 서명해야 키체인·네트워크 허용이 다시 빌드해도 유지된다. 이 맥의 로컬 개발용 인증서만 쓴다.
ID=$(security find-certificate -c "${SIGN_NAME:-MacPyeon Local Signing}" -Z 2>/dev/null | awk '/SHA-1 hash:/ {print $3; exit}' || true)
codesign --force --sign "${ID:--}" "$APP"
echo "✓ $APP"
