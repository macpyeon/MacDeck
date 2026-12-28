#!/bin/zsh
# 테스트 실행. Command Line Tools만 있어도 동작한다.
set -e
cd "$(dirname "$0")/.."
FLAGS=()
DEV=/Library/Developer/CommandLineTools/Library/Developer
if [[ "$(xcode-select -p)" == */CommandLineTools && -d "$DEV/Frameworks/Testing.framework" ]]; then
  FLAGS=(-Xswiftc -F$DEV/Frameworks -Xlinker -F$DEV/Frameworks
    -Xlinker -rpath -Xlinker $DEV/Frameworks -Xlinker -rpath -Xlinker $DEV/usr/lib)
fi
exec swift test "${FLAGS[@]}" "$@"
