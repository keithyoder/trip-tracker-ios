import Foundation
import CoreMotion
import Combine
import HealthKit
import UIKit

/// One interval of pedometer data, uploaded as a `steps` document.
struct StepSample: Codable {
    let start: Date
    let end: Date
    let steps: Int
    let distance: Double?
    /// Stamped once, when the sample is first about to be sent, then reused for every retry.
    /// Samples queued before a name existed (or by older app versions) have deviceName == nil.
    var deviceName: String?
    /// `ios_<name>_steps_<ISO8601 start>`. Built together with `deviceName`, never rebuilt.
    var id: String?

    mutating func stamp(with name: String) {
        deviceName = name
        id = "ios_\(name)_steps_\(ISO8601DateFormatter().string(from: start))"
    }
}

/// Polls CMPedometer every 60 s and uploads the steps since the last recorded interval.
/// Runs independently of GPS tracking; start it once at app launch.
class StepService: ObservableObject {
    @Published var lastSampleSteps = 0
    @Published var queuedSamplesCount = 0

    static let shared = StepService()

    private let pedometer = CMPedometer()
    private let healthStore = HKHealthStore()
    private var observerQuery: HKObserverQuery?
    private let persistenceManager = PersistenceManager()
    private let rabbitmqService = RabbitMQService()
    private let pollInterval: TimeInterval = 60
    /// CoreMotion only keeps about 7 days of pedometer history.
    private let maxHistory: TimeInterval = 7 * 24 * 60 * 60

    private let settings = AppSettings.shared
    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?
    private var queue: [StepSample] = []
    private var isPolling = false

    init() {
        queue = persistenceManager.loadStepQueue()
        queuedSamplesCount = queue.count
    }

    func start() {
        guard timer == nil else { return }
        guard CMPedometer.isStepCountingAvailable() else {
            print("⚠️ Step counting not available on this device")
            return
        }
        // First interval begins now if we have never recorded one.
        if persistenceManager.loadStepLastEnd() == nil {
            persistenceManager.saveStepLastEnd(Date())
        }
        timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.poll() }
        }
        // Flush held samples as soon as a name is saved
        settings.$deviceName
            .dropFirst()
            .filter { !$0.isEmpty }
            .sink { [weak self] _ in
                Task { @MainActor in await self?.poll() }
            }
            .store(in: &cancellables)
        // Wake-up when moving a few hundred metres with tracking off (see LocationManager)
        NotificationCenter.default.publisher(for: .locationWake)
            .throttle(for: .seconds(30), scheduler: DispatchQueue.main, latest: false)
            .sink { [weak self] _ in
                Task { @MainActor in await self?.pollInBackground() }
            }
            .store(in: &cancellables)
        setUpHealthKitWakeups()
        Task { @MainActor in await poll() }
        print("👣 Step polling started (every \(Int(pollInterval))s)")
    }

    /// HealthKit is used only as a wake-up signal: when iOS reports new step data (at best hourly),
    /// it relaunches the app and we poll CMPedometer as usual. Steps still come from one source.
    private func setUpHealthKitWakeups() {
        guard HKHealthStore.isHealthDataAvailable(),
              let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) else {
            print("⚠️ HealthKit not available - no step wake-ups")
            return
        }
        healthStore.requestAuthorization(toShare: [], read: [stepType]) { [weak self] success, error in
            guard let self = self else { return }
            if let error = error {
                print("❌ HealthKit authorization failed: \(error.localizedDescription)")
                return
            }
            print("🩺 HealthKit authorization request finished (success: \(success))")
            self.healthStore.enableBackgroundDelivery(for: stepType, frequency: .hourly) { ok, error in
                if let error = error {
                    print("❌ Could not enable HealthKit background delivery: \(error.localizedDescription)")
                } else {
                    print("🩺 HealthKit background delivery enabled: \(ok)")
                }
            }
            let query = HKObserverQuery(sampleType: stepType, predicate: nil) { [weak self] _, completion, error in
                if let error = error {
                    print("❌ HealthKit observer error: \(error.localizedDescription)")
                    completion()
                    return
                }
                print("🩺 HealthKit reported new step data")
                Task { @MainActor in
                    await self?.pollInBackground()
                    completion()
                }
            }
            self.healthStore.execute(query)
            self.observerQuery = query
        }
    }

    /// Poll while holding a background task so the upload can finish after a short wake-up.
    @MainActor
    func pollInBackground() async {
        var taskID = UIBackgroundTaskIdentifier.invalid
        taskID = UIApplication.shared.beginBackgroundTask(withName: "step-poll") {
            UIApplication.shared.endBackgroundTask(taskID)
            taskID = .invalid
        }
        await poll()
        if taskID != .invalid {
            UIApplication.shared.endBackgroundTask(taskID)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Query steps since the last recorded interval, queue them, then drain the queue.
    @MainActor
    func poll() async {
        guard !isPolling else { return }
        isPolling = true
        defer { isPolling = false }

        switch CMPedometer.authorizationStatus() {
        case .denied, .restricted:
            print("⚠️ Motion & Fitness access denied - skipping step poll")
            return
        default:
            break
        }

        let now = Date()
        let earliest = now.addingTimeInterval(-maxHistory)
        let start = max(persistenceManager.loadStepLastEnd() ?? now, earliest)

        if now.timeIntervalSince(start) >= 1 {
            do {
                let data = try await queryPedometer(from: start, to: now)
                let steps = data.numberOfSteps.intValue
                lastSampleSteps = steps
                if steps > 0 {
                    let sample = StepSample(
                        start: start,
                        end: now,
                        steps: steps,
                        distance: data.distance?.doubleValue
                    )
                    queue.append(sample)
                    persistenceManager.saveStepQueue(queue)
                    queuedSamplesCount = queue.count
                    print("👣 \(steps) steps since \(start)")
                }
                // Advance only after the sample is persisted (or there was nothing to record).
                persistenceManager.saveStepLastEnd(now)
            } catch {
                // Keep lastEnd so the next poll covers the longer span.
                print("❌ Pedometer query failed: \(error.localizedDescription)")
            }
        }

        await drainQueue()
    }

    @MainActor
    private func drainQueue() async {
        // No name, no upload: hold everything locally.
        guard !settings.deviceName.isEmpty else {
            if !queue.isEmpty { print("⏸️ No name set - holding \(queue.count) step samples") }
            return
        }
        while let sample = queue.first {
            // Stamp the head sample once and persist it before the first attempt,
            // so its _id is identical on every retry (including after a relaunch).
            if sample.deviceName == nil || sample.id == nil {
                queue[0].stamp(with: settings.deviceName)
                persistenceManager.saveStepQueue(queue)
            }
            do {
                try await rabbitmqService.publishStepSample(queue[0])
                queue.removeFirst()
                persistenceManager.saveStepQueue(queue)
                queuedSamplesCount = queue.count
            } catch {
                print("❌ Step upload failed, \(queue.count) queued: \(error.localizedDescription)")
                return  // stop at first failure, retry next poll
            }
        }
    }

    private func queryPedometer(from: Date, to: Date) async throws -> CMPedometerData {
        try await withCheckedThrowingContinuation { continuation in
            pedometer.queryPedometerData(from: from, to: to) { data, error in
                if let data = data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? RabbitMQError.invalidResponse)
                }
            }
        }
    }

    deinit {
        timer?.invalidate()
    }
}
