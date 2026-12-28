#!/bin/zsh
# 시뮬레이터에서 아이폰 화면을 직접 눌러 보는 테스트. 실제 버튼판은 건드리지 않는다.
set -uo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
SIM=${SIM:-$(xcrun simctl list devices available | grep -m1 -oE 'iPhone [^(]*\([0-9A-F-]{36}' | grep -oE '[0-9A-F-]{36}$')}
[[ -n "$SIM" ]] || { echo "✗ 아이폰 시뮬레이터가 없어요"; exit 1; }
xcrun simctl boot "$SIM" 2>/dev/null
common=(-quiet -project iOS/MacPyeonDeck.xcodeproj -scheme MacPyeonDeck -destination "id=$SIM" -derivedDataPath build/ios-test)
swift build --product deckprobe >/dev/null && xcodebuild "${common[@]}" build-for-testing || exit 1
LOG=build/ios-test/serve.log
.build/debug/deckprobe serve > "$LOG" & SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT
for i in {1..50}; do [[ -s "$LOG" ]] && break; sleep 0.1; done
# 지난 시험의 버튼판이 남지 않게 새로 설치한 상태에서 시작한다.
xcrun simctl uninstall "$SIM" kr.macpyeon.deck.dev 2>/dev/null
rm -rf build/ios-test/result.xcresult
TEST_RUNNER_PAIR_CODE=$(head -1 "$LOG") xcodebuild "${common[@]}" -resultBundlePath build/ios-test/result.xcresult test-without-building
CODE=$?
sed 1d "$LOG"
[[ $CODE == 0 ]] && echo "✓ 아이폰 화면 테스트 통과"
exit $CODE
