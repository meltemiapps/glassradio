#!/bin/zsh
# Mac design-review and App Store screenshots: captures only the Glass Radio window (never the desktop), 1440×900 pt,
# scaled to 2880×1800. Usage: scripts/mac_screenshots.sh [languages...]
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
export TMPDIR="$ROOT/build/tmp"
APP="$ROOT/build/DerivedData-mac/Build/Products/Debug/Glass Radio.app"
xcodebuild build -project GlassRadio.xcodeproj -scheme "Glass Radio" -destination platform=macOS \
  -derivedDataPath "$ROOT/build/DerivedData-mac" -clonedSourcePackagesDirPath "$ROOT/build/SourcePackages" \
  -allowProvisioningUpdates > build/logs/build-mac-shots.log 2>&1 || { echo "build failed"; exit 1; }
langs=("$@"); [[ $# -eq 0 ]] && langs=(en-GB el es-MX)
out=qa/screenshots/mac; mkdir -p $out
typeset -A locales; locales=(en-GB en_GB el el_GR es-MX es_MX)
for lang in $langs; do
  for style in light dark; do
    skin=$([[ $style == dark ]] && echo aegean || echo light)
    for scene in discover favourites schedule search nowplaying station settings; do
      sceneArg=$scene; [[ $scene == search ]] && sceneArg=search
      open -n -W -a "$APP" --args -GRSampleData -GRResetState -GRMuted -GRSampleLibrary -GRScene $sceneArg \
        -ApplePersistenceIgnoreState YES -skin $skin -AppleLanguages "($lang)" -AppleLocale ${locales[$lang]} &
      sleep 5
      osascript -e 'tell application "System Events" to tell (first process whose name is "Glass Radio")
        set frontmost to true
        set position of window 1 to {40, 60}
        set size of window 1 to {1440, 900}
      end tell' >/dev/null 2>&1
      if [[ $scene == search ]]; then
        # Only type when Glass Radio is frontmost, so keystrokes can never reach another app.
        osascript -e 'tell application "System Events"
          if name of first process whose frontmost is true is "Glass Radio" then
            keystroke "f" using command down
            delay 0.5
            if name of first process whose frontmost is true is "Glass Radio" then keystroke "ra"
          end if
        end tell' >/dev/null 2>&1
      fi
      sleep 3
      id=$(osascript -l JavaScript scripts/window_ids.js "Glass Radio" | awk '{print $1}')
      [[ -n "$id" ]] && screencapture -x -o -l "$id" "build/tmp/mac-raw.png"
      osascript -e 'with timeout of 5 seconds
        tell application "Glass Radio" to quit
      end timeout' >/dev/null 2>&1
      sleep 2
      # A sheet (Now Playing, Settings) can hold up Quit: stop only the instance this script launched.
      pkill -f "$APP/Contents/MacOS/Glass Radio" 2>/dev/null
      wait
      [[ -n "$id" ]] && python3 -c "
from PIL import Image; im=Image.open('build/tmp/mac-raw.png').convert('RGB'); im.resize((2880,1800), Image.LANCZOS).save('$out/$lang-$style-$scene.png')"
      echo "$lang-$style-$scene: window ${id:-none}"
    done
  done
done
