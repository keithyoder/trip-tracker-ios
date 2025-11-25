import Foundation
import CoreLocation
import CoreMotion

enum ActivityType: String, Codable {
    case walking
    case running
    case cycling
    case automotive
    case stationary
    case unknown
}

struct TrackPoint: Codable, Identifiable {
    let id: UUID
    let latitude: Double
    let longitude: Double
    let altitude: Double
    let timestamp: Date
    let speed: Double
    let heading: Double?
    let accuracy: Double
    let iosActivity: String
    
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    
    init(location: CLLocation, activity: ActivityType, lastKnownHeading: Double? = nil) {
        self.id = UUID()
        self.latitude = location.coordinate.latitude
        self.longitude = location.coordinate.longitude
        self.altitude = location.altitude
        self.timestamp = location.timestamp
        self.speed = location.speed >= 0 ? location.speed : 0.0
        
        // Use current heading if valid, otherwise fall back to last known heading
        if location.course >= 0 {
            self.heading = location.course
        } else {
            self.heading = lastKnownHeading
        }
        
        self.accuracy = location.horizontalAccuracy
        self.iosActivity = activity.rawValue
    }
    
    enum CodingKeys: String, CodingKey {
        case id
        case latitude
        case longitude
        case altitude
        case timestamp
        case speed
        case heading
        case accuracy
        case iosActivity = "ios_activity"
    }
}

struct Track: Codable, Identifiable {
    let id: UUID
    let startTime: Date
    let endTime: Date
    let points: [TrackPoint]
    let totalDistance: Double
    let duration: TimeInterval
    
    var name: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return "Track \(formatter.string(from: startTime))"
    }
}
