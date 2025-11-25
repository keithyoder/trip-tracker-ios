import Foundation

class PersistenceManager {
    private let uploadQueueKey = "upload_queue"
    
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
}
