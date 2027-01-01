# iOS App Signer attribution

Source: https://github.com/DanTheMan827/ios-app-signer
Pinned commit: ec11473fba2a693d2638d6225fba1873a961cdbb
Author: Daniel Radtke and contributors. License: GPL-3.0 (LICENSE.txt).

The complete upstream source is included in macOS/GameAccessStudio, including the
original license and copyright notices. MainView.swift, ProvisioningProfile.swift,
NSTask-execute.swift and related signing helpers are unchanged from this commit.

Changes: a programmatic AppDelegate, SwiftUI interface and Studio adapter; deployment
target macOS 13, product/bundle identity, Info.plist and added Studio sources.
Original application/update NIBs are retained as source but excluded from resources.
SignerBridge supplies controls to the original signingThread and calls the original
codeSign implementation. Additional archive/signature verification is outside the
upstream routine. No replacement signing engine is used.

GameAccess runtime and Studio modules are additions to this GPL-3.0 derivative.
Build script packages the runtime and this attribution with the Mac app.
