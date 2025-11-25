import SwiftUI

@main
struct TripTrackerApp: App {
    @StateObject private var locationManager = LocationManager()
    @StateObject private var trackingService = TrackingService()
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(locationManager)
                .environmentObject(trackingService)
        }
    }
}
