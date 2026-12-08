# CLAUDE.md

TripTracker is a SwiftUI iOS app. It records GPS location and detected activity (walking, running, cycling, automotive). It streams each point to a RabbitMQ queue that feeds the user's trip telemetry service. It can also export GPX files.

## Layout

- Xcode project: `TripTracker/TripTracker.xcodeproj`
- Sources: `TripTracker/TripTracker/*.swift`. There are no tests and no Swift packages, only Apple frameworks.
- Deployment target is iOS 26.1 for both the project and the app target. The README says iOS 16, which is stale. iOS 26 APIs such as Liquid Glass can be used directly.
- Build and run through Xcode, or `xcodebuild -project TripTracker/TripTracker.xcodeproj -scheme TripTracker -destination 'platform=iOS Simulator,name=<device>' build`. Background location and CoreMotion only work properly on a real device.

## Setup: Config.swift (gitignored)

`Config.swift` is listed in `.gitignore` and holds the RabbitMQ credentials. `RabbitMQService` and `TrackingService` need it to compile. On a fresh clone, copy `TripTracker/TripTracker/Config.swift.template` to `Config.swift` and fill it in. Never commit it or hardcode credentials elsewhere. If you change the shape of `Config`, update the template too.

## Architecture

- `TripTrackerApp.swift` is the entry point. `ContentView.swift` is the main UI (map, stats overlay, start/stop, GPX share, network and queue indicators). It also auto-starts tracking when `autoStartTracking` is on.
- `LocationManager.swift` wraps CoreLocation and CoreMotion. It publishes `lastLocation`, `currentActivity` and `lastKnownHeading`.
- `TrackingService.swift` is the core `ObservableObject`. It subscribes to `LocationManager.$lastLocation` and builds `TrackPoint`s. It then uploads each one immediately or queues it. `NWPathMonitor` tracks connectivity.
  - A point is dropped if `horizontalAccuracy` is below 0 or above 50 m. It is also dropped if `AppSettings.shouldTrackActivity` rejects its activity. After the first point, it is dropped if it is less than 5 m from the previous one.
  - Pre-roll: a fix that passes the accuracy check but is rejected by the activity filter (e.g. stationary) goes into an in-memory buffer (last 60 s, max 100 fixes, oldest dropped first) instead of being discarded. When a moving activity (walking, running, cycling, automotive) is confirmed, the buffered fixes are published first, oldest to newest, labelled with that activity and the usual 5 m filter. Otherwise they age out and are never sent. A tracked but non-moving activity (unknown) clears the buffer. The buffer is cleared on start and stop.
  - Ordering: points publish in timestamp order. While online with an empty persisted queue they go through an in-memory FIFO; if one fails, everything still waiting moves to the persisted queue in order.
  - Upload path: if online, publish straight away. On failure, or when offline, append to `uploadQueue`. The queue is persisted through `PersistenceManager` and drained on reconnect or by the manual retry. Draining stops at the first failure.
- `RabbitMQService.swift` publishes through the RabbitMQ Management HTTP API (`POST /api/exchanges/{vhost}/amq.default/publish`) with Basic auth. It does not use AMQP. `Config.RabbitMQ.port` is therefore the management port (15672), not 5672. The transport is plain `http://`.
- `PersistenceManager.swift` stores the offline queue as JSON in `UserDefaults`, under the key `upload_queue`.
- `AppSettings.swift` is the `AppSettings.shared` singleton, backed by `UserDefaults`. It holds the per-activity track toggles and `autoStartTracking`.
- `Models.swift` defines `TrackPoint` and the activity enum. `GPXGenerator.swift` writes GPX 1.1 files. `MapView.swift` wraps MapKit. `SettingsView.swift` is the settings screen.

## Wire format (consumed by a Ruby worker that writes to MongoDB)

Each message is `{"collection": "logs", "document": {...}}`. The document has `_id` (`ios_<ISO8601 now>`), `timestamp`, `device` (the Name setting, or `"ios"` until one is set; GPS never waits for a Name), `gps_latitude`, `gps_longitude`, `gps_altitude`, `gps_speed`, `gps_heading`, `gps_timestamp`, `gps_accuracy` and `ios_activity`. Treat these field names as a contract with the backend. Do not rename them without asking.

Step samples use `{"collection": "steps", "document": {...}}` on the same queue. The document has `_id` (`ios_<name>_steps_<ISO8601 interval start>`), `timestamp` (interval end), `device` (the user's Name setting, e.g. `keith`, not `ios`), `start`, `end`, `steps` (count within the interval, not a running total) and optional `distance` (metres). The server upserts on `_id` and rejects samples without `device`. `StepService` polls `CMPedometer` every 60 s from app launch, independent of GPS tracking. It persists `step_last_end` and its own queue (`step_upload_queue`) in `UserDefaults`. Zero-step intervals are not sent. With tracking off the app is suspended, so `StepService` is also woken by an hourly HealthKit observer query (`stepCount` background delivery, used only as a trigger; steps still come from `CMPedometer`) and by significant-location-change events (needs Always permission). `AppDelegate` starts `LocationManager.shared` and `StepService.shared` at launch so background relaunches work. The HealthKit entitlements live in `TripTracker/TripTracker.entitlements`.

The Name (`AppSettings.deviceName`, normalised to 1-32 chars of `a-z0-9-`) must be set before any step sample is uploaded. Until then samples are held in the queue. A sample is stamped with `deviceName` and `id` once, just before its first upload attempt, and is never re-stamped. Changing the name affects only unstamped samples. The name `pi` is reserved for the car and is rejected, because the server treats any device other than `pi` as a phone. `Reset to Defaults` deliberately leaves the name alone.

`logs` `_id` and `timestamp` are derived from the fix's capture time (`ios_<ISO8601 of the fix>`), the same instant as `gps_timestamp`. A retried or late send therefore keeps the same `_id`. Two fixes captured within the same second would share an `_id`; at about 1 fix per second this is rare. Both phones also use the same `_id` shape, so two phones fixing in the same second would collide.

## Gotchas

- `AppConfiguration.swift` is currently unused. Nothing references it, and it duplicates settings that are hardcoded elsewhere, such as the 50 m accuracy limit and the 5 m minimum distance. The live RabbitMQ config is `Config.swift`. Don't assume a change to `AppConfiguration` has any effect.
- The README's example `Config` (`enum`, queue `telemetry_sync`) differs from the template (`struct`, queue `gps_tracks`). Trust the template and the code.
- Logging is `print` with emoji prefixes. Keep that style. `RabbitMQService` logs the host, URL and response bodies, but it must never log credentials.
- Background tracking depends on the Info.plist location and motion usage strings and on the Background Modes capability (location updates). Keep them intact when editing `Info.plist` or the project settings.
