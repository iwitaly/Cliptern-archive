#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
destination="$HOME/Downloads/MaccyExtended"
app="$destination/Maccy Extended.app"
work="$(mktemp -d "$TMPDIR/maccy-build.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
xcrun swiftc scripts/CheckInstance.swift -o "$work/instance"
"$work/instance" "$app" before
xcodebuild -project Maccy.xcodeproj -scheme Maccy -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$work/DerivedData" \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
product="$work/DerivedData/Build/Products/Release/Maccy Extended.app"
identifier() { /usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist"; }
[[ "$(identifier "$product")" == 'io.iwitaly.MaccyExtended' ]]
/usr/bin/codesign --verify --deep "$product"
mkdir -p "$destination"
if [[ -L "$app" ]] || { [[ -e "$app" ]] && [[ "$(identifier "$app")" != 'io.iwitaly.MaccyExtended' ]]; }; then
  echo "Unexpected application in $destination. Leaving it untouched." >&2
  exit 1
fi
# Stage on the same volume without a second launchable .app in Downloads.
stage="$(mktemp -d "$destination/.maccy-install.XXXXXXXX")"
cleanup() {
  rm -rf -- "$work"
  if [[ ! -e "$stage/previous" ]]; then rm -rf -- "$stage"; fi
}
trap cleanup EXIT
ditto --noextattr --norsrc "$product" "$stage/next"
"$work/instance" "$app" stop
if [[ -e "$app" ]]; then mv "$app" "$stage/previous"; fi
if mv "$stage/next" "$app" && /usr/bin/codesign --verify --deep "$app" && /usr/bin/open "$app"; then
  for attempt in {1..50}; do
    if "$work/instance" "$app" check >/dev/null; then
      sleep 0.4
      if "$work/instance" "$app" check; then
        rm -rf -- "$stage/previous"
        exit 0
      fi
    fi
    sleep 0.15
  done
fi
echo "Could not verify the new build. Checking whether rollback is safe." >&2
"$work/instance" "$app" stop
if [[ -d "$stage/previous" ]]; then
  if [[ -d "$app" ]]; then mv "$app" "$stage/failed"; fi
  mv "$stage/previous" "$app"
  /usr/bin/open "$app"
fi
exit 1
