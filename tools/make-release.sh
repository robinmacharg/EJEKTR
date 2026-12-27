#!/bin/zsh
# Builds a universal, ad-hoc signed EJEKTR.app and zips it. Usage: tools/make-release.sh [output folder]
set -euo pipefail
cd "${0:A:h}/.."
out=${1:-build/release}
mkdir -p "$out"
out=${out:A}

xcodegen generate -q
xcodebuild -project EJEKTR.xcodeproj -scheme EJEKTR -configuration Release \
  -derivedDataPath "$out/DerivedData" -destination 'generic/platform=macOS' \
  ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= -quiet build

app="$out/DerivedData/Build/Products/Release/EJEKTR.app"
codesign --verify --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
zip="$out/EJEKTR-$version.zip"
ditto -c -k --keepParent "$app" "$zip"
lipo -archs "$app/Contents/MacOS/EJEKTR"
(cd "$out" && shasum -a 256 "${zip:t}" | tee "${zip:t}.sha256")
