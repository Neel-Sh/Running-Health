import SwiftUI
import MapKit
import CoreLocation

// MARK: - Route Heatmap View
struct RouteHeatmapView: View {
    let heatmapData: RouteHeatmapData
    @State private var region: MKCoordinateRegion
    @Environment(\.colorScheme) private var colorScheme
    
    init(heatmapData: RouteHeatmapData) {
        self.heatmapData = heatmapData
        
        let center = heatmapData.bounds.center
        let latSpan = (heatmapData.bounds.maxLat - heatmapData.bounds.minLat) * 1.2
        let lonSpan = (heatmapData.bounds.maxLon - heatmapData.bounds.minLon) * 1.2
        
        _region = State(initialValue: MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: max(latSpan, 0.01), longitudeDelta: max(lonSpan, 0.01))
        ))
    }
    
    var body: some View {
        ZStack {
            // Performance optimization: limit annotations and remove expensive blur
            let limitedCoordinates = Array(heatmapData.coordinates.prefix(100))
            
            Map(coordinateRegion: $region, annotationItems: limitedCoordinates) { point in
                MapAnnotation(coordinate: point.coordinate) {
                    Circle()
                        .fill(heatmapColor(for: point.intensity))
                        .frame(width: 6 + (point.intensity * 8), height: 6 + (point.intensity * 8))
                        .opacity(0.5 + point.intensity * 0.3)
                }
            }
            .mapStyle(.standard(elevation: .flat))
            .allowsHitTesting(false) // Disable interaction for performance
            
            // Overlay with legend
            VStack {
                Spacer()
                
                HStack {
                    // Legend
                    HStack(spacing: 8) {
                        ForEach(0..<5) { i in
                            Circle()
                                .fill(heatmapColor(for: Double(i) / 4.0))
                                .frame(width: 10, height: 10)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    
                    Spacer()
                    
                    // Stats
                    Text("\(heatmapData.totalRuns) runs")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                }
                .padding(12)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
    
    private func heatmapColor(for intensity: Double) -> Color {
        let colors: [Color] = [
            Color(hex: "3B82F6"), // Blue - low
            Color(hex: "10B981"), // Green
            Color(hex: "FBBF24"), // Yellow
            Color(hex: "F97316"), // Orange
            Color(hex: "EF4444")  // Red - high
        ]
        
        let index = min(Int(intensity * 4), 4)
        return colors[index]
    }
}

// MARK: - Running Segment Map View
struct SegmentMapView: View {
    let segment: RunningSegment
    @State private var region: MKCoordinateRegion
    @Environment(\.colorScheme) private var colorScheme
    
    private let accentColor = Color(hex: "10B981")
    
    init(segment: RunningSegment) {
        self.segment = segment
        
        let midLat = (segment.startLocation.latitude + segment.endLocation.latitude) / 2
        let midLon = (segment.startLocation.longitude + segment.endLocation.longitude) / 2
        let latSpan = abs(segment.startLocation.latitude - segment.endLocation.latitude) * 1.5
        let lonSpan = abs(segment.startLocation.longitude - segment.endLocation.longitude) * 1.5
        
        _region = State(initialValue: MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: midLat, longitude: midLon),
            span: MKCoordinateSpan(latitudeDelta: max(latSpan, 0.005), longitudeDelta: max(lonSpan, 0.005))
        ))
    }
    
    var body: some View {
        Map(coordinateRegion: $region, annotationItems: [
            SegmentMarker(id: "start", coordinate: segment.startLocation, type: .start),
            SegmentMarker(id: "end", coordinate: segment.endLocation, type: .end)
        ]) { marker in
            MapAnnotation(coordinate: marker.coordinate) {
                ZStack {
                    Circle()
                        .fill(marker.type == .start ? Color(hex: "10B981") : Color(hex: "EF4444"))
                        .frame(width: 24, height: 24)
                    
                    Image(systemName: marker.type == .start ? "flag.fill" : "flag.checkered")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                }
            }
        }
        .mapStyle(colorScheme == .dark ? .standard(elevation: .flat) : .standard)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct SegmentMarker: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let type: MarkerType
    
    enum MarkerType {
        case start, end
    }
}

// MARK: - Matched Run Comparison View
struct MatchedRunComparisonView: View {
    let comparison: MatchedRunComparison
    @Environment(\.colorScheme) private var colorScheme
    
    private let accentColor = Color(hex: "10B981")
    private let secondaryAccent = Color(hex: "3B82F6")
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundColor(secondaryAccent)
                
                Text("Matched Runs")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text("\(comparison.comparisonRuns.count) similar runs")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            
            // Improvement metrics
            VStack(spacing: 10) {
                ForEach(comparison.improvements) { improvement in
                    HStack {
                        Text(improvement.metric)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                        
                        Spacer()
                        
                        HStack(spacing: 4) {
                            Image(systemName: improvement.isPositive ? "arrow.up" : "arrow.down")
                                .font(.system(size: 10, weight: .bold))
                            
                            Text(String(format: "%.1f %@", abs(improvement.improvement), improvement.unit))
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundColor(improvement.isPositive ? accentColor : Color(hex: "EF4444"))
                    }
                }
            }
            
            // Route similarity
            if comparison.routeSimilarity > 0 {
                HStack {
                    Text("Route Match")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    
                    Spacer()
                    
                    Text("\(Int(comparison.routeSimilarity))%")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(secondaryAccent)
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
}

