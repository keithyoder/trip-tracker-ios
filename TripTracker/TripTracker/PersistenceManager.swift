import Foundation
import CoreLocation

class PersistenceManager {
    private let uploadQueueKey = "upload_queue"
    private let lastCoordinateKey = "last_known_coordinate"
    private let stepQueueKey = "step_upload_queue"
    private let stepLastEndKey = "step_last_end"
    
    // Upload Queue Management (for offline points)
    
    func saveUploadQueue(_ points: [TrackPoint]) {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(points)
            UserDefaults.standard.set(data, forKey: uploadQueueKey)
            print("💾 Saved \(points.count) points to upload queue")
        } catch {
            print("❌ Failed to save upload queue: \(error.localizedDescription)")
        }
    }
    
    func loadUploadQueue() -> [TrackPoint] {
        guard let data = UserDefaults.standard.data(forKey: uploadQueueKey) else {
            print("ℹ️ No upload queue found")
            return []
        }
        
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let points = try decoder.decode([TrackPoint].self, from: data)
            print("📥 Loaded \(points.count) points from upload queue")
            return points
        } catch {
            print("❌ Failed to load upload queue: \(error.localizedDescription)")
            return []
        }
    }
    
    func clearUploadQueue() {
        UserDefaults.standard.removeObject(forKey: uploadQueueKey)
        print("🗑️ Upload queue cleared")
    }

    // Last Known Position (used to open the map where you last were)

    func saveLastCoordinate(_ coordinate: CLLocationCoordinate2D) {
        UserDefaults.standard.set(["lat": coordinate.latitude, "lon": coordinate.longitude],
                                  forKey: lastCoordinateKey)
    }

    func loadLastCoordinate() -> CLLocationCoordinate2D? {
        guard let dict = UserDefaults.standard.dictionary(forKey: lastCoordinateKey) as? [String: Double],
              let lat = dict["lat"], let lon = dict["lon"] else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
    }

    // Step Samples

    func saveStepQueue(_ samples: [StepSample]) {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            UserDefaults.standard.set(try encoder.encode(samples), forKey: stepQueueKey)
        } catch {
            print("❌ Failed to save step queue: \(error.localizedDescription)")
        }
    }

    func loadStepQueue() -> [StepSample] {
        guard let data = UserDefaults.standard.data(forKey: stepQueueKey) else { return [] }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode([StepSample].self, from: data)
        } catch {
            print("❌ Failed to load step queue: \(error.localizedDescription)")
            return []
        }
    }

    func saveStepLastEnd(_ date: Date) {
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: stepLastEndKey)
    }

    func loadStepLastEnd() -> Date? {
        guard UserDefaults.standard.object(forKey: stepLastEndKey) != nil else { return nil }
        return Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: stepLastEndKey))
    }
}
