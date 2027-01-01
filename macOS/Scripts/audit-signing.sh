#!/bin/bash
set -euo pipefail
studio_root="$(cd "$(dirname "$0")/../.." && pwd)"
studio_probe="$(mktemp -d /tmp/gameaccess-signing-audit.XXXXXX)"
trap 'rm -rf "$studio_probe"' EXIT
studio_source="$studio_root/macOS/GameAccessStudio"
swiftc -swift-version 5 -suppress-warnings \
 "$studio_source/AppSigner/MainView.swift" \
 "$studio_source/ProvisioningProfile.swift" \
 "$studio_source/NSTask-execute.swift" \
 "$studio_source/StringByAppendingPathComponent.swift" \
 "$studio_source/Log.swift" \
 "$studio_source/AppSigner/Classes/iASShared.swift" \
 "$studio_source/Studio/Models.swift" \
 "$studio_source/Studio/SignerBridge.swift" \
 "$studio_root/macOS/Tests/SigningAudit.swift" \
 -o "$studio_probe/signing-audit"
"$studio_probe/signing-audit"
