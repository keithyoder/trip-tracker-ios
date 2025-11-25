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
        
        // Create document with GPS data
        let document: [String: Any] = [
            "_id": mongoId,
            "timestamp": timestamp,
            "device": "ios",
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
        
        let messageData = try JSONSerialization.data(withJSONObject: message)
        
        guard let jsonString = String(data: messageData, encoding: .utf8) else {
            throw RabbitMQError.encodingFailed
        }
        
        print("📤 Publishing to RabbitMQ:")
        print("   Host: \(host):\(port)")
        print("   VHost: \(vhost)")
        print("   Queue: \(queueName)")
        print("   Collection: logs")
        print("   mongo_id: \(mongoId)")
        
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
        
        print("✅ Track point published successfully to RabbitMQ")
    }
}

enum RabbitMQError: LocalizedError {
    case invalidURL
    case encodingFailed
    case invalidResponse
    case serverError(statusCode: Int, message: String)
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid RabbitMQ URL"
        case .encodingFailed:
            return "Failed to encode track data"
        case .invalidResponse:
            return "Invalid response from RabbitMQ server"
        case .serverError(let statusCode, let message):
            return "RabbitMQ server error (\(statusCode)): \(message)"
        }
    }
}
