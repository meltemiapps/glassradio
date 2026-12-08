#!/bin/zsh
# Captures design-review screenshots: scripts/screenshots.sh <ios|ipad|mac> [languages...]
# Output: qa/screenshots/<device>/<lang>-<style>-<scene>.png
set -uo pipefail
cd "$(dirname "$0")/.."
device=$1; shift
langs=("${@:-en-GB el es-MX}"); [[ $# -eq 0 ]] && langs=(en-GB el es-MX)
mkdir -p "qa/screenshots/$device"
for lang in $langs; do
  TEST_RUNNER_GR_LANG=$lang ./scripts/test.sh ui $device -only-testing:GlassRadioUITests/ScreenshotTests >/dev/null 2>&1
  result=$(ls -td build/results/ui-$device-*.xcresult | head -1)
  out="build/tmp/shots-$device-$lang"; rm -rf "$out"
  xcrun xcresulttool export attachments --path "$result" --output-path "$out" >/dev/null 2>&1
  python3 - "$out" "qa/screenshots/$device" <<'PY'
import json, os, shutil, sys
src, dst = sys.argv[1], sys.argv[2]
manifest = json.load(open(os.path.join(src, "manifest.json")))
n = 0
for test in manifest:
    for a in test.get("attachments", []):
        name = a.get("suggestedHumanReadableName", "")
        base = name.split("_")[0] if "_" in name else os.path.splitext(name)[0]
        shutil.copy(os.path.join(src, a["exportedFileName"]), os.path.join(dst, base + ".png")); n += 1
print(f"{src}: {n} screenshots")
PY
done
