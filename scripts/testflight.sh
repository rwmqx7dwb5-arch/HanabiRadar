#!/usr/bin/env bash
# Archive the app and upload it to TestFlight with Xcode cloud signing.
#
#   scripts/testflight.sh archive   # no secrets needed (also run by CI on every PR)
#   scripts/testflight.sh upload    # needs ASC_KEY_ID / ASC_ISSUER_ID / ASC_KEY_CONTENT
#
# The archive is ad-hoc signed so the entitlements (WeatherKit) are embedded without any
# certificate or registered device; the export step re-signs it with Apple's cloud-managed
# distribution certificate and uploads it.
set -euo pipefail

TEAM_ID="${DEVELOPMENT_TEAM:-J87G9Y9Z99}"
ARCHIVE="${ARCHIVE_PATH:-build/HanabiRadar.xcarchive}"

archive() {
  local extra=()
  # Without production AdMob ids the Google TEST ids from project.yml are used. That is
  # right for TestFlight; an App Store submission must set both.
  if [[ -n "${ADMOB_APP_ID:-}" && -n "${ADMOB_INTERSTITIAL_UNIT_ID:-}" ]]; then
    extra+=("ADMOB_APP_ID=$ADMOB_APP_ID" "ADMOB_INTERSTITIAL_UNIT_ID=$ADMOB_INTERSTITIAL_UNIT_ID")
  else
    echo "::warning::AdMob ids not set - this build shows Google TEST ads. Do not submit it to the App Store."
  fi

  xcodebuild archive \
    -project HanabiRadar.xcodeproj \
    -scheme HanabiRadar \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -archivePath "$ARCHIVE" \
    -skipPackagePluginValidation \
    CURRENT_PROJECT_VERSION="${BUILD_NUMBER:-1}" \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY=- \
    AD_HOC_CODE_SIGNING_ALLOWED=YES \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=YES \
    ${extra[@]+"${extra[@]}"}

  if ! codesign -d --entitlements - --xml "$ARCHIVE/Products/Applications/"*.app 2>/dev/null \
      | grep -q "com.apple.developer.weatherkit"; then
    echo "::error::The archive is missing the WeatherKit entitlement."
    exit 1
  fi
}

upload() {
  : "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${ASC_KEY_CONTENT:?}"
  local work
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  printf '%s' "$ASC_KEY_CONTENT" | base64 --decode > "$work/AuthKey.p8"

  cat > "$work/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST

  xcodebuild -exportArchive \
    -archivePath "$ARCHIVE" \
    -exportOptionsPlist "$work/ExportOptions.plist" \
    -exportPath "$work/export" \
    -allowProvisioningUpdates \
    -authenticationKeyPath "$work/AuthKey.p8" \
    -authenticationKeyID "$ASC_KEY_ID" \
    -authenticationKeyIssuerID "$ASC_ISSUER_ID"
}

case "${1:-}" in
  archive) archive ;;
  upload) upload ;;
  *) echo "usage: $0 archive|upload" >&2; exit 2 ;;
esac
