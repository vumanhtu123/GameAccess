#!/bin/bash
set -euo pipefail
studio_root="$(cd "$(dirname "$0")/../.." && pwd)"
studio_test="$(mktemp -d /tmp/gameaccess-remote.XXXXXX)"
trap 'rm -rf "$studio_test"' EXIT
python3 "$studio_root/macOS/Tests/Fixtures.py" "$studio_test"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=15.0 -fobjc-arc -framework UIKit -Wl,-headerpad,0x1000 "$studio_test/fixture.m" -o "$studio_test/Payload/Fixture.app/Fixture"
codesign --force --sign - "$studio_test/Payload/Fixture.app"
ditto -c -k --keepParent "$studio_test/Payload" "$studio_test/telegram-fixture.ipa"
xcodebuild -project "$studio_root/macOS/GameAccessStudio/iOS App Signer.xcodeproj" -scheme 'iOS App Signer' -configuration Debug -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$studio_root/macOS/.build" CODE_SIGNING_ALLOWED=NO SWIFT_ACTIVE_COMPILATION_CONDITIONS=STUDIO_TEST build > "$studio_root/macOS/.build/remote-test-build.log" 2>&1 || { tail -45 "$studio_root/macOS/.build/remote-test-build.log"; exit 1; }
"$studio_root/macOS/.build/Build/Products/Debug/GameAccess Studio.app/Contents/MacOS/GameAccess Studio" --remote-smoke "$studio_test"
