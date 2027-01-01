#!/bin/bash
set -euo pipefail
studio_root="$(cd "$(dirname "$0")/../.." && pwd)"
studio_test="$(mktemp -d /tmp/gameaccess-check-policy.XXXXXX)"
trap 'rm -rf "$studio_test"' EXIT
xcrun clang -Wall -Wextra -Werror "$studio_root/macOS/Tests/CheckPolicyTests.c" -o "$studio_test/check-policy"
"$studio_test/check-policy"
xcrun clang -Wall -Wextra -Werror "$studio_root/macOS/Tests/LaunchPolicyTests.c" -o "$studio_test/launch-policy"
"$studio_test/launch-policy"
