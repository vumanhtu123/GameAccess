#!/bin/bash
set -euo pipefail
studio_root="$(cd "$(dirname "$0")/../.." && pwd)"
studio_test="$(mktemp -d /tmp/gameaccess-cleanup-tests.XXXXXX)"
trap 'rm -rf "$studio_test"' EXIT
swiftc "$studio_root/macOS/GameAccessStudio/Studio/IPACleanup.swift" "$studio_root/macOS/Tests/IPACleanupTests.swift" -o "$studio_test/tests"
"$studio_test/tests"
