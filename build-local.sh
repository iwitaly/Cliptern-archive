#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
destination="$HOME/Downloads/MaccyExtended"
app="$destination/Cliptern.app"
legacy="$destination/Maccy Extended.app"
work="$(mktemp -d "${TMPDIR:-/tmp}/maccy-build.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
fail() { echo "$*" >&2; exit 1; }
identifier() { /usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist"; }
validate_bundle() {
  local name="${1##*/}"
  [[ -d "$1" && ! -L "$1" && "$(identifier "$1")" == 'io.iwitaly.MaccyExtended' &&
     "$(/usr/bin/plutil -extract CFBundleExecutable raw "$1/Contents/Info.plist")" == "${name%.app}" ]] ||
    fail "Unexpected application at $1. Leaving it untouched."
}
installed_path() {
  if [[ -e "$legacy" || -L "$legacy" ]]; then
    [[ ! -e "$app" && ! -L "$app" ]] || fail "Both Cliptern and Maccy Extended exist in $destination. Leaving both untouched."
    validate_bundle "$legacy"
    echo "$legacy"
  elif [[ -e "$app" || -L "$app" ]]; then
    validate_bundle "$app"
    echo "$app"
  fi
}
signer() {
  /usr/bin/codesign --display --extract-certificates="$work/$2" "$1" 2>/dev/null || return 1
  /usr/bin/shasum -a 1 "$work/${2}0" | awk '{print toupper($1)}'
}

[[ $# == 0 || ( $# == 1 && $1 == --check-signing ) ]] || fail "Usage: $0 [--check-signing]"
installed="$(installed_path)"

# The installed signature pins the identity after the first signed update.
previous_requirement=""
installed_identity=""
launch_checks=50
if [[ -n "$installed" ]]; then
  /usr/bin/codesign --verify --deep "$installed"
  details="$(/usr/bin/codesign --display --verbose=2 "$installed" 2>&1)"
  if grep -qx 'Signature=adhoc' <<< "$details"; then
    echo "Migrating from ad hoc signing may require one more macOS permission prompt."
    # Allow time for a first-launch sandbox container access prompt.
    launch_checks=400
  else
    installed_identity="$(signer "$installed" installed)" || fail "Cannot read the installed signing certificate."
    previous_requirement="$(/usr/bin/codesign -d -r- "$installed" 2>&1 | sed -n 's/^designated => //p')"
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
"$work/instance" "${installed:-$app}" before
cat > "$work/Signing.xcconfig" <<EOF
CODE_SIGN_STYLE = Manual
CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO
CODE_SIGN_IDENTITY = $identity
CODE_SIGN_IDENTITY[sdk=macosx*] = $identity
EOF
xcodebuild -project Maccy.xcodeproj -scheme Maccy -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$work/DerivedData" \
  -xcconfig "$work/Signing.xcconfig" build
product="$work/DerivedData/Build/Products/Release/Cliptern.app"
validate_bundle "$product"
/usr/bin/codesign --verify --deep --strict -R='anchor apple generic and identifier "io.iwitaly.MaccyExtended"' "$product"
[[ "$(signer "$product" candidate)" == "$identity" ]] || fail "Xcode used a different signing certificate."
if [[ -n "$previous_requirement" ]]; then
  /usr/bin/codesign --verify -R="$previous_requirement" "$product" ||
    fail "The update does not satisfy the installed app's signing requirement. Keeping the installed app."
fi
mkdir -p "$destination"
# Stage on the same volume without a second launchable .app in Downloads.
stage="$destination/.cliptern-install"
mkdir -m 700 "$stage" || fail "Another install is in progress or an earlier install needs recovery at $stage."
cleanup() {
  rm -rf -- "$work"
  if [[ -e "$stage/previous" ]]; then
    echo "Previous build retained at $stage/previous." >&2
  else
    rm -rf -- "$stage"
  fi
}
trap cleanup EXIT
ditto --noextattr --norsrc "$product" "$stage/next"
current="$(installed_path)"
[[ "$current" == "$installed" ]] || fail "Installation changed during build. Please retry."
"$work/instance" "${installed:-$app}" stop
current="$(installed_path)"
[[ "$current" == "$installed" ]] || fail "Installation changed while waiting for the app to quit."
if [[ -n "$installed" ]]; then mv "$installed" "$stage/previous"; fi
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
if [[ -d "$app" && ! -e "$stage/next" ]]; then mv "$app" "$stage/failed"; fi
if [[ -d "$stage/previous" ]]; then
  [[ ! -e "$installed" && ! -L "$installed" ]] || fail "Cannot safely restore $installed."
  mv "$stage/previous" "$installed"
  /usr/bin/open "$installed"
fi
exit 1
