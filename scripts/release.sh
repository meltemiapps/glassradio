#!/bin/zsh
# Archives Glass Radio for iOS, macOS and tvOS and uploads them to App Store Connect (TestFlight). Never submits for review.
#
#   scripts/release.sh [ios|mac|tv]...     default: ios and mac
#
# Signing: if ASC_KEY_PATH, ASC_KEY_ID and ASC_ISSUER_ID are set, the App Store Connect API key is used; otherwise the
# Xcode account signed in on this Mac. The Team ID comes from Config/Local.xcconfig (git-ignored). ExportOptions is
# generated into build/ (git-ignored) so no team data enters the repository.
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
export TMPDIR="$ROOT/build/tmp"; mkdir -p "$TMPDIR" build/logs build/archives
TEAM=$(sed -n 's/^DEVELOPMENT_TEAM *= *//p' Config/Local.xcconfig | tr -d ' ')
[[ -n "$TEAM" ]] || { echo "Set DEVELOPMENT_TEAM in Config/Local.xcconfig"; exit 1; }
BUILD=${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}
auth=(-allowProvisioningUpdates)
if [[ -n "${ASC_KEY_PATH:-}" && -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]]; then
  auth+=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi
cat > build/ExportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict></plist>
PLIST
xcodegen generate --quiet
platforms=("$@"); [[ $# -eq 0 ]] && platforms=(ios mac)
echo "Glass Radio 1.0.0 ($BUILD)"
for p in $platforms; do
  scheme="Glass Radio"
  case $p in ios) dest='generic/platform=iOS'; name=iOS ;; mac) dest='generic/platform=macOS'; name=macOS ;;
    tv) dest='generic/platform=tvOS'; name=tvOS; scheme="Glass Radio TV" ;; esac
  # No Apple TV is registered to the team, so Xcode can't make the development profile an archive is signed with.
  # The TV app is archived unsigned, signed ad hoc with its entitlements, and the export signs it for the App Store
  # (an App Store profile needs no devices). Without the ad hoc step the export would drop iCloud and push.
  extra=(); [[ $p == tv ]] && extra=(CODE_SIGNING_ALLOWED=NO)
  archive="build/archives/GlassRadio-$name-$BUILD.xcarchive"
  log="build/logs/archive-$name.log"
  xcodebuild archive -project GlassRadio.xcodeproj -scheme "$scheme" -configuration Release -destination "$dest" \
    -archivePath "$archive" -derivedDataPath "$ROOT/build/DerivedData-release" \
    -clonedSourcePackagesDirPath "$ROOT/build/SourcePackages" CURRENT_PROJECT_VERSION=$BUILD $extra $auth > "$log" 2>&1
  rc=$?
  warnings=$(grep -E " warning: " "$log" | grep -v appintentsmetadataprocessor | sort -u | wc -l | tr -d ' ')
  echo "$name archive: exit $rc, warnings $warnings"
  [[ $rc -ne 0 ]] && { grep -E " error: " "$log" | sort -u | head -20; exit 1; }
  if [[ $p == tv ]]; then
    sed -e "s/\$(APP_BUNDLE_ID)/com.meltemiapps.glassradio/g" TV/Support/GlassRadio-tvOS.entitlements > build/tmp/tv.entitlements
    /usr/libexec/PlistBuddy -c "Add :application-identifier string $TEAM.com.meltemiapps.glassradio" \
      -c "Add :com.apple.developer.team-identifier string $TEAM" build/tmp/tv.entitlements >/dev/null
    codesign -f -s - --entitlements build/tmp/tv.entitlements "$archive/Products/Applications/Glass Radio.app" || exit 1
  fi
  xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist build/ExportOptions.plist \
    -exportPath "build/export-$name-$BUILD" $auth > "build/logs/upload-$name.log" 2>&1
  rc=$?
  echo "$name upload: exit $rc"
  grep -E "Upload succeeded|EXPORT SUCCEEDED|error|Error" "build/logs/upload-$name.log" | sort -u | head -10
  [[ $rc -ne 0 ]] && exit 1
done
echo "$BUILD" > build/last-build-number
