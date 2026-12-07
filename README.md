# Stream Remote

A minimal Android remote for **Streamlabs Desktop**: one big button to start and stop recording from your phone, with a live recording timer.

<p>
  <img src="docs/screenshot-ready.png" width="260" alt="Ready to record">
  <img src="docs/screenshot-recording.png" width="260" alt="Recording">
</p>

## Features

- Connects to Streamlabs Desktop over your local network
- Start / stop recording with a single tap
- Shows recording state and elapsed time, kept in sync with Streamlabs
- Remembers your connection settings

## Setup

1. In Streamlabs Desktop open **Settings > Remote Control**.
2. Click the QR code and choose **Show Details** to see the IP address, port (default `59650`) and API token.
3. In the app tap the gear icon, enter those values and tap **Save and Connect**.

Your phone and PC must be on the same network. If it can't connect, make sure Windows Firewall allows Streamlabs on private networks.

## Build

Requires the [Flutter SDK](https://docs.flutter.dev/get-started/install).

```sh
flutter pub get
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

## How it works

The app talks to the Streamlabs Desktop Remote Control API (JSON-RPC 2.0 over a SockJS WebSocket): it authenticates with `TcpServerService.auth`, toggles recording with `StreamingService.toggleRecording` and reads the state with `StreamingService.getModel`. See [`lib/services/streamlabs_client.dart`](lib/services/streamlabs_client.dart).

This project is not affiliated with or endorsed by Streamlabs.

## License

[MIT](LICENSE)
