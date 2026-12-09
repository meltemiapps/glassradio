#!/bin/zsh
# Builds Glass Radio for the iOS Simulator, macOS and (with `tv`) the tvOS Simulator (Debug unless CONFIG=Release). Logs in build/logs.
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
export TMPDIR="$ROOT/build/tmp"
mkdir -p build/logs "$TMPDIR"
CONFIG="${CONFIG:-Debug}"
xcodegen generate --quiet
overall=0
run() {
  local name=$1 destination=$2
  local log="build/logs/build-$name-$CONFIG.log"
  local scheme="Glass Radio"; [[ $name == tv ]] && scheme="Glass Radio TV"
  xcodebuild build -project GlassRadio.xcodeproj -scheme "$scheme" -configuration "$CONFIG" \
    -destination "$destination" -derivedDataPath "$ROOT/build/DerivedData" \
    -clonedSourcePackagesDirPath "$ROOT/build/SourcePackages" \
    $([[ $name == mac ]] && echo -allowProvisioningUpdates) CODE_SIGNING_ALLOWED=$([[ $name == mac ]] && echo YES || echo NO) > "$log" 2>&1
  local rc=$?
  local errors=$(grep -c " error: " "$log"); local warnings=$(grep -E " warning: " "$log" | grep -v "appintentsmetadataprocessor" | sort -u | wc -l | tr -d ' ')
  echo "$name: exit $rc, errors $errors, warnings $warnings ($log)"
  [[ $rc -ne 0 ]] && overall=1
}
targets=("${@:-ios}")
[[ $# -eq 0 ]] && targets=(ios mac)
for t in $targets; do
  case $t in
    ios) run ios 'generic/platform=iOS Simulator' ;;
    mac) run mac 'platform=macOS' ;;
    tv) run tv 'generic/platform=tvOS Simulator' ;;
  esac
done
exit $overall
