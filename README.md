# SmartMesh — Offline Emergency Communication System

Flutter/Android academic prototype for peer-to-peer emergency messaging.

## Features
- Emergency-themed Flutter dashboard
- Android peer discovery and connection using Nearby Connections (`P2P_CLUSTER`)
- Offline chat, SOS, broadcast and GPS coordinate messages
- Local SQLite message history
- Best-effort app-level relay with message ID, duplicate suppression and TTL
- Figma handoff SVG, design tokens and UI guide

## Important safety and technical scope
This is a **student prototype**, not a certified life-safety product. The included transport is Android-only. Peer connections are opportunistic and depend on compatible devices, permissions, Bluetooth/Wi-Fi/location state, range, interference and OS behaviour. Multi-hop forwarding is best-effort between currently connected devices; disconnected devices do not guarantee store-and-forward delivery. There is no production end-to-end encryption, identity verification, guaranteed delivery, background relay guarantee or emergency-service integration. Never depend on this app as the only way to request rescue.

## Requirements
- Flutter stable / Dart 3.5+
- Android Studio and Android SDK
- Two or more physical Android phones for peer testing
- Bluetooth, Wi-Fi and Location services enabled
- Internet during first dependency download; peer messaging itself does not require internet

## Setup
1. Install Flutter and Android Studio.
2. Extract the ZIP.
3. Run `flutter create . --platforms=android` from the project directory if platform scaffolding is missing.
4. Ensure `android/app/src/main/AndroidManifest.xml` contains the permissions supplied here (merge with generated manifest if needed).
5. Run:
   ```bash
   flutter pub get
   flutter doctor
   flutter run
   ```
6. Install on at least two Android phones, grant Nearby devices and Location permissions, enable Bluetooth/Wi-Fi/Location, then tap **Start / Reconnect Mesh** on both devices.
7. Send a chat or SOS test message. Check History on the receiving phone.

## Build APK
`flutter build apk --release`

Output: `build/app/outputs/flutter-apk/app-release.apk`

## Structure
```text
smartmesh/
├── lib/main.dart
├── android/app/src/main/AndroidManifest.xml
├── design/SmartMesh_Home.svg
├── design/tokens.json
├── design/FIGMA_GUIDE.md
├── docs/PROJECT_REPORT.md
├── docs/TEST_PLAN.md
├── docs/PRESENTATION_OUTLINE.md
└── pubspec.yaml
```

## Troubleshooting
- No peers: use physical Android phones, same app build, keep apps open, enable Bluetooth/Wi-Fi/Location and grant permissions.
- Permission issue: Android Settings → Apps → SmartMesh → Permissions.
- Build issue: `flutter clean`, `flutter pub get`, then `flutter run`.
- Location issue: enable location services and grant permission.

## Next development work
Encryption, device identity, acknowledgements/retries, message expiry, reliable routing, encrypted DB, background relay service, offline map tiles, iOS transport and field testing.
