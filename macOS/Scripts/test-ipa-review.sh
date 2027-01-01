#!/bin/bash
set -euo pipefail
studio_root="$(cd "$(dirname "$0")/../.." && pwd)"
studio_test="$(mktemp -d /tmp/gameaccess-review.XXXXXX)"
trap 'rm -rf "$studio_test"' EXIT
python3 "$studio_root/macOS/Tests/Fixtures.py" "$studio_test"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=15.0 -fobjc-arc -framework UIKit -Wl,-headerpad,0x1000 "$studio_test/fixture.m" -o "$studio_test/Payload/Fixture.app/Fixture"
codesign --force --sign - "$studio_test/Payload/Fixture.app"
ditto -c -k --keepParent "$studio_test/Payload" "$studio_test/signed-fixture.ipa"
swiftc "$studio_root/macOS/GameAccessStudio/Studio/Models.swift" "$studio_root/macOS/GameAccessStudio/Studio/Services.swift" "$studio_root/macOS/GameAccessStudio/Studio/IPA.swift" "$studio_root/macOS/GameAccessStudio/Studio/IPAReview.swift" "$studio_root/macOS/Tests/IPAReviewTests.swift" -o "$studio_test/review-tests"
"$studio_test/review-tests" "$studio_test"
