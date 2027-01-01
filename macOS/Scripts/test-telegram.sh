#!/bin/bash
set -euo pipefail
studio_root="$(cd "$(dirname "$0")/../.." && pwd)"
studio_test="$(mktemp -d /tmp/gameaccess-telegram.XXXXXX)"
trap 'rm -rf "$studio_test"' EXIT
studio_lib="${TELEGRAM_TEST_LIBRARY:-/opt/homebrew/opt/tdlib/lib/libtdjson.dylib}"
swiftc "$studio_root/macOS/GameAccessStudio/Studio/Models.swift" "$studio_root/macOS/GameAccessStudio/Studio/TelegramCore.swift" "$studio_root/macOS/GameAccessStudio/Studio/TelegramClient.swift" "$studio_root/macOS/GameAccessStudio/Studio/TelegramService.swift" "$studio_root/macOS/Tests/TelegramTests.swift" -o "$studio_test/telegram-tests"
"$studio_test/telegram-tests" "$studio_test" "$studio_lib"
