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

    // Points waiting for an in-order direct publish while online (in memory only)
    private var directQueue: [TrackPoint] = []
    private var isPublishingDirect = false

    // Pre-roll: fixes held back while movement is not confirmed (in memory only)
    private struct BufferedFix {
        let location: CLLocation
        let heading: Double?
    }
    private var preRollBuffer: [BufferedFix] = []
    private let preRollWindow: TimeInterval = 60
    private let preRollCap = 100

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

    /// Publish in timestamp order. While online with nothing queued, points go through an
    /// in-memory FIFO; otherwise they join the persisted queue, which drains in order.
    private func uploadPointImmediately(_ point: TrackPoint) {
        if !directQueue.isEmpty {
            // A direct publish is in flight; stay behind it to keep order
            directQueue.append(point)
        } else if isOnline && uploadQueue.isEmpty && !isUploading {
            directQueue.append(point)
            drainDirectQueue()
        } else {
            addToUploadQueue(point)
            if isOnline {
                processUploadQueue()
            } else {
                print("🔴 Offline - queued point for later upload")
            }
        }
    }

    private func drainDirectQueue() {
        guard !isPublishingDirect else { return }
        isPublishingDirect = true

        Task {
            while let point = await MainActor.run(body: { self.directQueue.first }) {
                do {
                    try await rabbitmqService.publishTrackPoint(point)
                    await MainActor.run { _ = self.directQueue.removeFirst() }
                    print("✅ Real-time upload successful")
                } catch {
                    print("❌ Upload failed, adding to queue: \(error.localizedDescription)")
                    await MainActor.run {
                        // Keep order: everything still waiting moves to the persisted queue
                        self.uploadQueue.append(contentsOf: self.directQueue)
                        self.directQueue.removeAll()
                        self.saveUploadQueue()
                    }
                    break
                }
            }
            await MainActor.run { self.isPublishingDirect = false }
        }
    }

    func startTracking(locationManager: LocationManager) {
        self.locationManager = locationManager
        isTracking = true
        preRollBuffer.removeAll()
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
        preRollBuffer.removeAll()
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
        let heading = locationManager?.lastKnownHeading

        // Activity not tracked (e.g. stationary): movement is not confirmed. Hold the fix in the
        // pre-roll buffer instead of discarding it. If it was drift, it ages out and is never sent.
        guard settings.shouldTrackActivity(activity) else {
            bufferPreRoll(location, heading: heading)
            print("⏭️ Holding \(activity.rawValue) fix in pre-roll (\(preRollBuffer.count) buffered)")
            return
        }

        // Movement confirmed by a moving activity: publish the buffered fixes first, oldest to newest,
        // labelled with the confirmed activity. For any other tracked activity (e.g. unknown) the
        // buffer is stale relative to this live fix, so drop it to keep timestamps in order.
        var points: [TrackPoint] = []
        if isMovingActivity(activity) {
            points = preRollBuffer.map {
                TrackPoint(location: $0.location, activity: activity, lastKnownHeading: $0.heading)
            }
            if !points.isEmpty {
                print("🎬 Movement confirmed (\(activity.rawValue)) - releasing \(points.count) pre-roll fixes")
            }
        }
        preRollBuffer.removeAll()
        points.append(TrackPoint(location: location, activity: activity, lastKnownHeading: heading))

        for point in points {
            acceptPoint(point)
        }
    }

    /// Keep only the last `preRollWindow` seconds, at most `preRollCap` fixes, oldest dropped first.
    private func bufferPreRoll(_ location: CLLocation, heading: Double?) {
        preRollBuffer.append(BufferedFix(location: location, heading: heading))
        let cutoff = location.timestamp.addingTimeInterval(-preRollWindow)
        preRollBuffer.removeAll { $0.location.timestamp < cutoff }
        if preRollBuffer.count > preRollCap {
            preRollBuffer.removeFirst(preRollBuffer.count - preRollCap)
        }
    }

    private func isMovingActivity(_ activity: ActivityType) -> Bool {
        switch activity {
        case .walking, .running, .cycling, .automotive: return true
        case .stationary, .unknown: return false
        }
    }

    /// Existing rules: first point always; later points only if at least 5 m from the previous one.
    private func acceptPoint(_ point: TrackPoint) {
        if let lastPoint = currentTrack.last {
            let distance = CLLocation(latitude: point.latitude, longitude: point.longitude)
                .distance(from: CLLocation(latitude: lastPoint.latitude, longitude: lastPoint.longitude))
            guard distance >= 5 else { return }
            totalDistance += distance
        }
        currentSpeed = point.speed
        currentTrack.append(point)
        uploadPointImmediately(point)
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
