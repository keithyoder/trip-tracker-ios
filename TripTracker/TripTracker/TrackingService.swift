import Foundation
import CoreLocation
import Combine
import Network
import UIKit

class TrackingService: ObservableObject {
    @Published var isTracking = false
    @Published var currentTrack: [TrackPoint] = []
    @Published var totalDistance: Double = 0
    @Published var duration: TimeInterval = 0
    @Published var currentSpeed: Double = 0
    @Published var isOnline = false
    @Published var queuedPointsCount = 0
    
    private var locationManager: LocationManager?
    private var cancellables = Set<AnyCancellable>()
    private var startTime: Date?
    private var timer: Timer?
    private let persistenceManager = PersistenceManager()
    private let rabbitmqService = RabbitMQService()
    private let networkMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "NetworkMonitor")
    private var uploadQueue: [TrackPoint] = []
    private var isUploading = false
    private let settings = AppSettings.shared
    
    init() {
        loadUploadQueue()
        setupNetworkMonitoring()
    }
    
    private func setupNetworkMonitoring() {
        networkMonitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                let wasOffline = !(self?.isOnline ?? false)
                self?.isOnline = path.status == .satisfied
                
                // If we just came online and have queued points, upload them
                if wasOffline && (self?.isOnline ?? false) {
                    self?.processUploadQueue()
                }
            }
        }
        networkMonitor.start(queue: monitorQueue)
    }
    
    private func loadUploadQueue() {
        uploadQueue = persistenceManager.loadUploadQueue()
        queuedPointsCount = uploadQueue.count
    }
    
    private func saveUploadQueue() {
        persistenceManager.saveUploadQueue(uploadQueue)
        queuedPointsCount = uploadQueue.count
    }
    
    private func addToUploadQueue(_ point: TrackPoint) {
        uploadQueue.append(point)
        saveUploadQueue()
    }
    
    private func processUploadQueue() {
        guard !isUploading && !uploadQueue.isEmpty && isOnline else { return }
        
        isUploading = true
        
        Task {
            var pointsToRemove: [TrackPoint] = []
            
            for point in uploadQueue {
                do {
                    try await rabbitmqService.publishTrackPoint(point)
                    pointsToRemove.append(point)
                    print("📤 Uploaded queued point from \(point.timestamp)")
                } catch {
                    print("❌ Failed to upload queued point: \(error.localizedDescription)")
                    // Stop processing queue on first failure
                    break
                }
            }
            
            // Remove successfully uploaded points
            await MainActor.run {
                uploadQueue.removeAll { point in
                    pointsToRemove.contains { $0.id == point.id }
                }
                saveUploadQueue()
                isUploading = false
                
                // If there are still points and we're online, try again
                if !uploadQueue.isEmpty && isOnline {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        self.processUploadQueue()
                    }
                }
            }
        }
    }
    
    private func uploadPointImmediately(_ point: TrackPoint) {
        guard isOnline else {
            addToUploadQueue(point)
            print("🔴 Offline - queued point for later upload")
            return
        }
        
        Task {
            do {
                try await rabbitmqService.publishTrackPoint(point)
                print("✅ Real-time upload successful")
            } catch {
                print("❌ Upload failed, adding to queue: \(error.localizedDescription)")
                await MainActor.run {
                    addToUploadQueue(point)
                }
            }
        }
    }
    
    func startTracking(locationManager: LocationManager) {
        self.locationManager = locationManager
        isTracking = true
        currentTrack = []
        totalDistance = 0
        duration = 0
        startTime = Date()
        
        locationManager.startTracking()
        
        // Subscribe to location updates
        // dropFirst skips the replayed current value, which may be the pre-tracking
        // one-shot fix used to center the map rather than a fresh track point.
        locationManager.$lastLocation
            .dropFirst()
            .compactMap { $0 }
            .sink { [weak self] location in
                self?.addTrackPoint(location: location)
            }
            .store(in: &cancellables)
        
        // Start duration timer
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self, let startTime = self.startTime else { return }
            self.duration = Date().timeIntervalSince(startTime)
        }
    }
    
    func stopTracking() {
        isTracking = false
        locationManager?.stopTracking()
        timer?.invalidate()
        timer = nil
        cancellables.removeAll()
    }
    
    private func addTrackPoint(location: CLLocation) {
        guard isTracking,
              location.horizontalAccuracy >= 0,
              location.horizontalAccuracy <= 50 else { return }
        
        let activity = locationManager?.currentActivity ?? .unknown
        
        // Check if this activity type should be tracked based on settings
        guard settings.shouldTrackActivity(activity) else {
            print("⏭️ Skipping \(activity.rawValue) - disabled in settings")
            return
        }
        
        let lastKnownHeading = locationManager?.lastKnownHeading
        let point = TrackPoint(location: location, activity: activity, lastKnownHeading: lastKnownHeading)
        
        // Calculate distance from last point
        if let lastPoint = currentTrack.last {
            let lastLocation = CLLocation(
                latitude: lastPoint.latitude,
                longitude: lastPoint.longitude
            )
            let distance = location.distance(from: lastLocation)
            
            // Only add point if moved at least 5 meters
            if distance >= 5 {
                totalDistance += distance
                currentSpeed = location.speed >= 0 ? location.speed : 0
                currentTrack.append(point)
                
                // Upload point immediately (or queue if offline)
                uploadPointImmediately(point)
            }
        } else {
            currentTrack.append(point)
            
            // Upload first point
            uploadPointImmediately(point)
        }
    }
    
    /// Share current track as GPX file
    func shareCurrentTrackAsGPX() -> URL? {
        guard !currentTrack.isEmpty else {
            print("⚠️ No track points to share")
            return nil
        }
        
        // Generate track name
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short
        let trackName = "Track \(dateFormatter.string(from: startTime ?? Date()))"
        
        // Create GPX file
        return GPXGenerator.createGPXFile(from: currentTrack, trackName: trackName)
    }
    
    /// Clear current track after sharing/saving
    func clearCurrentTrack() {
        currentTrack = []
        totalDistance = 0
        duration = 0
        startTime = nil
        print("🗑️ Current track cleared")
    }
    
    func retryUploadQueue() {
        processUploadQueue()
    }
    
    deinit {
        networkMonitor.cancel()
    }
}
