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
trap 'kill $SERVER 2>/dev/null' EXIT
# run <테스트 묶음> [시험용 맥 옵션]
run() {
  local log=build/ios-test/$1.log result=build/ios-test/$1.xcresult
  .build/debug/deckprobe serve ${2:-} > "$log" & SERVER=$!
  for i in {1..50}; do [[ -s "$log" ]] && break; sleep 0.1; done
  # 지난 시험의 버튼판이 남지 않게 새로 설치한 상태에서 시작한다.
  xcrun simctl uninstall "$SIM" kr.macpyeon.deck.dev 2>/dev/null
  # 시험용 결제는 앱이 이미 설치돼 있어야 적용된다.
  xcrun simctl install "$SIM" build/ios-test/Build/Products/Debug-iphonesimulator/MacPyeonDeck.app
  rm -rf "$result"
  TEST_RUNNER_PAIR_CODE=$(head -1 "$log") xcodebuild "${common[@]}" -only-testing:"UITests/$1" -resultBundlePath "$result" test-without-building
  local code=$?
  kill $SERVER 2>/dev/null
  sed 1d "$log"
  [[ $code == 0 ]] && echo "✓ $1 통과" || { echo "✗ $1 실패"; FAILED=1; }
}
FAILED=0
# 하나만 돌리려면: ONLY=SubscriptionTests ./scripts/test-ios.sh
[[ -n "${ONLY:-}" && "$ONLY" != EditingTests ]] || run EditingTests
[[ -n "${ONLY:-}" && "$ONLY" != SubscriptionTests ]] || run SubscriptionTests full
exit $FAILED
