#!/bin/bash
set -euo pipefail
studio_root="$(cd "$(dirname "$0")/../.." && pwd)"
studio_test="$(mktemp -d /tmp/gameaccess-network.XXXXXX)"
studio_server_pid=""
studio_cleanup() {
    if [[ -n "$studio_server_pid" ]]; then
        kill "$studio_server_pid" 2>/dev/null || true
        wait "$studio_server_pid" 2>/dev/null || true
    fi
    rm -rf "$studio_test"
}
trap studio_cleanup EXIT
python3 "$studio_root/macOS/Tests/Fixtures.py" "$studio_test"
xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=15.0 -fobjc-arc -framework UIKit -Wl,-headerpad,0x1000 "$studio_test/fixture.m" -o "$studio_test/Payload/Fixture.app/Fixture"
python3 "$studio_root/macOS/Tests/Fixtures.py" "$studio_test" zip
python3 "$studio_root/macOS/Tests/FixtureServer.py" "$studio_test" "$studio_test/port" > "$studio_test/server.log" 2>&1 &
studio_server_pid=$!
for studio_attempt in {1..50}; do [[ -s "$studio_test/port" ]] && break; sleep 0.1; done
studio_port="$(cat "$studio_test/port")"
swiftc "$studio_root/macOS/GameAccessStudio/Studio/Models.swift" "$studio_root/macOS/GameAccessStudio/Studio/Services.swift" "$studio_root/macOS/GameAccessStudio/Studio/IPA.swift" "$studio_root/macOS/Tests/NetworkInputTests.swift" -o "$studio_test/network-tests"
"$studio_test/network-tests" "$studio_test" "http://127.0.0.1:$studio_port"
