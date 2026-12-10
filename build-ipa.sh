#!/bin/bash
# build-ipa.sh — بناء ADM على ماك محلي وإنتاج IPA غير موقّع.
# الاستخدام:  ./build-ipa.sh
# المتطلبات: macOS + Xcode 15+ + xcodegen (brew install xcodegen)

set -euo pipefail
cd "$(dirname "$0")"

echo "==> toolchain"
xcodebuild -version

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "==> installing xcodegen"
  brew install xcodegen
fi

echo "==> generating project"
xcodegen generate

echo "==> building"
rm -rf build Payload ADM-unsigned.ipa
xcodebuild \
  -project ADMClone.xcodeproj \
  -scheme ADMClone \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  ONLY_ACTIVE_ARCH=NO \
  ARCHS=arm64 \
  clean build

APP_PATH="build/Build/Products/Release-iphoneos/ADM.app"
if [ ! -d "$APP_PATH" ]; then
  APP_PATH=$(find build/Build/Products -maxdepth 3 -name "*.app" -type d | head -n 1)
fi

echo "==> packaging $APP_PATH"
mkdir -p Payload
cp -R "$APP_PATH" Payload/
zip -qry ADM-unsigned.ipa Payload

echo "==> done"
ls -lh ADM-unsigned.ipa
unzip -l ADM-unsigned.ipa | head -n 20
echo
echo "التالي: ارفع ADM-unsigned.ipa على FlareStore/ESign/Feather للتوقيع والتثبيت."
