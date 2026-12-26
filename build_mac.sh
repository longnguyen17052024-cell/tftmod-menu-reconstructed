#!/bin/bash
# Build arm64-apple-ios dylib from the reconstructed source (run on macOS with Xcode).
set -euo pipefail
cd "$(dirname "$0")"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun -sdk iphoneos clang++ \
  -arch arm64 \
  -isysroot "$SDK" \
  -miphoneos-version-min=13.0 \
  -dynamiclib \
  -fobjc-arc \
  -stdlib=libc++ \
  -framework UIKit \
  -framework Foundation \
  -framework QuartzCore \
  -install_name "@executable_path/Frameworks/tftmod.dylib" \
  -o tftmod.dylib \
  TFTModUI_reconstructed.mm \
  TFTModOverlayController_reconstructed.mm
if command -v ldid >/dev/null 2>&1; then ldid -S tftmod.dylib; fi
codesign -s - --force --timestamp=none tftmod.dylib
file tftmod.dylib
