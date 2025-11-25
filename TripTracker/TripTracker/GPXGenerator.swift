//
//  GPXGenerator.swift
//  TripTracker
//
//  Created by Keith Yoder on 24/11/25.
//


import Foundation
import CoreLocation

class GPXGenerator {
    
    /// Generate GPX XML string from a Track
    static func generateGPX(from track: Track, trackName: String? = nil) -> String {
        let dateFormatter = ISO8601DateFormatter()
        
        var gpx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="TripTracker" xmlns="http://www.topografix.com/GPX/1/1" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd">
        """
        
        // Metadata
        gpx += """
        
          <metadata>
            <name>\(trackName ?? track.name)</name>
            <time>\(dateFormatter.string(from: track.startTime))</time>
          </metadata>
        """
        
        // Track
        gpx += """
        
          <trk>
            <name>\(trackName ?? track.name)</name>
            <type>Track</type>
        """
        
        // Track segment
        gpx += """
        
            <trkseg>
        """
        
        // Track points
        for point in track.points {
            gpx += """
        
              <trkpt lat="\(point.latitude)" lon="\(point.longitude)">
                <ele>\(point.altitude)</ele>
                <time>\(dateFormatter.string(from: point.timestamp))</time>
        """
            
            // Add extensions for activity and accuracy
            gpx += """
        
                <extensions>
                  <activity>\(point.iosActivity)</activity>
                  <accuracy>\(point.accuracy)</accuracy>
        """
            
            if let heading = point.heading {
                gpx += """
        
                  <course>\(heading)</course>
        """
            }
            
            if point.speed > 0 {
                gpx += """
        
                  <speed>\(point.speed)</speed>
        """
            }
            
            gpx += """
        
                </extensions>
              </trkpt>
        """
        }
        
        // Close track segment and track
        gpx += """
        
            </trkseg>
          </trk>
        </gpx>
        """
        
        return gpx
    }
    
    /// Generate GPX file and return URL to temporary file
    static func createGPXFile(from track: Track, trackName: String? = nil) -> URL? {
        let gpxString = generateGPX(from: track, trackName: trackName)
        
        // Create filename with timestamp
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HHmmss"
        let dateString = dateFormatter.string(from: track.startTime)
        let fileName = "TripTracker_\(dateString).gpx"
        
        // Get temporary directory
        let tempDir = FileManager.default.temporaryDirectory
        let fileURL = tempDir.appendingPathComponent(fileName)
        
        do {
            try gpxString.write(to: fileURL, atomically: true, encoding: .utf8)
            print("✅ GPX file created: \(fileURL.path)")
            return fileURL
        } catch {
            print("❌ Failed to create GPX file: \(error.localizedDescription)")
            return nil
        }
    }
    
    /// Generate GPX from current tracking points (for sharing in-progress track)
    static func generateGPX(from points: [TrackPoint], trackName: String) -> String {
        guard !points.isEmpty else { return "" }
        
        let dateFormatter = ISO8601DateFormatter()
        
        var gpx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="TripTracker" xmlns="http://www.topografix.com/GPX/1/1" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd">
        """
        
        // Metadata
        gpx += """
        
          <metadata>
            <name>\(trackName)</name>
            <time>\(dateFormatter.string(from: points.first!.timestamp))</time>
          </metadata>
        """
        
        // Track
        gpx += """
        
          <trk>
            <name>\(trackName)</name>
            <type>Track</type>
        """
        
        // Track segment
        gpx += """
        
            <trkseg>
        """
        
        // Track points
        for point in points {
            gpx += """
        
              <trkpt lat="\(point.latitude)" lon="\(point.longitude)">
                <ele>\(point.altitude)</ele>
                <time>\(dateFormatter.string(from: point.timestamp))</time>
        """
            
            // Add extensions
            gpx += """
        
                <extensions>
                  <activity>\(point.iosActivity)</activity>
                  <accuracy>\(point.accuracy)</accuracy>
        """
            
            if let heading = point.heading {
                gpx += """
        
                  <course>\(heading)</course>
        """
            }
            
            if point.speed > 0 {
                gpx += """
        
                  <speed>\(point.speed)</speed>
        """
            }
            
            gpx += """
        
                </extensions>
              </trkpt>
        """
        }
        
        // Close track segment and track
        gpx += """
        
            </trkseg>
          </trk>
        </gpx>
        """
        
        return gpx
    }
    
    /// Create GPX file from current points
    static func createGPXFile(from points: [TrackPoint], trackName: String) -> URL? {
        let gpxString = generateGPX(from: points, trackName: trackName)
        
        // Create filename with timestamp
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HHmmss"
        let dateString = dateFormatter.string(from: Date())
        let fileName = "TripTracker_\(dateString).gpx"
        
        // Get temporary directory
        let tempDir = FileManager.default.temporaryDirectory
        let fileURL = tempDir.appendingPathComponent(fileName)
        
        do {
            try gpxString.write(to: fileURL, atomically: true, encoding: .utf8)
            print("✅ GPX file created: \(fileURL.path)")
            return fileURL
        } catch {
            print("❌ Failed to create GPX file: \(error.localizedDescription)")
            return nil
        }
    }
    
    /// Generate track statistics for GPX metadata
    static func generateTrackStats(from track: Track) -> String {
        let distanceKm = track.totalDistance / 1000.0
        let durationMinutes = Int(track.duration / 60)
        let avgSpeed = track.totalDistance / track.duration * 3.6 // km/h
        
        return """
        Distance: \(String(format: "%.2f", distanceKm)) km
        Duration: \(durationMinutes) minutes
        Average Speed: \(String(format: "%.1f", avgSpeed)) km/h
        Points: \(track.points.count)
        """
    }
}
