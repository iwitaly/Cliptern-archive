#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
destination="$HOME/Downloads/MaccyExtended"
app="$destination/Maccy Extended.app"
work="$(mktemp -d "${TMPDIR:-/tmp}/maccy-build.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
fail() { echo "$*" >&2; exit 1; }
identifier() { /usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist"; }
signer() {
  /usr/bin/codesign --display --extract-certificates="$work/$2" "$1" 2>/dev/null || return 1
  /usr/bin/shasum -a 1 "$work/${2}0" | awk '{print toupper($1)}'
}

[[ $# == 0 || ( $# == 1 && $1 == --check-signing ) ]] || fail "Usage: $0 [--check-signing]"
if [[ -L "$app" ]] || { [[ -e "$app" ]] && [[ "$(identifier "$app")" != 'io.iwitaly.MaccyExtended' ]]; }; then
  fail "Unexpected application in $destination. Leaving it untouched."
fi

# The installed signature pins the identity after the first signed update.
previous_requirement=""
installed_identity=""
launch_checks=50
if [[ -d "$app" ]]; then
  /usr/bin/codesign --verify --deep "$app"
  details="$(/usr/bin/codesign --display --verbose=2 "$app" 2>&1)"
  if grep -qx 'Signature=adhoc' <<< "$details"; then
    echo "Migrating from ad hoc signing may require one more macOS permission prompt."
    # Allow time for a first-launch sandbox container access prompt.
    launch_checks=400
  else
    installed_identity="$(signer "$app" installed)" || fail "Cannot read the installed signing certificate."
    previous_requirement="$(/usr/bin/codesign -d -r- "$app" 2>&1 | sed -n 's/^designated => //p')"
    [[ -n "$previous_requirement" ]] || fail "Cannot read the installed code requirement."
  fi
fi

identity="${MACCY_SIGNING_IDENTITY:-$installed_identity}"
if [[ -z "$identity" && -f "$destination/Signing.local" ]]; then
  identity="$(cat "$destination/Signing.local")"
fi
identities="$(/usr/bin/security find-identity -v -p codesigning | awk '/"Apple Development: / { print toupper($2) }')"
if [[ -z "$identity" ]]; then
  [[ -n "$identities" ]] || fail "No valid Apple Development identity. Create one in Xcode first."
  [[ "$identities" != *$'\n'* ]] || fail "Multiple certificates. Choose an Apple Development fingerprint as described in README.md."
  identity="$identities"
fi
identity="$(printf '%s' "$identity" | tr '[:lower:]' '[:upper:]')"
[[ "$identity" =~ ^[0-9A-F]{40}$ ]] || fail "Expected a 40-character signing certificate fingerprint."
grep -Fxq "$identity" <<< "$identities" || fail "Selected Apple Development identity unavailable. Keeping the installed app."
echo "Using Apple Development certificate ending in ${identity: -6}."
if [[ "${1:-}" == --check-signing ]]; then exit 0; fi

xcrun swiftc scripts/CheckInstance.swift -o "$work/instance"
"$work/instance" "$app" before
cat > "$work/Signing.xcconfig" <<EOF
CODE_SIGN_STYLE = Manual
CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO
CODE_SIGN_IDENTITY = $identity
CODE_SIGN_IDENTITY[sdk=macosx*] = $identity
EOF
xcodebuild -project Maccy.xcodeproj -scheme Maccy -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$work/DerivedData" \
  -xcconfig "$work/Signing.xcconfig" build
product="$work/DerivedData/Build/Products/Release/Maccy Extended.app"
[[ "$(identifier "$product")" == 'io.iwitaly.MaccyExtended' ]]
/usr/bin/codesign --verify --deep --strict -R='anchor apple generic and identifier "io.iwitaly.MaccyExtended"' "$product"
[[ "$(signer "$product" candidate)" == "$identity" ]] || fail "Xcode used a different signing certificate."
if [[ -n "$previous_requirement" ]]; then
  /usr/bin/codesign --verify -R="$previous_requirement" "$product" ||
    fail "The update does not satisfy the installed app's signing requirement. Keeping the installed app."
fi
mkdir -p "$destination"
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
  for ((attempt=0; attempt<launch_checks; attempt++)); do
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
