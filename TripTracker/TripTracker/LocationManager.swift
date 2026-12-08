import Foundation
import CoreLocation
import CoreMotion
import Combine

extension Notification.Name {
    /// Posted when a location update arrives while GPS tracking is off (significant-change wake-ups).
    static let locationWake = Notification.Name("locationWake")
}

class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    /// Created at launch by the AppDelegate so a background relaunch can receive location events.
    static let shared = LocationManager()
    
    private let locationManager = CLLocationManager()
    private var isTracking = false
    private let motionActivityManager = CMMotionActivityManager()
    private let persistenceManager = PersistenceManager()
    
    @Published var lastLocation: CLLocation?
    @Published var currentActivity: ActivityType = .unknown
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var lastKnownHeading: Double?
    
    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.showsBackgroundLocationIndicator = true
        
        setupActivityTracking()
    }
    
    func requestPermissions() {
        locationManager.requestAlwaysAuthorization()
        
        if CMMotionActivityManager.isActivityAvailable() {
            motionActivityManager.startActivityUpdates(to: .main) { [weak self] activity in
                guard let activity = activity else { return }
                self?.updateActivity(activity)
            }
        }
    }
    
    private func setupActivityTracking() {
        guard CMMotionActivityManager.isActivityAvailable() else {
            print("Motion activity tracking not available")
            return
        }
    }
    
    private func updateActivity(_ activity: CMMotionActivity) {
        if activity.walking {
            currentActivity = .walking
        } else if activity.running {
            currentActivity = .running
        } else if activity.cycling {
            currentActivity = .cycling
        } else if activity.automotive {
            currentActivity = .automotive
        } else if activity.stationary {
            currentActivity = .stationary
        } else {
            currentActivity = .unknown
        }
    }
    
    func startTracking() {
        isTracking = true
        locationManager.startUpdatingLocation()
    }
    
    func stopTracking() {
        isTracking = false
        locationManager.stopUpdatingLocation()
    }
    
    // MARK: - CLLocationManagerDelegate
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        lastLocation = location
        persistenceManager.saveLastCoordinate(location.coordinate)
        
        // Not tracking: this is a significant-change wake-up (or the one-shot fix). Let the
        // step service poll; while tracking, its own 60 s timer already covers this.
        if !isTracking {
            NotificationCenter.default.post(name: .locationWake, object: nil)
        }
        
        // Save valid heading for future use
        if location.course >= 0 {
            lastKnownHeading = location.course
        }
    }
    
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Location manager failed with error: \(error.localizedDescription)")
    }
    
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        
        // Get a one-shot fix so the map can center on the user before tracking starts
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            break
        }
        
        // Low-power wake-ups when you move a few hundred metres, even with tracking off.
        // Needs "Always" permission and does not show the background location indicator.
        if manager.authorizationStatus == .authorizedAlways {
            manager.startMonitoringSignificantLocationChanges()
        }
    }
}
