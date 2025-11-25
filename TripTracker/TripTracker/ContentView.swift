import SwiftUI
import MapKit

struct ContentView: View {
    @EnvironmentObject var locationManager: LocationManager
    @EnvironmentObject var trackingService: TrackingService
    @StateObject private var settings = AppSettings.shared
    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194),
        span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
    )
    @State private var showSettings = false
    @State private var hasInitializedLocation = false
    @State private var showShareSheet = false
    @State private var gpxFileURL: URL?
    
    var body: some View {
        ZStack {
            // Map View
            MapView(
                region: $region,
                trackPoints: trackingService.currentTrack,
                userLocation: locationManager.lastLocation
            )
            .edgesIgnoringSafeArea(.all)
            
            // Stats Overlay with Settings Button
            VStack {
                HStack(alignment: .top, spacing: 0) {
                    // Stats Panel
                    StatsView()
                        .padding()
                        .background(
                            RoundedRectangle(cornerRadius: 15)
                                .fill(Color(.systemBackground).opacity(0.9))
                                .shadow(radius: 5)
                        )
                    
                    // Settings Button
                    Button(action: {
                        showSettings = true
                    }) {
                        Image(systemName: "gear")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(
                                Circle()
                                    .fill(Color.blue)
                                    .shadow(color: .black.opacity(0.2), radius: 3, x: 0, y: 2)
                            )
                    }
                    .padding(.top, 8)
                }
                .padding([.horizontal, .top])
                
                Spacer()
            }
            
            // Control Panel
            VStack {
                Spacer()
                
                ControlPanel(
                    showShareSheet: $showShareSheet,
                    gpxFileURL: $gpxFileURL
                )
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color(.systemBackground))
                        .shadow(radius: 10)
                )
                .padding()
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
                    HStack {
                        Image(systemName: trackingService.isTracking ? "stop.fill" : "play.fill")
                        Text(trackingService.isTracking ? "Stop" : "Start")
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(trackingService.isTracking ? Color.red : Color.green)
                    .cornerRadius(10)
                }
                
                // Share GPX Button
                Button(action: {
                    shareTrack()
                }) {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                        Text("Share")
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .cornerRadius(10)
                }
                .disabled(trackingService.currentTrack.isEmpty)
                
                // Retry Upload Button (only show if there's a queue)
                if trackingService.queuedPointsCount > 0 {
                    Button(action: {
                        trackingService.retryUploadQueue()
                    }) {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                            Text("Retry")
                        }
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.orange)
                        .cornerRadius(10)
                    }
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
