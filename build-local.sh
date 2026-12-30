#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
root="$PWD"
xcodebuild -project Maccy.xcodeproj -scheme Maccy -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$root/.build" \
  -clonedSourcePackagesDirPath "$root/.build-packages" \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
mkdir -p artifacts
ditto --noextattr --norsrc "$root/.build/Build/Products/Release/Maccy Extended.app" "$root/artifacts/Maccy Extended.app"
echo "Built: $root/artifacts/Maccy Extended.app"
