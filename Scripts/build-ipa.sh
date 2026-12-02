#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
build_path="$(pwd)/build"

xcodegen generate
xcodebuild -project Mochy.xcodeproj -scheme Mochy -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$build_path/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ARCHS=arm64 build

app="$build_path/DerivedData/Build/Products/Release-iphoneos/Mochy.app"
test -x "$app/Mochy"
lipo "$app/Mochy" -verify_arch arm64
xcrun vtool -show-build "$app/Mochy" | grep -E 'platform[[:space:]]+IOS[[:space:]]*$'
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")" = com.mochyy.mochyios

package="$(mktemp -d "$build_path/package.XXXXXX")"
trap 'rm -rf "$package"' EXIT
mkdir "$package/Payload"
ditto "$app" "$package/Payload/Mochy.app"
ditto -c -k --keepParent "$package/Payload" "$package/Mochy.ipa"
unzip -tq "$package/Mochy.ipa"
mv -f "$package/Mochy.ipa" "$build_path/Mochy.ipa"
(cd "$build_path" && shasum -a 256 Mochy.ipa > Mochy.ipa.sha256)
