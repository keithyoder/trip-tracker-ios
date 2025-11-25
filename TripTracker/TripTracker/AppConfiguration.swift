import Foundation
import CoreLocation
import MapKit

struct AppConfiguration {
    // MARK: - RabbitMQ Configuration
    
    struct RabbitMQ {
        // Server settings
        static let host = "localhost"  // Change to your RabbitMQ server
        static let managementPort = 15672
        static let amqpPort = 5672
        
        // Credentials
        static let username = "guest"  // Change for production
        static let password = "guest"  // Change for production
        
        // Virtual host and queue
        static let vhost = "/"
        static let queueName = "gps_tracks"
        static let exchangeName = "amq.default"
        
        // Connection settings
        static let connectionTimeout: TimeInterval = 30
        static let enableSSL = false  // Set to true for production
        
        // Retry settings
        static let maxRetries = 3
        static let retryDelay: TimeInterval = 5
    }
    
    // MARK: - Location Configuration
    
    struct Location {
        // Accuracy settings
        static let desiredAccuracy = kCLLocationAccuracyBest
        static let minimumDistance: CLLocationDistance = 5  // meters
        static let maximumAccuracy: CLLocationAccuracy = 50  // meters
        
        // Update frequency
        static let minimumUpdateInterval: TimeInterval = 1.0  // seconds
        
        // Background settings
        static let allowsBackgroundUpdates = true
        static let pausesLocationUpdatesAutomatically = false
        static let showsBackgroundLocationIndicator = true
    }
    
    // MARK: - Activity Detection Configuration
    
    struct Activity {
        static let enableActivityDetection = true
        static let activityUpdateInterval: TimeInterval = 10.0
    }
    
    // MARK: - Storage Configuration
    
    struct Storage {
        static let maximumStoredTracks = 100
        static let autoDeleteOldTracks = false
        static let trackRetentionDays = 30
    }
    
    // MARK: - Upload Configuration
    
    struct Upload {
        static let autoUploadOnWiFi = false
        static let batchSize = 10
        static let uploadTimeout: TimeInterval = 60
    }
    
    // MARK: - UI Configuration
    
    struct UI {
        static let defaultMapType = MKMapType.standard
        static let trackLineColor = UIColor.systemBlue
        static let trackLineWidth: CGFloat = 4
        static let defaultMapSpan = 0.01  // degrees
    }
    
    // MARK: - Debug Configuration
    
    struct Debug {
        static let enableLogging = true
        static let logLocationUpdates = false
        static let logRabbitMQMessages = true
    }
}

// MARK: - Environment-specific configurations

extension AppConfiguration {
    enum Environment {
        case development
        case staging
        case production
        
        static var current: Environment {
            #if DEBUG
            return .development
            #else
            return .production
            #endif
        }
    }
    
    static func configure(for environment: Environment) {
        switch environment {
        case .development:
            configureDevelopment()
        case .staging:
            configureStaging()
        case .production:
            configureProduction()
        }
    }
    
    private static func configureDevelopment() {
        // Development uses localhost
        print("🛠 Running in DEVELOPMENT mode")
    }
    
    private static func configureStaging() {
        // Staging configuration
        print("🧪 Running in STAGING mode")
    }
    
    private static func configureProduction() {
        // Production configuration
        print("🚀 Running in PRODUCTION mode")
    }
}
