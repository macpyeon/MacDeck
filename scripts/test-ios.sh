#!/bin/zsh
# 시뮬레이터에서 아이폰 화면을 직접 눌러 보는 테스트. 실제 버튼판은 건드리지 않는다.
# 묶음마다 다른 시뮬레이터에서 동시에 돌린다. 하나만: ONLY=SubscriptionTests ./scripts/test-ios.sh
set -uo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
suites=(EditingTests SubscriptionTests SliderTests GuideTests)
[[ -n "${ONLY:-}" ]] && suites=($ONLY)
sims=(${(f)"$(xcrun simctl list devices available | grep -oE 'iPhone [^(]*\([0-9A-F-]{36}' | grep -oE '[0-9A-F-]{36}$')"})
[[ -n "${sims:-}" ]] || { echo "✗ 아이폰 시뮬레이터가 없어요"; exit 1; }
common=(-quiet -project iOS/MacPyeonDeck.xcodeproj -scheme MacPyeonDeck -derivedDataPath build/ios-test)
swift build --product deckprobe >/dev/null && xcodebuild "${common[@]}" -destination "id=$sims[1]" build-for-testing || exit 1
# run <테스트 묶음> <시뮬레이터>
run() {
  local sim=$2 log=build/ios-test/$1.log result=build/ios-test/$1.xcresult mode=
  [[ $1 == SubscriptionTests ]] && mode=full # 무료 칸이 모두 찬 버튼판
  : > "$log"
  .build/debug/deckprobe serve $mode > "$log" & local server=$!
  trap "kill $server 2>/dev/null" EXIT
  for i in {1..50}; do [[ -s "$log" ]] && break; sleep 0.1; done
  xcrun simctl bootstatus "$sim" -b >/dev/null 2>&1
  # 지난 시험의 버튼판이 남지 않게 새로 설치한 상태에서 시작한다. 시험용 결제는 앱이 이미 설치돼 있어야 적용된다.
  xcrun simctl uninstall "$sim" kr.macpyeon.deck.dev 2>/dev/null
  xcrun simctl install "$sim" build/ios-test/Build/Products/Debug-iphonesimulator/MacPyeonDeck.app
  rm -rf "$result"
  TEST_RUNNER_PAIR_CODE=$(head -1 "$log") xcodebuild "${common[@]}" -destination "id=$sim" -only-testing:"UITests/$1" \
    -resultBundlePath "$result" test-without-building > "$log.out" 2>&1
  local code=$?
  [[ $code == 0 ]] && echo "✓ $1 통과" || { grep -E "error:|failed" "$log.out" | head -5; echo "✗ $1 실패 (자세히: $log, $result)"; }
  return $code
}
jobs=()
for i in {1..$#suites}; do
  # 시뮬레이터가 모자라면 차례로 돌린다.
  (( i > $#sims )) && wait
  (run $suites[i] $sims[(i-1)%$#sims+1]) & jobs+=($!)
done
FAILED=0
for job in $jobs; do wait $job || FAILED=1; done
exit $FAILED
