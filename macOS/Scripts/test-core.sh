#!/bin/bash
set -euo pipefail
studio_root="$(cd "$(dirname "$0")/../.." && pwd)"
studio_test="$(mktemp -d /tmp/gameaccess-core.XXXXXX)"
trap 'rm -rf "$studio_test"' EXIT
python3 "$studio_root/macOS/Tests/Fixtures.py" "$studio_test"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=15.0 -fobjc-arc -framework UIKit -Wl,-headerpad,0x1000 "$studio_test/fixture.m" -o "$studio_test/Payload/Fixture.app/Fixture"
python3 "$studio_root/macOS/Tests/Fixtures.py" "$studio_test" zip
swiftc "$studio_root/macOS/GameAccessStudio/Studio/Models.swift" "$studio_root/macOS/GameAccessStudio/Studio/Services.swift" "$studio_root/macOS/GameAccessStudio/Studio/IPA.swift" "$studio_root/macOS/Tests/CoreTests.swift" -o "$studio_test/core-tests"
"$studio_test/core-tests" "$studio_test" "$studio_root/macOS/Artifacts/GameAccess Studio.app/Contents/Resources/Runtime/GameAccess.framework"
