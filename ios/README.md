# iOS viewer (v0.7.23 preview)

This is a native SwiftUI viewer for Switch Frame Tap's **SFTR v2 network stream**. It listens for console beacons on UDP port 9951 where iOS/local-network policy permits, connects to the stream on TCP port 9950, decodes H.264 through AVFoundation, and plays 48 kHz stereo PCM through AVAudioEngine.

The initial iOS port is network-only: set **Connection** to **Network** in the Switch Frame Tap manager, restart the console, and keep the iPhone/iPad on the same local network. If auto-discovery is unavailable or does not find it, enter the console's IPv4 address. It supports GameController-compatible wired/Bluetooth controllers and two touch layouts (gamepad or keyboard-style); enable **Beta → Controls from the viewer** on the Switch. USB, recording, screenshots, and in-app updates are not included yet.

## Build

The project is generated with XcodeGen:

```sh
brew install xcodegen
xcodegen generate --spec ios/project.yml
xcodebuild -project ios/SwitchFrameTap.xcodeproj \
  -scheme SwitchFrameTap -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
```

The GitHub Actions workflow builds and uploads an **unsigned IPA** by default. This is suitable for importing as a guest app in LiveContainer; LiveContainer can sign the guest with its configured certificate when JIT is unavailable. The IPA is not signed for direct installation as a standalone iOS app.

For a signed IPA for direct installation, configure these repository secrets and run **iOS viewer** from Actions:

- `IOS_CERTIFICATE_BASE64`: base64-encoded `.p12` signing certificate.
- `IOS_CERTIFICATE_PASSWORD`: password for that `.p12`.
- `IOS_PROVISIONING_PROFILE_BASE64`: base64-encoded provisioning profile for this app's bundle ID.
- `IOS_TEAM_ID`: the profile's Apple Developer Team ID.

Choose a provisioning profile appropriate for the intended distribution (development, ad hoc, enterprise, or App Store). Enable **Attach the IPA to the matching GitHub release** to publish either the unsigned LiveContainer IPA or the signed IPA. The workflow creates the `v0.7.23` tag/release if it is missing. Publishing requires repository write permission.

## Protocol tests

`ios/Tests` exercises fragmented SFTR packets, audio/video interleaving, status packets, invalid input, and discovery beacons. Run them on a macOS Xcode host with:

```sh
xcodebuild test -project ios/SwitchFrameTap.xcodeproj \
  -scheme SwitchFrameTap -destination 'platform=iOS Simulator,name=iPhone 16'
```
