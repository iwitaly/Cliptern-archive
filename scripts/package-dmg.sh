#!/bin/bash
# Make the public, ad-hoc signed build without using a developer's Keychain identity.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/cliptern-dmg.XXXXXXXX")
mount="$work/volume"
cleanup() {
  if [[ -d "$mount/Cliptern.app" ]]; then
    hdiutil detach "$mount" -quiet || return
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT
derived="${CLIPTERN_DERIVED_DATA:-$work/DerivedData}"
xcodebuild -quiet -project Maccy.xcodeproj -scheme Maccy -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$derived" \
  -onlyUsePackageVersionsFromResolvedFile 'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build

app="$derived/Build/Products/Release/Cliptern.app"
plist="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == io.iwitaly.MaccyExtended ]]
[[ "$(plutil -extract CFBundleExecutable raw "$plist")" == Cliptern ]]
[[ ! -e "$app/Contents/embedded.provisionprofile" ]]
codesign --verify --deep --strict "$app"
signing="$(codesign -dv --verbose=2 "$app" 2>&1)"
grep -qx 'Signature=adhoc' <<<"$signing"
arches=$(lipo -archs "$app/Contents/MacOS/Cliptern")
[[ "$arches" == "x86_64 arm64" || "$arches" == "arm64 x86_64" ]]

name="Cliptern-$version.dmg"
mkdir "$work/stage" "$mount"
ditto --noextattr --norsrc "$app" "$work/stage/Cliptern.app"
ln -s /Applications "$work/stage/Applications"
hdiutil create -quiet -volname Cliptern -srcfolder "$work/stage" -fs HFS+ -format UDZO "$work/$name"
hdiutil verify "$work/$name"
hdiutil attach "$work/$name" -readonly -nobrowse -mountpoint "$mount"
[[ "$(readlink "$mount/Applications")" == /Applications ]]
codesign --verify --deep --strict "$mount/Cliptern.app"
lipo -archs "$mount/Cliptern.app/Contents/MacOS/Cliptern"
cmp "$app/Contents/MacOS/Cliptern" "$mount/Cliptern.app/Contents/MacOS/Cliptern"
hdiutil detach "$mount"
mkdir -p artifacts
mv "$work/$name" artifacts/
(cd artifacts && shasum -a 256 "$name" | tee "$name.sha256")
