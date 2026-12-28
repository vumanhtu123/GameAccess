#!/bin/sh
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun clang -arch arm64 -isysroot "$SDK" -miphoneos-version-min=15.0 -fobjc-arc -fblocks -O2 -dynamiclib \
  -framework Foundation -framework UIKit \
  -Wl,-install_name,@executable_path/Frameworks/GACTimedExitTest.dylib -Wl,-no_adhoc_codesign \
  "$ROOT/Sources/GACTimedExitTest.m" -o "$ROOT/GACTimedExitTest.dylib"
echo "Built unsigned GACTimedExitTest.dylib"
