#!/bin/zsh
# 아이폰 앱을 빌드해 연결된 아이폰에 설치하고 연다. 무료 계정이면 7일마다 다시 실행한다.
# 팀 번호는 저장소에 남기지 않고 Xcode에 로그인된 계정에서 읽는다. 여러 개면 TEAM=… 으로 지정.
#   DEVICE=<아이폰 UDID> ./scripts/install-ios.sh
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
TEAM=${TEAM:-$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier | awk -F'[ =;"]+' '/teamID/{print $3; exit}')}
: ${DEVICE:?연결된 아이폰의 UDID를 DEVICE로 넘겨 주세요 (xcrun devicectl list devices)}
xcodebuild -quiet -project iOS/MacPyeonDeck.xcodeproj -scheme MacPyeonDeck -destination "generic/platform=iOS" \
  -derivedDataPath build/ios -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM" build
APP=build/ios/Build/Products/Debug-iphoneos/MacPyeonDeck.app
xcrun devicectl device install app --device "$DEVICE" "$APP"
xcrun devicectl device process launch --terminate-existing --device "$DEVICE" kr.macpyeon.deck.dev
