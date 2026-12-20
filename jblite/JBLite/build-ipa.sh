#!/bin/bash
# build-ipa.sh — بناء JBLite على ماك محلي وإنتاج IPA غير موقّع.
set -euo pipefail
cd "$(dirname "$0")"

xcodebuild -version
command -v xcodegen >/dev/null 2>&1 || brew install xcodegen

xcodegen generate

rm -rf build Payload JBLite-unsigned.ipa
xcodebuild \
  -project JBLite.xcodeproj \
  -scheme JBLite \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  ONLY_ACTIVE_ARCH=NO \
  ARCHS=arm64 \
  clean build

APP="build/Build/Products/Release-iphoneos/JBLite.app"
[ -d "$APP" ] || APP=$(find build/Build/Products -maxdepth 3 -name "*.app" -type d | head -n1)

mkdir -p Payload
cp -R "$APP" Payload/
zip -qry JBLite-unsigned.ipa Payload

ls -lh JBLite-unsigned.ipa
unzip -l JBLite-unsigned.ipa | head -n 20