import SwiftUI
import MapKit

struct RouteMapView: View {
    @Environment(\.colorScheme) private var colorScheme
    let points: [RoutePoint]
    let strokeColor: Color
    
    @State private var position: MapCameraPosition
    
    // Cached valid points for performance
    private let cachedValidPoints: [RoutePoint]
    // Pre-computed coordinates to avoid repeated mapping
    private let cachedCoordinates: [CLLocationCoordinate2D]
    
    init(points: [RoutePoint], strokeColor: Color = Color(hex: "10B981")) {
        self.points = points
        self.strokeColor = strokeColor
        
        // Pre-compute valid points once
        let filtered = points.filter { point in
            let lat = point.latitude
            let lon = point.longitude
            guard lat != 0 || lon != 0 else { return false }
            guard lat >= -90 && lat <= 90 else { return false }
            guard lon >= -180 && lon <= 180 else { return false }
            return true
        }
        self.cachedValidPoints = filtered
        self.cachedCoordinates = filtered.map(\.coordinate)
        
        let region = RouteMapView.region(for: filtered) ?? MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194), // Default to SF
            span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
        )
        _position = State(initialValue: .region(region))
    }
    
    var body: some View {
        Group {
            if cachedValidPoints.count >= 2 {
                Map(position: $position) {
                    // Route polyline using pre-computed coordinates
                    MapPolyline(coordinates: cachedCoordinates)
                        .stroke(strokeColor, lineWidth: 4)
                    
                    // Start marker
                    if let start = cachedValidPoints.first?.coordinate {
                        Annotation("Start", coordinate: start) {
                            ZStack {
                                Circle()
                                    .fill(Color.green.opacity(0.3))
                                    .frame(width: 20, height: 20)
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 12, height: 12)
                                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            }
                        }
                    }
                    
                    // Finish marker
                    if let end = cachedValidPoints.last?.coordinate, cachedValidPoints.count > 1 {
                        Annotation("Finish", coordinate: end) {
                            ZStack {
                                Circle()
                                    .fill(Color.red.opacity(0.3))
                                    .frame(width: 20, height: 20)
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 12, height: 12)
                                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            }
                        }
                    }
                }
                // `realistic` uses more intensive rendering (Metal/3D) and can hurt scrolling performance.
                // Flat/standard is much smoother for embedded route previews.
                .mapStyle(.standard(elevation: .flat))
                .mapControls {
                    // Keep controls minimal for performance in embedded contexts.
                }
                .allowsHitTesting(false)
            } else {
                // Fallback when no valid route data
                ZStack {
                    Color(hex: "1A1A1A")
                    
                    VStack(spacing: 12) {
                        Image(systemName: "map.fill")
                            .font(.system(size: 32, weight: .light))
                            .foregroundColor(.white.opacity(0.3))
                        Text("Route not available")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.5))
                    }
                }
            }
        }
    }
    
    private static func region(for points: [RoutePoint]) -> MKCoordinateRegion? {
        guard points.count >= 2 else { return nil }
        
        let lats = points.map { $0.latitude }
        let lons = points.map { $0.longitude }
        
        guard let minLat = lats.min(),
              let maxLat = lats.max(),
              let minLon = lons.min(),
              let maxLon = lons.max() else { return nil }
        
        // Ensure we have valid coordinate ranges
        guard minLat >= -90, maxLat <= 90, minLon >= -180, maxLon <= 180 else { return nil }
        
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        
        // Calculate span with padding
        let latDelta = max(0.003, (maxLat - minLat) * 1.4)
        let lonDelta = max(0.003, (maxLon - minLon) * 1.4)
        
        let span = MKCoordinateSpan(
            latitudeDelta: min(latDelta, 1.0), // Cap at 1 degree
            longitudeDelta: min(lonDelta, 1.0)
        )
        
        return MKCoordinateRegion(center: center, span: span)
    }
}


