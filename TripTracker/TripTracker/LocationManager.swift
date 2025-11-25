import Foundation
import CoreLocation
import CoreMotion
import Combine

class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let locationManager = CLLocationManager()
    private let motionActivityManager = CMMotionActivityManager()
    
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
        locationManager.startUpdatingLocation()
    }
    
    func stopTracking() {
        locationManager.stopUpdatingLocation()
    }
    
    // MARK: - CLLocationManagerDelegate
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        lastLocation = location
        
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
    }
}
