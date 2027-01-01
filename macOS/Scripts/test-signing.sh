#!/bin/bash
set -euo pipefail
studio_root="$(cd "$(dirname "$0")/../.." && pwd)"
studio_test="$(mktemp -d /tmp/gameaccess-signing.XXXXXX)"
studio_configuration="${STUDIO_TEST_CONFIGURATION:-Release}"
[[ "$studio_configuration" == "Debug" || "$studio_configuration" == "Release" ]] || { echo "Use Debug or Release" >&2; exit 2; }
trap 'rm -rf "$studio_test"' EXIT
python3 "$studio_root/macOS/Tests/Fixtures.py" "$studio_test"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=15.0 -fobjc-arc -framework UIKit -Wl,-headerpad,0x1000 "$studio_test/fixture.m" -o "$studio_test/Payload/Fixture.app/Fixture"
python3 "$studio_root/macOS/Tests/Fixtures.py" "$studio_test" zip
swiftc "$studio_root/macOS/GameAccessStudio/Studio/Models.swift" "$studio_root/macOS/GameAccessStudio/Studio/Services.swift" "$studio_root/macOS/GameAccessStudio/Studio/IPA.swift" "$studio_root/macOS/Tests/CoreTests.swift" -o "$studio_test/core-tests"
"$studio_test/core-tests" "$studio_test" "$studio_root/macOS/Artifacts/GameAccess Studio.app/Contents/Resources/Runtime/GameAccess.framework"
xcodebuild -project "$studio_root/macOS/GameAccessStudio/iOS App Signer.xcodeproj" -scheme 'iOS App Signer' -configuration "$studio_configuration" -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$studio_root/macOS/.build" CODE_SIGNING_ALLOWED=NO SWIFT_ACTIVE_COMPILATION_CONDITIONS=STUDIO_TEST build > "$studio_root/macOS/.build/smoke-build.log" 2>&1 || { tail -65 "$studio_root/macOS/.build/smoke-build.log"; exit 1; }
"$studio_root/macOS/.build/Build/Products/$studio_configuration/GameAccess Studio.app/Contents/MacOS/GameAccess Studio" --studio-smoke "$studio_test"
