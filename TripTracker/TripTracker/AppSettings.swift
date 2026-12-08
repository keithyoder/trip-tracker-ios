import Foundation
import Combine

class AppSettings: ObservableObject {
    static let shared = AppSettings()
    
    // MARK: - Activity Mode Settings
    @Published var trackWalking: Bool {
        didSet { UserDefaults.standard.set(trackWalking, forKey: "trackWalking") }
    }
    
    @Published var trackRunning: Bool {
        didSet { UserDefaults.standard.set(trackRunning, forKey: "trackRunning") }
    }
    
    @Published var trackCycling: Bool {
        didSet { UserDefaults.standard.set(trackCycling, forKey: "trackCycling") }
    }
    
    @Published var trackAutomotive: Bool {
        didSet { UserDefaults.standard.set(trackAutomotive, forKey: "trackAutomotive") }
    }
    
    @Published var trackStationary: Bool {
        didSet { UserDefaults.standard.set(trackStationary, forKey: "trackStationary") }
    }
    
    @Published var trackUnknown: Bool {
        didSet { UserDefaults.standard.set(trackUnknown, forKey: "trackUnknown") }
    }
    
    // MARK: - Auto Tracking Setting
    @Published var autoStartTracking: Bool {
        didSet { UserDefaults.standard.set(autoStartTracking, forKey: "autoStartTracking") }
    }
    
    // MARK: - Device Name
    /// Normalised name (lowercase letters, digits, hyphens). Empty until the user sets one.
    @Published var deviceName: String {
        didSet { UserDefaults.standard.set(deviceName, forKey: "deviceName") }
    }
    
    /// "pi" is the car's device name; the server would read a phone using it as the car.
    static func isReservedName(_ name: String) -> Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "pi"
    }
    
    /// Trim, lowercase and validate a name. Returns nil if it is not 1-32 chars of a-z, 0-9, "-".
    static func normalizeName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard (1...32).contains(name.count) else { return nil }
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-".unicodeScalars)
        guard name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        guard !isReservedName(name) else { return nil }
        return name
    }
    
    private init() {
        // Load saved settings or use defaults
        self.trackWalking = UserDefaults.standard.object(forKey: "trackWalking") as? Bool ?? true
        self.trackRunning = UserDefaults.standard.object(forKey: "trackRunning") as? Bool ?? true
        self.trackCycling = UserDefaults.standard.object(forKey: "trackCycling") as? Bool ?? true
        self.trackAutomotive = UserDefaults.standard.object(forKey: "trackAutomotive") as? Bool ?? true
        self.trackStationary = UserDefaults.standard.object(forKey: "trackStationary") as? Bool ?? false
        self.trackUnknown = UserDefaults.standard.object(forKey: "trackUnknown") as? Bool ?? true
        self.autoStartTracking = UserDefaults.standard.bool(forKey: "autoStartTracking")
        // Re-normalise on load so a hand-edited or legacy value can never reach the wire invalid.
        self.deviceName = AppSettings.normalizeName(UserDefaults.standard.string(forKey: "deviceName") ?? "") ?? ""
    }
    
    // MARK: - Helper Methods
    
    /// Check if the current activity type should be tracked
    func shouldTrackActivity(_ activity: ActivityType) -> Bool {
        switch activity {
        case .walking:
            return trackWalking
        case .running:
            return trackRunning
        case .cycling:
            return trackCycling
        case .automotive:
            return trackAutomotive
        case .stationary:
            return trackStationary
        case .unknown:
            return trackUnknown
        }
    }
    
    /// Reset all settings to defaults
    func resetToDefaults() {
        trackWalking = true
        trackRunning = true
        trackCycling = true
        trackAutomotive = true
        trackStationary = false
        trackUnknown = true
        autoStartTracking = false
    }
}