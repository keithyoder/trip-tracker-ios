# TripTracker iOS App

An iOS application that tracks GPS location, detects activity type (walking, running, cycling, driving), displays routes on Apple Maps, and seamlessly syncs data to RabbitMQ with offline queue support.

## Features

- 📍 **Real-time GPS Tracking**: High-accuracy location tracking
- 🗺️ **Apple Maps Integration**: Visual display of your current track on Apple Maps with customizable polylines
- 🏃 **Activity Detection**: Automatically detects if you're walking, running, cycling, or driving using CoreMotion
- ⚙️ **Activity Filtering**: Configurable settings to track only specific activity types
- 💾 **Offline Queue System**: Automatically queues GPS points when offline and uploads when connection restored
- 🌐 **Smart Upload Management**: Real-time network monitoring with automatic retry logic
- 📤 **GPX Export**: Export tracks as standard GPX 1.1 files compatible with Strava, Garmin Connect, and other fitness platforms
- 📊 **Live Statistics**: Real-time display of distance, duration, speed, and current activity
- 🎨 **Modern UI**: SwiftUI interface with Liquid Glass styling and live network status indicators
- 👣 **Automatic Step Tracking**: Step counts sent every 60 seconds, with background wake-ups when tracking is off
- 🐰 **RabbitMQ Integration**: Cloud-synced GPS data via MongoDB-compatible document format

## Requirements

