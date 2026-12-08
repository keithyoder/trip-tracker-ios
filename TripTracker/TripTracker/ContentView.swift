import SwiftUI
import MapKit

struct ContentView: View {
    @EnvironmentObject var locationManager: LocationManager
    @EnvironmentObject var trackingService: TrackingService
    @StateObject private var settings = AppSettings.shared
    @State private var region: MKCoordinateRegion
    @State private var showSettings = false
    @State private var hasInitializedLocation = false
    @State private var showShareSheet = false
    @State private var gpxFileURL: URL?
    
    init() {
        // Open where the user last was; fall back to a fixed default on the very first launch
        let start = PersistenceManager().loadLastCoordinate()
            ?? CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194)
        _region = State(initialValue: MKCoordinateRegion(
            center: start,
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        ))
    }
    
    var body: some View {
        ZStack {
            // Map View
            MapView(
                region: $region,
                trackPoints: trackingService.currentTrack,
                userLocation: locationManager.lastLocation
            )
            .edgesIgnoringSafeArea(.all)
            
            // Stats card on top, map controls stacked down the right edge (like Apple Maps)
            VStack(spacing: 12) {
                StatsView()
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                
                HStack {
                    Spacer()
                    
                    // Vertical stack of map controls; more buttons (e.g. recenter) can go here
                    VStack(spacing: 12) {
                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 48, height: 48)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel("Settings")
                    }
                }
                
                Spacer()
            }
            .padding(.horizontal)
            .padding(.top, 8)
            
            // Control Panel
            VStack {
                Spacer()
                
                ControlPanel(
                    showShareSheet: $showShareSheet,
                    gpxFileURL: $gpxFileURL
                )
                .padding()
                .glassEffect(.regular, in: .rect(cornerRadius: 28))
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showShareSheet) {
            if let url = gpxFileURL {
                ShareSheet(items: [url])
            }
        }
        .onAppear {
            // Request permissions first
            locationManager.requestPermissions()
            
            // Initialize map to current location if available
            if let currentLocation = locationManager.lastLocation {
                region.center = currentLocation.coordinate
                hasInitializedLocation = true
                print("📍 Initialized map to current location: \(currentLocation.coordinate.latitude), \(currentLocation.coordinate.longitude)")
            }
            
            // Steps are held until a name exists, so ask for one on first launch
            if settings.deviceName.isEmpty {
                showSettings = true
            }
            
            // Auto-start tracking if enabled in settings
            if settings.autoStartTracking && !trackingService.isTracking {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    trackingService.startTracking(locationManager: locationManager)
                }
            }
        }
        .onChange(of: locationManager.lastLocation) { oldValue, newLocation in
            if let location = newLocation {
                // Update map to user's location on first GPS fix
                if !hasInitializedLocation {
                    region.center = location.coordinate
                    hasInitializedLocation = true
                    print("📍 Map centered to first GPS fix: \(location.coordinate.latitude), \(location.coordinate.longitude)")
                } else if trackingService.isTracking {
                    // Only update center when tracking (keeps map following user)
                    region.center = location.coordinate
                }
            }
        }
    }
}

struct ControlPanel: View {
    @EnvironmentObject var locationManager: LocationManager
    @EnvironmentObject var trackingService: TrackingService
    @Binding var showShareSheet: Bool
    @Binding var gpxFileURL: URL?
    
    var body: some View {
        VStack(spacing: 12) {
            // Queue status message
            if trackingService.queuedPointsCount > 0 {
                HStack {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundColor(.orange)
                    Text("\(trackingService.queuedPointsCount) points queued")
                        .font(.caption)
                        .foregroundColor(.orange)
                    Spacer()
                    if !trackingService.isOnline {
                        Text("Waiting for connection...")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal)
            }
            
            HStack(spacing: 20) {
                // Start/Stop Button
                Button(action: {
                    if trackingService.isTracking {
                        trackingService.stopTracking()
                    } else {
                        trackingService.startTracking(locationManager: locationManager)
                    }
                }) {
                    Label(trackingService.isTracking ? "Stop" : "Start",
                          systemImage: trackingService.isTracking ? "stop.fill" : "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(trackingService.isTracking ? .red : .green)
                
                // Share GPX Button
                Button(action: {
                    shareTrack()
                }) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(.blue)
                .disabled(trackingService.currentTrack.isEmpty)
                
                // Retry Upload Button (only show if there's a queue)
                if trackingService.queuedPointsCount > 0 {
                    Button(action: {
                        trackingService.retryUploadQueue()
                    }) {
                        Label("Retry", systemImage: "arrow.clockwise")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.orange)
                }
            }
        }
    }
    
    private func shareTrack() {
        // Generate GPX file
        if let url = trackingService.shareCurrentTrackAsGPX() {
            gpxFileURL = url
            showShareSheet = true
            print("📤 Sharing GPX file: \(url.lastPathComponent)")
        } else {
            print("❌ Failed to generate GPX file")
        }
    }
}

struct StatsView: View {
    @EnvironmentObject var locationManager: LocationManager
    @EnvironmentObject var trackingService: TrackingService
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: activityIcon)
                    .foregroundColor(.blue)
                Text(activityText)
                    .font(.headline)
                
                Spacer()
                
                // Network status indicator
                HStack(spacing: 4) {
                    Image(systemName: trackingService.isOnline ? "wifi" : "wifi.slash")
                        .foregroundColor(trackingService.isOnline ? .green : .red)
                    
                    if trackingService.queuedPointsCount > 0 {
                        Text("(\(trackingService.queuedPointsCount))")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
            }
            
            HStack(spacing: 20) {
                StatItem(
                    icon: "figure.walk",
                    title: "Distance",
                    value: String(format: "%.2f km", trackingService.totalDistance / 1000)
                )
                
                StatItem(
                    icon: "timer",
                    title: "Duration",
                    value: formatDuration(trackingService.duration)
                )
                
                StatItem(
                    icon: "speedometer",
                    title: "Speed",
                    value: String(format: "%.1f km/h", trackingService.currentSpeed * 3.6)
                )
            }
        }
        .padding()
    }
    
    var activityIcon: String {
        switch locationManager.currentActivity {
        case .walking: return "figure.walk"
        case .running: return "figure.run"
        case .cycling: return "bicycle"
        case .automotive: return "car.fill"
        default: return "questionmark.circle"
        }
    }
    
    var activityText: String {
        switch locationManager.currentActivity {
        case .walking: return "Walking"
        case .running: return "Running"
        case .cycling: return "Cycling"
        case .automotive: return "Driving"
        default: return "Unknown"
        }
    }
    
    func formatDuration(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        let secs = Int(seconds) % 60
        
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, secs)
        } else {
            return String(format: "%02d:%02d", minutes, secs)
        }
    }
}

struct StatItem: View {
    let icon: String
    let title: String
    let value: String
    
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.title3)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.subheadline)
                .bold()
        }
    }
}

// UIKit Share Sheet wrapper for SwiftUI
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        return controller
    }
    
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        // No update needed
    }
}
