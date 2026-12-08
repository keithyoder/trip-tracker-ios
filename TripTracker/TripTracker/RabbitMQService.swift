import Foundation

class RabbitMQService {
    // RabbitMQ Configuration
    private let host: String
    private let port: Int
    private let username: String
    private let password: String
    private let vhost: String
    private let queueName: String
    
    init(
        host: String = Config.RabbitMQ.host,
        port: Int = Config.RabbitMQ.port,
        username: String = Config.RabbitMQ.username,
        password: String = Config.RabbitMQ.password,
        vhost: String = Config.RabbitMQ.vhost,
        queueName: String = Config.RabbitMQ.queueName
    ) {
        self.host = host
        self.port = port
        self.username = username
        self.password = password
        self.vhost = vhost
        self.queueName = queueName
    }
    
    func publishTrackPoint(_ point: TrackPoint) async throws {
        // Create timestamp string
        let timestamp = ISO8601DateFormatter().string(from: Date())
        
        // Create mongo_id from timestamp with ios_ prefix
        // Format: ios_2025-11-23T19:30:45Z
        let mongoId = "ios_\(timestamp)"
        
        // The server treats any device other than "pi" as a phone, so each phone sends its Name.
        // GPS must never wait for a Name: fall back to "ios" until one is set.
        let name = AppSettings.shared.deviceName
        let device = name.isEmpty ? "ios" : name
        
        // Create document with GPS data
        let document: [String: Any] = [
            "_id": mongoId,
            "timestamp": timestamp,
            "device": device,
            "gps_latitude": point.latitude,
            "gps_longitude": point.longitude,
            "gps_altitude": point.altitude,
            "gps_speed": point.speed,
            "gps_heading": point.heading as Any,
            "gps_timestamp": ISO8601DateFormatter().string(from: point.timestamp),
            "gps_accuracy": point.accuracy,
            "ios_activity": point.iosActivity
        ]
        
        // Create message with collection wrapper as expected by Ruby consumer
        let message: [String: Any] = [
            "collection": "logs",
            "document": document
        ]
        
        print("📤 Publishing to RabbitMQ:")
        print("   Collection: logs")
        print("   mongo_id: \(mongoId)")
        print("   device: \(device)")
        try await send(message)
        print("✅ Track point published successfully to RabbitMQ")
    }

    func publishStepSample(_ sample: StepSample) async throws {
        // Never fall back to a default: the sample must already carry its name and id.
        guard let deviceName = sample.deviceName, let id = sample.id else {
            throw RabbitMQError.missingDeviceName
        }
        let iso = ISO8601DateFormatter()
        var document: [String: Any] = [
            "_id": id,
            "timestamp": iso.string(from: sample.end),
            "device": deviceName,
            "start": iso.string(from: sample.start),
            "end": iso.string(from: sample.end),
            "steps": sample.steps
        ]
        if let distance = sample.distance {
            document["distance"] = distance
        }
        let message: [String: Any] = [
            "collection": "steps",
            "document": document
        ]
        print("📤 Publishing steps to RabbitMQ: \(sample.steps) steps, \(id) (device: \(deviceName))")
        try await send(message)
        print("✅ Step sample published successfully to RabbitMQ")
    }

    private func send(_ message: [String: Any]) async throws {
        let messageData = try JSONSerialization.data(withJSONObject: message)
        
        guard let jsonString = String(data: messageData, encoding: .utf8) else {
            throw RabbitMQError.encodingFailed
        }
        
        // Create the message payload for RabbitMQ HTTP API
        let payload: [String: Any] = [
            "properties": [:],
            "routing_key": queueName,
            "payload": jsonString,
            "payload_encoding": "string"
        ]
        
        let payloadData = try JSONSerialization.data(withJSONObject: payload)
        
        // Properly encode vhost for URL
        let encodedVhost: String
        if vhost == "/" {
            encodedVhost = "%2F"
        } else {
            encodedVhost = vhost.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? vhost
        }
        
        // Build the URL for RabbitMQ Management HTTP API
        let urlString = "http://\(host):\(port)/api/exchanges/\(encodedVhost)/amq.default/publish"
        
        print("   Host: \(host):\(port)")
        print("   VHost: \(vhost)")
        print("   Queue: \(queueName)")
        print("   URL: \(urlString)")
        
        guard let url = URL(string: urlString) else {
            throw RabbitMQError.invalidURL
        }
        
        // Create request
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        // Add basic authentication
        let credentials = "\(username):\(password)"
        if let credentialsData = credentials.data(using: .utf8) {
            let base64Credentials = credentialsData.base64EncodedString()
            request.setValue("Basic \(base64Credentials)", forHTTPHeaderField: "Authorization")
        }
        
        request.httpBody = payloadData
        
        // Send request
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw RabbitMQError.invalidResponse
        }
        
        print("   Response: \(httpResponse.statusCode)")
        
        if let responseString = String(data: data, encoding: .utf8) {
            print("   Body: \(responseString)")
        }
        
        guard (200...299).contains(httpResponse.statusCode) else {
            let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw RabbitMQError.serverError(statusCode: httpResponse.statusCode, message: errorMessage)
        }
    }
}

enum RabbitMQError: LocalizedError {
    case invalidURL
    case encodingFailed
    case invalidResponse
    case missingDeviceName
    case serverError(statusCode: Int, message: String)
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid RabbitMQ URL"
        case .encodingFailed:
            return "Failed to encode track data"
        case .invalidResponse:
            return "Invalid response from RabbitMQ server"
        case .missingDeviceName:
            return "No device name set - step sample not sent"
        case .serverError(let statusCode, let message):
            return "RabbitMQ server error (\(statusCode)): \(message)"
        }
    }
}