- iOS 26.1+ (the project's deployment target)
- Xcode 26+
- Swift 5 language mode
- RabbitMQ server with Management plugin enabled
- Ruby backend consumer (optional, for MongoDB integration)

## Installation

### 1. Clone or Create Project

```bash
git clone <repo-url>
open TripTracker/TripTracker.xcodeproj
```

The project has no third-party dependencies. Background location and motion detection need a physical device.

### 2. Configure Info.plist

The `Info.plist` file includes all necessary permissions:

- **Location permissions**:
  - `NSLocationAlwaysAndWhenInUseUsageDescription`: "TripTracker needs your location to record your trips and activities."
  - `NSLocationWhenInUseUsageDescription`: "TripTracker needs your location to track your current position."
- **Motion permissions**:
  - `NSMotionUsageDescription`: "TripTracker uses motion data to detect your activity type (walking, running, cycling, or driving)."
- **Background modes**:
  - Location updates
  - Background fetch

Make sure to customize the permission descriptions to match your use case.

### 3. Configure RabbitMQ Connection

`Config.swift` is gitignored, and the app won't compile without it. Copy the template and fill in your values:

```bash
cp TripTracker/TripTracker/Config.swift.template TripTracker/TripTracker/Config.swift
```

It looks like this:

```swift
struct Config {
    struct RabbitMQ {
        static let host = "your-server.com"
        static let port = 15672  // Management API port
        static let username = "your-username"
        static let password = "your-password"
        static let vhost = "/"
        static let queueName = "gps_tracks"  // Or your queue name
    }
}
```

### 4. Enable Background Modes

In Xcode:
1. Select your target
2. Go to "Signing & Capabilities"
3. Add "Background Modes" capability
4. Enable:
   - ✅ Location updates
   - ✅ Background fetch

### 5. Add Required Frameworks

The app uses the following frameworks (already included in iOS):
- CoreLocation
- CoreMotion
- MapKit
- SwiftUI
- Combine
- Network (for connectivity monitoring)
- HealthKit (only used to wake the app for step updates; see Step Tracking)

## RabbitMQ Setup

### Using RabbitMQ Management HTTP API

The app uses RabbitMQ's Management HTTP API for reliable message publishing:

1. **Install RabbitMQ with Management plugin**:
```bash
# On macOS with Homebrew
brew install rabbitmq

# Enable management plugin
rabbitmq-plugins enable rabbitmq_management
```

2. **Start RabbitMQ**:
```bash
brew services start rabbitmq
```

3. **Access management interface**: `http://localhost:15672`
   - Default credentials: `guest/guest`

4. **Create queue**: `gps_tracks` (or whatever `queueName` you set in `Config.swift`)

### Message Format

GPS points are uploaded in real-time as MongoDB-compatible documents:

```json
{
  "collection": "logs",
  "document": {
    "_id": "ios_2025-11-25T19:30:45Z",
    "timestamp": "2025-11-25T19:30:45Z",
    "device": "keith",
    "gps_latitude": 37.7749,
    "gps_longitude": -122.4194,
    "gps_altitude": 50.0,
    "gps_speed": 1.5,
    "gps_heading": 180.0,
    "gps_timestamp": "2025-11-25T19:30:45Z",
    "gps_accuracy": 10.0,
    "ios_activity": "walking"
  }
}
```

**Key Features**:
- MongoDB-compatible `_id` with `ios_` prefix
- ISO8601 timestamps
- Automatic heading retention (uses last known heading when GPS heading unavailable)
- Activity type detection
- Device identification: `device` is the **Name** set in Settings (e.g. `keith`), or `ios` until one is set. GPS never waits for a Name.

### Step Tracking

Steps are recorded automatically, independent of GPS tracking, and sent to the same queue with `"collection": "steps"`:

```json
{
  "collection": "steps",
  "document": {
    "_id": "ios_keith_steps_2026-12-08T14:03:00Z",
    "timestamp": "2026-12-08T14:04:00Z",
    "device": "keith",
    "start": "2026-12-08T14:03:00Z",
    "end": "2026-12-08T14:04:00Z",
    "steps": 87,
    "distance": 61.2
  }
}
```

- `steps` is the count within `[start, end]`, not a running total. `distance` (metres) is optional.
- The app polls the pedometer (`CMPedometer`) every 60 seconds and sends the steps since the last recorded interval. Intervals with zero steps are not sent. After the app has been suspended, one sample covers the whole gap (up to about 7 days of history).
- The Name must be set before any step sample is sent. Samples are held locally until then. Each sample is stamped once with the Name and its `_id`, so a retry sends the identical `_id`. Your server should **upsert on `_id`** and reject samples without `device`. Changing the Name only affects new samples.
- Name rules: 1-32 characters, letters, digits and hyphens, lowercased. `pi` is reserved for the car's device and is rejected.
- Samples use their own offline queue and retry on the next poll.

#### Background step updates (tracking off)

With tracking off the app is normally suspended, so two wake-ups trigger a step poll:

- **HealthKit background delivery:** iOS wakes the app about hourly (at best) when new step data is recorded. HealthKit is only a trigger. The steps still come from `CMPedometer`. iOS may hold these wake-ups while the phone is locked.
- **Significant location change:** iOS wakes the app when you move a few hundred metres. This needs **Always** location permission.

Force-quitting the app prevents all background wake-ups until you open it again. Steps taken while the app wasn't running are still counted by the OS and are sent as one catch-up sample when the app next runs.

Permissions needed: Motion & Fitness, Health (read access to Steps), and Always location. The HealthKit entitlements are in `TripTracker/TripTracker.entitlements`.

## Usage

### First Launch: Set a Name

Settings opens on first launch. Enter a **Name** (for example `keith`). Each phone needs a different Name, because it is part of the step `_id` and tells the server which phone sent the data.

### Starting Tracking

1. Launch the app
2. Grant location ("Always Allow") and motion permissions
3. Configure activity filters in Settings (optional)
4. Tap the **Start** button
5. The app begins tracking your location and detecting activity

### During Tracking

- **Map View**: Real-time route visualization with blue polyline
- **Stats Overlay**: Distance, duration, speed, and current activity
- **Network Status**: 
  - 🟢 WiFi icon: Connected and uploading in real-time
  - 🔴 WiFi slash icon: Offline, points queued
  - 🟠 Number indicator: Queued points waiting to upload

### Activity Filtering

Configure which activities to track in Settings:
- ✅ Walking
- ✅ Running
- ✅ Cycling
- ✅ Driving
- ⬜ Stationary (usually disabled)
- ⬜ Unknown (usually disabled)

When an activity is disabled, GPS points during that activity are skipped.

### Offline Behavior

The app intelligently handles network connectivity:

1. **Going Offline**: Points are automatically queued locally
2. **While Offline**: Queue count displayed in UI
3. **Coming Online**: Automatic upload retry when the connection returns (the queue drains in order and stops at the first failure)
4. **Manual Retry**: Tap "Retry" button to force upload attempt

### Saving and Exporting Tracks

#### GPX Export (New!)
1. Stop tracking
2. Tap **Share GPX** button
3. Choose sharing method:
   - AirDrop to other devices
   - Save to Files app
   - Share via Messages, Email
   - Import to Strava, Garmin Connect, etc.

**GPX Format**: Industry-standard GPX 1.1 with:
- Track points with timestamp, elevation, speed
- Waypoint metadata
- Compatible with all major fitness platforms

#### Clear Track
After exporting/saving, use **Clear** to reset current track and start fresh.

## Architecture

### Core Components

```
TripTrackerApp.swift          # App entry point with environment setup
├── LocationManager.swift     # GPS + Motion tracking with heading retention
├── TrackingService.swift     # Orchestrates tracking, queue, and upload logic
├── RabbitMQService.swift     # Cloud sync via RabbitMQ Management API
├── PersistenceManager.swift  # Persists the offline upload queue
├── AppSettings.swift         # User preferences and activity filtering
├── GPXGenerator.swift        # GPX 1.1 file generation
├── Models.swift              # TrackPoint and Track data models
├── ContentView.swift         # Main UI with map and controls
├── MapView.swift             # UIKit wrapper for MKMapView
└── AppConfiguration.swift    # Currently unused (see Customization)
```

### Data Flow

```
┌──────────────────┐
│ LocationManager  │ ← CoreLocation + CoreMotion
│ (GPS + Heading)  │
└────────┬─────────┘
         │ Location Updates
         ↓
┌──────────────────┐
│ TrackingService  │ ← Activity Filtering (AppSettings)
│ (Orchestration)  │
└────┬────────┬────┘
     │        │
     │        └─────────→ PersistenceManager (Local Queue)
     │                            │
     ↓                            ↓
RabbitMQService ←──────── Network Monitor
     │                     (Auto-retry on reconnect)
     ↓
RabbitMQ Server → Ruby Consumer → MongoDB
```

## Customization

### GPS Tracking Settings

> **Note:** `AppConfiguration.swift` is not referenced by any other file, so editing it has no effect yet. The values below are currently hardcoded in `TrackingService.swift` (50 m accuracy limit, 5 m minimum distance) and `LocationManager.swift`. The RabbitMQ settings that are actually used live in `Config.swift`.

Intended settings in `AppConfiguration.swift`:

```swift
struct Location {
    static let desiredAccuracy = kCLLocationAccuracyBest
    static let minimumDistance: CLLocationDistance = 5  // meters
    static let maximumAccuracy: CLLocationAccuracy = 50  // meters
    static let allowsBackgroundUpdates = true
    static let pausesLocationUpdatesAutomatically = false
}
```

**Accuracy Options**:
- `kCLLocationAccuracyBestForNavigation` (highest battery drain)
- `kCLLocationAccuracyBest` (recommended)
- `kCLLocationAccuracyNearestTenMeters`
- `kCLLocationAccuracyHundredMeters`

### Activity Detection

```swift
struct Activity {
    static let enableActivityDetection = true
    static let activityUpdateInterval: TimeInterval = 10.0
}
```

### Map Customization

In `MapView.swift` Coordinator:

```swift
func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
    if let polyline = overlay as? MKPolyline {
        let renderer = MKPolylineRenderer(polyline: polyline)
        renderer.strokeColor = .systemBlue  // Change color
        renderer.lineWidth = 4              // Change width
        return renderer
    }
    return MKOverlayRenderer(overlay: overlay)
}
```

### Upload Queue Configuration

```swift
struct Upload {
    static let autoUploadOnWiFi = false  // Future feature
    static let batchSize = 10
    static let uploadTimeout: TimeInterval = 60
}
```

## Privacy & Security

### Location Data

- **Local Storage**: Only the offline upload queue is persisted (UserDefaults); the current track lives in memory
- **Cloud Sync**: Only uploaded when network available (with user awareness)
- **Credentials**: Never commit RabbitMQ credentials to version control
- **Encryption**: Consider implementing encryption for sensitive tracks

### Best Practices

1. **Production Deployment**:
   - Use HTTPS for RabbitMQ connections
   - Implement proper authentication/authorization
   - Use environment-specific configurations
   - Enable SSL for RabbitMQ Management API

2. **User Controls**:
   - Activity filtering settings
   - Manual upload control
   - Track deletion capabilities
   - Clear privacy policy

3. **Data Management**:
   - Regular queue cleanup
   - Track retention policies
   - Offline storage limits

## Troubleshooting

### Location Not Updating

**Symptoms**: Map doesn't show current position, no track points recorded

**Solutions**:
1. Check location permissions: Settings → Privacy → Location → TripTracker → "Always"
2. Ensure Location Services enabled: Settings → Privacy → Location Services
3. Verify background modes configured in Xcode
4. Check device GPS signal (go outdoors if indoors)
5. Review accuracy filtering in `TrackingService.addTrackPoint` (points with accuracy worse than 50 m are dropped)

### Activity Detection Not Working

**Symptoms**: Activity shows as "Unknown" or doesn't change

**Solutions**:
1. Grant Motion & Fitness permission: Settings → Privacy → Motion & Fitness
2. Verify `CMMotionActivityManager.isActivityAvailable()` returns true
3. Some activities require sustained movement (e.g., running vs. walking)
4. iOS Simulator has limited motion capabilities - use physical device

### Heading Always Nil

**Symptoms**: GPS heading is always -1 or nil

**Solutions**:
1. **You need to be moving** - GPS heading requires motion
2. Check that `lastKnownHeading` is being saved in LocationManager
3. Verify TrackPoint receives lastKnownHeading parameter
4. Heading data takes time to stabilize - wait 10-30 seconds while moving

### RabbitMQ Connection Failed

**Symptoms**: Error messages about RabbitMQ, points queuing indefinitely

**Solutions**:
1. Verify server address and port (15672 for Management API)
2. Check credentials in `Config.swift`
3. Ensure RabbitMQ Management plugin enabled:
   ```bash
   rabbitmq-plugins enable rabbitmq_management
   ```
4. Test connection manually: `http://your-server:15672`
5. Check firewall/network settings
6. Verify vhost encoding (use `%2F` for `/` in URLs)
7. Review console logs for detailed error messages

### Upload Queue Not Clearing

**Symptoms**: Queue count stays high even when online

**Solutions**:
1. Check network connectivity indicator (WiFi icon)
2. Verify RabbitMQ server is accessible
3. Tap "Retry" button to force upload attempt
4. Check console logs for upload errors
5. Verify queue name matches RabbitMQ configuration
6. Ensure proper JSON format (collection wrapper required)

### Background Tracking Stops

**Symptoms**: App stops recording when in background

**Solutions**:
1. Location permission must be "Always Allow" (not "While Using")
2. Verify background modes enabled in Xcode capabilities
3. Check battery settings - Low Power Mode restricts background activity
4. iOS may pause after extended periods - this is system behavior
5. Ensure `allowsBackgroundLocationUpdates = true` and `pausesLocationUpdatesAutomatically = false` in `LocationManager.swift`

### GPX Export Issues

**Symptoms**: GPX file won't open, missing data, format errors

**Solutions**:
1. Verify track has points before exporting
2. Check GPX 1.1 format compliance
3. Test with multiple apps (some apps are picky about GPX format)
4. Ensure timestamps are ISO8601 format
5. Validate elevation and speed data present

## Performance Considerations

### Battery Usage
- **GPS tracking**: Most battery-intensive component
- **Background mode**: Additional battery drain
- **Activity detection**: Moderate impact
- **Network uploads**: Minimal impact when using WiFi

**Optimization Tips**:
- Lower accuracy for casual tracking
- Increase minimum distance between points
- Disable unused activity types
- Use WiFi for uploads when possible

### Data Storage
- **Each track point**: ~200 bytes
- **Typical 1-hour walk**: ~1,200 points = 240 KB
- **Upload queue**: Persisted to UserDefaults
- **Recommendation**: Implement cleanup for tracks older than 30 days

### Network Usage
- **Per point**: ~300 bytes JSON payload
- **1-hour track**: ~360 KB total
- **Recommendation**: Upload over WiFi for large tracks

### Memory
- **Current track**: Kept in memory during tracking
- **Long tracks**: Can reach 5-10 MB for multi-hour trips
- **Recommendation**: Consider periodic saves for very long tracks

## Advanced Features

### Auto-Start Tracking (Planned)

Future implementation to automatically start tracking on activity detection:

```swift
// In AppSettings
var autoStartTracking: Bool = false
var autoStartActivities: [ActivityType] = [.walking, .running, .cycling]

// Background activity monitoring
CMMotionActivityManager().startActivityUpdates { activity in
    if shouldAutoStart(activity) {
        trackingService.startTracking()
    }
}
```

### Batch Upload Optimization

For improved efficiency with large track histories:

```swift
// Upload in batches
for batch in tracks.chunked(into: 10) {
    try await rabbitmqService.publishBatch(batch)
}
```

### HealthKit Integration (Future)

HealthKit is currently used only as a wake-up trigger for step updates (see Step Tracking). Syncing track data with Apple Health is not implemented:
- Distance
- Active calories
- Workout sessions
- Elevation gained

## Ruby Backend Consumer (Optional)

If using the MongoDB integration, your Ruby consumer should expect:

```ruby
# consumer.rb
message = JSON.parse(payload)
collection = message['collection']  # "logs"
document = message['document']

# document['_id'] = "ios_2025-11-25T19:30:45Z"
# document['device'] = "ios"
# document['gps_latitude'] = 37.7749
# etc.

db[collection].insert_one(document)
```

This matches the message format sent by `RabbitMQService.swift`.

## Future Enhancements

- [ ] Auto-start tracking on activity detection
- [ ] Background activity monitoring with pause/resume
- [ ] Track history browser with GPX export
- [ ] Batch upload optimization
- [ ] Integration with HealthKit
- [ ] Apple Watch companion app
- [ ] Offline map tiles
- [ ] Route replay and animation
- [ ] Social sharing features
- [ ] Track statistics and analytics
- [ ] Custom map styles
- [ ] Geofencing capabilities
- [ ] AMQP direct connection (more efficient than HTTP API)

## Testing

### Physical Device Required

The following features require a physical iOS device:
- CoreMotion activity detection
- Accurate GPS tracking
- Background location updates
- True heading calculation

## License

MIT License - Feel free to use and modify

## Contributing

Contributions welcome! Please:
1. Fork the repository
2. Create a feature branch
3. Add tests for new features
4. Submit a pull request

## Support

For issues or questions:
- Open an issue on GitHub
- Check troubleshooting section above
- Review console logs for detailed error messages

## Acknowledgments

Built with:
- **SwiftUI** - Modern declarative UI framework
- **CoreLocation** - GPS and location services
- **CoreMotion** - Activity and motion detection
- **MapKit** - Apple Maps integration
- **Combine** - Reactive programming
- **RabbitMQ** - Message queue system

---

**Note**: This app requires a physical iOS device for full functionality. The iOS Simulator has limited CoreMotion, GPS, and background capabilities. For best results, test outdoors with clear sky view for optimal GPS signal.

## Version History

### v1.0 (Current)
- Smart heading retention system
- Activity filtering with user settings
- GPX 1.1 export with iOS share sheet
- Offline queue with network monitoring
- MongoDB-compatible message format
- Real-time network status indicators
- RabbitMQ integration
- Local track storage
