#!/bin/bash
set -euo pipefail
studio_root="$(cd "$(dirname "$0")/../.." && pwd)"
studio_test="$(mktemp -d /tmp/gameaccess-transporter.XXXXXX)"
trap 'rm -rf "$studio_test"' EXIT
swiftc "$studio_root/macOS/GameAccessStudio/Studio/Models.swift" "$studio_root/macOS/GameAccessStudio/Studio/Services.swift" "$studio_root/macOS/GameAccessStudio/Studio/IPA.swift" "$studio_root/macOS/GameAccessStudio/Studio/IPAReview.swift" "$studio_root/macOS/GameAccessStudio/Studio/TransporterAutomation.swift" "$studio_root/macOS/GameAccessStudio/Studio/TransporterCapture.swift" "$studio_root/macOS/GameAccessStudio/Studio/TransporterGUI.swift" "$studio_root/macOS/Tests/TransporterRecognitionTests.swift" -o "$studio_test/tests"
"$studio_test/tests"
