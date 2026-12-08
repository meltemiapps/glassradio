#!/bin/zsh
# Runs tests. Usage: scripts/test.sh [unit|ui|all] [ios|ipad|mac] [extra xcodebuild args...]
# Simulators are reused (iPhone 17 Pro, iPad Pro 13-inch (M5)); results go to build/results.
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
export TMPDIR="$ROOT/build/tmp"; mkdir -p "$TMPDIR" build/logs build/results
kind=${1:-all}; platform=${2:-ios}; shift $(( $# >= 2 ? 2 : $# ))
sim() { xcrun simctl list devices available | grep -F "$1 (" | grep -v unavailable | head -1 | grep -oE '[0-9A-F-]{36}'; }
case $platform in
  ios)  dest="id=$(sim 'iPhone 17 Pro')" ; signing=(CODE_SIGNING_ALLOWED=NO) ;;
  ipad) dest="id=$(sim 'iPad Pro 13-inch (M5)')" ; signing=(CODE_SIGNING_ALLOWED=NO) ;;
  mac)  dest="platform=macOS" ; signing=(-allowProvisioningUpdates) ;;
esac
case $kind in
  unit) scheme="Glass Radio Unit"; only=() ;;
  ui)   scheme="Glass Radio"; only=(-only-testing:GlassRadioUITests) ;;
  all)  scheme="Glass Radio"; only=() ;;
esac
stamp=$(date +%Y%m%d-%H%M%S)
result="build/results/$kind-$platform-$stamp.xcresult"
xcodegen generate --quiet
xcodebuild test -project GlassRadio.xcodeproj -scheme "$scheme" -destination "$dest" \
  -derivedDataPath "$ROOT/build/DerivedData" -clonedSourcePackagesDirPath "$ROOT/build/SourcePackages" \
  -resultBundlePath "$result" $only $signing "$@" > "build/logs/test-$kind-$platform.log" 2>&1
rc=$?
echo "$kind/$platform: exit $rc → $result"
grep -E "Test run with|Executed [0-9]+ tests?, with|✘|error:" "build/logs/test-$kind-$platform.log" | grep -v "Executed 0 tests" | sort -u | tail -15
exit $rc
