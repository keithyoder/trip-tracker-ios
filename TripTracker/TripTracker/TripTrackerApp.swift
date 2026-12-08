import SwiftUI
import UIKit

/// Starts the long-lived services at launch, including background relaunches
/// (HealthKit or significant-location wake-ups) where no UI is ever shown.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = LocationManager.shared
        StepService.shared.start()
        return true
    }
}

@main
struct TripTrackerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var locationManager = LocationManager.shared
    @StateObject private var trackingService = TrackingService()
    @StateObject private var stepService = StepService.shared
    @Environment(\.scenePhase) private var scenePhase
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(locationManager)
                .environmentObject(trackingService)
                .environmentObject(stepService)
                .onAppear { stepService.start() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task { @MainActor in await stepService.poll() }
                    }
                }
        }
    }
}
