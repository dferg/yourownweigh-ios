# YourOwnWeigh for iOS

A native iPhone and iPad app for a self-hosted
[YourOwnWeigh](https://github.com/TomAnthony/YourOwnWeigh) server. It reads one
person's weigh-ins from the server's Readings API, shows them with trends, and
writes them to Apple Health. Nothing goes through a cloud service: the phone
talks only to your server.

This is an independent client, not part of the YourOwnWeigh project.

## What it does

- **Summary:** latest weight, change since the last weigh-in and over 30 days,
  a trend chart (week to all time, drag to inspect), and the latest value of
  every other metric the scale reports.
- **History:** every reading by month, with all of its metrics.
- **Apple Health:** writes weight, body fat percentage, lean body mass and heart
  rate. Each reading is written once; readings removed or reassigned on the
  server are removed from Health again. The app asks for write access only.
- **Offline:** readings are cached on the device.
- **Units:** kilograms, pounds, or stones and pounds.

Health has no type for muscle, water or bone mass, so those are shown in the app
only. Readings taken while the scale's clock was not set are not written to
Health, because their time is the server's receive time.

## Requirements

- iOS or iPadOS 26 or later. Built with Xcode 27 (Swift 6).
- A YourOwnWeigh server that has `GET /api/users`. At the time of writing that
  endpoint is not in an upstream release; the app says so if it is missing.
- The server's Sync API password (server dashboard: Settings › Sync API Password).

## Reaching the server

| Server address | What to do |
| --- | --- |
| `https://` with a publicly trusted certificate (for example a Tailscale name) | Nothing more. Works away from home if the phone is on the tailnet. |
| `https://` with a private certificate (for example Caddy's `tls internal`) | In the app, add the certificate authority's root certificate. For Caddy that is `pki/authorities/local/root.crt` in its data directory; AirDrop or save it to Files, then choose it under Private Certificate. The host name is still checked. |
| `http://` on the local network | Works, but the password travels unencrypted. |

The app never follows redirects, so the password is sent only to the address you
entered.

## Sync

The app syncs when opened, on pull to refresh, and in the background when iOS
grants it time. Background refresh is decided by iOS and is not prompt or
guaranteed, and Health cannot be written while the device is locked. Readings
that could not be written are written at the next sync.

To get a weigh-in into Health without opening this app, use the **Sync Weigh-Ins**
action it adds to Shortcuts. In Shortcuts › Automation, create one that runs it
"When Health is opened" (or any other app you look at your weight in), set to Run
Immediately. The phone is unlocked at that moment, so the write succeeds.

A normal sync re-reads the last two weeks, which is also how deletions on the
server are noticed. **Settings › Reload All Readings** re-reads everything.

### Push wake-up (optional)

If the server has the push feature and an Apple push key, it sends a silent push
after each new weigh-in and the app syncs in the background, without being
opened. This is the only part that involves a hosted service: the wake-up
travels through Apple's push service. It carries no reading data; the app
fetches readings from your server itself. Settings › Sync on New Weigh-In shows
whether it is on. iOS may delay silent pushes and does not deliver them to an
app that was force-quit, and the phone must be able to reach the server when it
wakes.

The push entitlement needs a paid Apple developer team. To build with a free
personal team, remove `aps-environment` from `Config/YourOwnWeigh.entitlements`.

## Building

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and set your
   team ID and a bundle ID prefix.
2. Open `YourOwnWeigh.xcodeproj` and run the `YourOwnWeigh` scheme.

### Tests

```sh
# Networking, decoding and Health mapping; runs on the Mac.
swift test --package-path YOWKit

# End to end in a simulator, against a real YourOwnWeigh server that has a
# person named Alex with readings.
TEST_RUNNER_YOW_TEST_URL=http://127.0.0.1:18080 TEST_RUNNER_YOW_TEST_PASSWORD=... \
  xcodebuild test -project YourOwnWeigh.xcodeproj -scheme YourOwnWeigh \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -parallel-testing-enabled NO
```

## Layout

- `YOWKit/`: Swift package with no UI or HealthKit dependency. The API client,
  models, certificate handling, and the rules for what goes to Health.
- `YourOwnWeigh/`: the app. `Model/` holds the cache (SwiftData), settings and
  sync; `Health/` the HealthKit writer; `Views/` the SwiftUI screens.
- `YourOwnWeighUITests/`: the end-to-end test.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). To report a security problem, see
[SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE).
