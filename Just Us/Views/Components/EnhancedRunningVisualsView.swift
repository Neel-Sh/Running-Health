import SwiftUI
import MapKit
import Charts

// MARK: - Pace-Colored Route Map
/// Colors the route polyline by pace - green for easy, yellow for moderate, red for fast
struct PaceColoredRouteMap: View {
    let points: [RoutePoint]
    let splits: [RunSplit]
    @State private var position: MapCameraPosition
    @Environment(\.colorScheme) private var colorScheme
    
    // Cached computed values for performance
    private let cachedValidPoints: [RoutePoint]
    private let cachedPaceSegments: [PaceSegment]
    private let cachedSplitMarkers: [SplitMarker]
    
    init(points: [RoutePoint], splits: [RunSplit]) {
        self.points = points
        self.splits = splits
        
        // Pre-compute valid points once
        let filtered = points.filter { p in
            p.latitude != 0 && p.longitude != 0 &&
            p.latitude >= -90 && p.latitude <= 90 &&
            p.longitude >= -180 && p.longitude <= 180
        }
        self.cachedValidPoints = filtered
        
        // Pre-compute pace segments once
        self.cachedPaceSegments = Self.computePaceSegments(validPoints: filtered, splits: splits)
        
        // Pre-compute split markers once
        self.cachedSplitMarkers = Self.computeSplitMarkers(validPoints: filtered, splits: splits)
        
        if let region = Self.calculateRegion(for: filtered) {
            _position = State(initialValue: .region(region))
        } else {
            _position = State(initialValue: .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194),
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
            )))
        }
    }
    
    var body: some View {
        ZStack {
            if cachedValidPoints.count >= 2 {
                Map(position: $position) {
                    // Draw pace-colored segments
                    ForEach(cachedPaceSegments, id: \.id) { segment in
                        MapPolyline(coordinates: segment.coordinates)
                            .stroke(segment.color, lineWidth: 5)
                    }
                    
                    // Start marker
                    if let start = cachedValidPoints.first?.coordinate {
                        Annotation("", coordinate: start) {
                            startMarker
                        }
                    }
                    
                    // Finish marker
                    if let end = cachedValidPoints.last?.coordinate, cachedValidPoints.count > 1 {
                        Annotation("", coordinate: end) {
                            finishMarker
                        }
                    }
                    
                    // Split markers
                    ForEach(cachedSplitMarkers, id: \.km) { marker in
                        Annotation("", coordinate: marker.coordinate) {
                            splitMarkerView(km: marker.km)
                        }
                    }
                }
                .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
                
                // Legend overlay
                VStack {
                    Spacer()
                    paceLegend
                }
                .padding()
            } else {
                noRouteView
            }
        }
    }
    
    // MARK: - Static computation methods for caching
    private static func computePaceSegments(validPoints: [RoutePoint], splits: [RunSplit]) -> [PaceSegment] {
        guard !splits.isEmpty, validPoints.count >= 2 else {
            return [PaceSegment(id: 0, coordinates: validPoints.map(\.coordinate), color: Color(hex: "10B981"))]
        }
        
        var segments: [PaceSegment] = []
        let pointsPerSplit = validPoints.count / max(splits.count, 1)
        
        for (index, split) in splits.enumerated() {
            let startIdx = index * pointsPerSplit
            let endIdx = min((index + 1) * pointsPerSplit + 1, validPoints.count)
            
            guard startIdx < endIdx else { continue }
            
            let segmentPoints = Array(validPoints[startIdx..<endIdx])
            let color = paceColorStatic(for: split.pace)
            
            segments.append(PaceSegment(
                id: index,
                coordinates: segmentPoints.map(\.coordinate),
                color: color
            ))
        }
        
        return segments
    }
    
    private static func paceColorStatic(for pace: Double) -> Color {
        // pace is in seconds per km
        switch pace {
        case ..<300: return Color(hex: "EF4444") // Fast (< 5:00/km)
        case 300..<360: return Color(hex: "F97316") // Moderate-Fast
        case 360..<420: return Color(hex: "FBBF24") // Moderate
        case 420..<480: return Color(hex: "34D399") // Easy-Moderate
        default: return Color(hex: "10B981") // Easy (> 8:00/km)
        }
    }
    
    private func paceColor(for pace: Double) -> Color {
        Self.paceColorStatic(for: pace)
    }
    
    // MARK: - Split Markers
    private static func computeSplitMarkers(validPoints: [RoutePoint], splits: [RunSplit]) -> [SplitMarker] {
        guard !splits.isEmpty, validPoints.count >= 2 else { return [] }
        
        var markers: [SplitMarker] = []
        let pointsPerSplit = validPoints.count / max(splits.count, 1)
        
        for (index, split) in splits.enumerated() {
            let pointIdx = min((index + 1) * pointsPerSplit - 1, validPoints.count - 1)
            if pointIdx > 0 && pointIdx < validPoints.count - 1 {
                markers.append(SplitMarker(
                    km: split.kilometer,
                    coordinate: validPoints[pointIdx].coordinate
                ))
            }
        }
        
        return markers
    }
    
    private func splitMarkerView(km: Int) -> some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: 22, height: 22)
                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            
            Text("\(km)")
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(Color(hex: "1A1A1A"))
        }
    }
    
    private var startMarker: some View {
        ZStack {
            Circle()
                .fill(Color(hex: "10B981").opacity(0.3))
                .frame(width: 28, height: 28)
            Circle()
                .fill(Color(hex: "10B981"))
                .frame(width: 16, height: 16)
                .overlay(Circle().stroke(Color.white, lineWidth: 2))
            Image(systemName: "play.fill")
                .font(.system(size: 6, weight: .bold))
                .foregroundColor(.white)
        }
    }
    
    private var finishMarker: some View {
        ZStack {
            Circle()
                .fill(Color(hex: "EF4444").opacity(0.3))
                .frame(width: 28, height: 28)
            Circle()
                .fill(Color(hex: "EF4444"))
                .frame(width: 16, height: 16)
                .overlay(Circle().stroke(Color.white, lineWidth: 2))
            Image(systemName: "flag.fill")
                .font(.system(size: 6, weight: .bold))
                .foregroundColor(.white)
        }
    }
    
    private var paceLegend: some View {
        HStack(spacing: 8) {
            ForEach(paceLegendItems, id: \.label) { item in
                HStack(spacing: 4) {
                    Circle()
                        .fill(item.color)
                        .frame(width: 8, height: 8)
                    Text(item.label)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.white)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
    }
    
    private var paceLegendItems: [(label: String, color: Color)] {
        [
            ("Fast", Color(hex: "EF4444")),
            ("Mod", Color(hex: "FBBF24")),
            ("Easy", Color(hex: "10B981"))
        ]
    }
    
    private var noRouteView: some View {
        ZStack {
            Color(hex: colorScheme == .dark ? "1A1A1A" : "F5F5F5")
            VStack(spacing: 12) {
                Image(systemName: "map.fill")
                    .font(.system(size: 32, weight: .light))
                    .foregroundColor(.secondary.opacity(0.5))
                Text("Route not available")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
    }
    
    private static func calculateRegion(for points: [RoutePoint]) -> MKCoordinateRegion? {
        guard points.count >= 2 else { return nil }
        
        let lats = points.map { $0.latitude }
        let lons = points.map { $0.longitude }
        
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return nil }
        
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.005, (maxLat - minLat) * 1.4),
            longitudeDelta: max(0.005, (maxLon - minLon) * 1.4)
        )
        
        return MKCoordinateRegion(center: center, span: span)
    }
}

struct PaceSegment {
    let id: Int
    let coordinates: [CLLocationCoordinate2D]
    let color: Color
}

struct SplitMarker {
    let km: Int
    let coordinate: CLLocationCoordinate2D
}

// MARK: - Elevation Profile Chart
struct ElevationProfileChart: View {
    let points: [RoutePoint]
    let elevationGain: Double
    let elevationLoss: Double
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedDistance: Double? = nil

    // Cached + downsampled series so opening Splits doesn't block the main thread.
    private let cachedElevationData: [ElevationDataPoint]
    private let cachedMinElevation: Double
    private let cachedMaxElevation: Double
    
    init(points: [RoutePoint], elevationGain: Double, elevationLoss: Double) {
        self.points = points
        self.elevationGain = elevationGain
        self.elevationLoss = elevationLoss
        
        // Downsample aggressively; Charts with thousands of marks is very slow.
        // 250 gives a smooth profile while keeping first paint fast.
        let maxSamples = 250
        let source = points
        let stride = max(1, source.count / maxSamples)
        
        var sampled: [RoutePoint] = []
        sampled.reserveCapacity(min(source.count, maxSamples + 1))
        if !source.isEmpty {
            var lastSampledIndex: Int = 0
            for i in Swift.stride(from: 0, to: source.count, by: stride) {
                sampled.append(source[i])
                lastSampledIndex = i
            }
            // Always include last point for full distance coverage.
            if lastSampledIndex != source.count - 1, let last = source.last {
                sampled.append(last)
            }
        }
        
        var data: [ElevationDataPoint] = []
        data.reserveCapacity(sampled.count)
        
        var cumulativeDistance: Double = 0
        for (index, point) in sampled.enumerated() {
            if index > 0 {
                let prev = sampled[index - 1]
                let distance = Self.haversineDistanceStatic(
                    lat1: prev.latitude, lon1: prev.longitude,
                    lat2: point.latitude, lon2: point.longitude
                )
                cumulativeDistance += distance
            }
            
            data.append(ElevationDataPoint(
                distance: cumulativeDistance,
                elevation: point.altitudeMeters ?? 0
            ))
        }
        
        self.cachedElevationData = data
        self.cachedMinElevation = data.map(\.elevation).min() ?? 0
        self.cachedMaxElevation = data.map(\.elevation).max() ?? 100
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                Image(systemName: "mountain.2.fill")
                    .foregroundColor(Color(hex: "8B5CF6"))

                Text("Elevation Profile")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                Spacer()
            }
            .animation(.easeInOut(duration: 0.15), value: selectedDistance)

            HStack {
                Spacer()
                
                if let dist = selectedDistance,
                   let closest = cachedElevationData.min(by: { abs($0.distance - dist) < abs($1.distance - dist) }) {
                    Text("\(Int(closest.elevation))m @ \(String(format: "%.1f", closest.distance))km")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(Color(hex: "8B5CF6"))
                        .transition(.opacity)
                } else {
                    HStack(spacing: 12) {
                        elevationStat(label: "Gain", value: "+\(Int(elevationGain))m", color: Color(hex: "10B981"))
                        elevationStat(label: "Loss", value: "-\(Int(elevationLoss))m", color: Color(hex: "EF4444"))
                    }
                }
            }
            
            // Chart
            if #available(iOS 16.0, *) {
                Chart {
                    ForEach(cachedElevationData, id: \.distance) { point in
                        AreaMark(
                            x: .value("Distance", point.distance),
                            yStart: .value("Min", cachedMinElevation - 10),
                            yEnd: .value("Elevation", point.elevation)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(hex: "8B5CF6").opacity(0.6), Color(hex: "8B5CF6").opacity(0.1)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        
                        LineMark(
                            x: .value("Distance", point.distance),
                            y: .value("Elevation", point.elevation)
                        )
                        .foregroundStyle(Color(hex: "8B5CF6"))
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    }

                    if let dist = selectedDistance,
                       let closest = cachedElevationData.min(by: { abs($0.distance - dist) < abs($1.distance - dist) }) {
                        RuleMark(x: .value("Selected", closest.distance))
                            .foregroundStyle(Color(hex: "8B5CF6").opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .annotation(position: .top, spacing: 4) {
                                Text("\(Int(closest.elevation))m")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundColor(Color(hex: "8B5CF6"))
                            }

                        PointMark(
                            x: .value("Distance", closest.distance),
                            y: .value("Elevation", closest.elevation)
                        )
                        .foregroundStyle(Color(hex: "8B5CF6"))
                        .symbolSize(50)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(Color.clear).contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        let x = value.location.x - geo[proxy.plotAreaFrame].origin.x
                                        if let dist: Double = proxy.value(atX: x) {
                                            selectedDistance = dist
                                        }
                                    }
                                    .onEnded { _ in
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                            withAnimation { selectedDistance = nil }
                                        }
                                    }
                            )
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) { value in
                        AxisValueLabel {
                            if let km = value.as(Double.self) {
                                Text(String(format: "%.1f km", km))
                                    .font(.system(size: 9))
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisValueLabel {
                            if let m = value.as(Double.self) {
                                Text("\(Int(m))m")
                                    .font(.system(size: 9))
                            }
                        }
                    }
                }
                .chartYScale(domain: (cachedMinElevation - 10)...(cachedMaxElevation + 10))
                .frame(height: 150)
            }
            
            // Grade indicators
            gradeIndicators
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func elevationStat(label: String, value: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(color)
        }
    }
    
    private var gradeIndicators: some View {
        let grades = calculateGradeSegments()
        
        return HStack(spacing: 6) {
            ForEach(grades.prefix(4), id: \.label) { grade in
                HStack(spacing: 4) {
                    Circle()
                        .fill(grade.color)
                        .frame(width: 6, height: 6)
                    Text(grade.label)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
        }
    }
    
    private func calculateGradeSegments() -> [(label: String, color: Color)] {
        // Simplified grade distribution
        [
            ("Flat", Color(hex: "10B981")),
            ("Uphill", Color(hex: "F59E0B")),
            ("Downhill", Color(hex: "3B82F6")),
            ("Steep", Color(hex: "EF4444"))
        ]
    }
    
    private static func haversineDistanceStatic(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let R = 6371.0 // Earth's radius in km
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat/2) * sin(dLat/2) +
                cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) *
                sin(dLon/2) * sin(dLon/2)
        let c = 2 * atan2(sqrt(a), sqrt(1-a))
        return R * c
    }
}

struct ElevationDataPoint {
    let distance: Double // km
    let elevation: Double // meters
}

// MARK: - Split Comparison Chart
struct SplitComparisonChart: View {
    let currentSplits: [RunSplit]
    let previousSplits: [RunSplit]? // For comparison
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedSplitKm: String? = nil
    
    private var averagePace: Double {
        guard !currentSplits.isEmpty else { return 0 }
        return currentSplits.reduce(0) { $0 + $1.pace } / Double(currentSplits.count)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                Image(systemName: "chart.bar.xaxis")
                    .foregroundColor(Color(hex: "3B82F6"))
                
                Text("Split Analysis")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                if let selKm = selectedSplitKm,
                   let split = currentSplits.first(where: { "Km \($0.kilometer)" == selKm }) {
                    Text("Km \(split.kilometer): \(formatPace(split.pace))/km")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(Color(hex: "3B82F6"))
                        .transition(.opacity)
                } else if let fastest = currentSplits.min(by: { $0.pace < $1.pace }) {
                    Text("Best: Km \(fastest.kilometer)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(hex: "10B981"))
                }
            }
            .animation(.easeInOut(duration: 0.15), value: selectedSplitKm)

            // Chart
            if #available(iOS 16.0, *) {
                Chart {
                    ForEach(currentSplits, id: \.kilometer) { split in
                        BarMark(
                            x: .value("Km", "Km \(split.kilometer)"),
                            y: .value("Pace", split.pace)
                        )
                        .foregroundStyle(paceColor(split.pace))
                        .cornerRadius(4)
                        .opacity(selectedSplitKm == nil || selectedSplitKm == "Km \(split.kilometer)" ? 1.0 : 0.4)
                    }

                    // Average line
                    RuleMark(y: .value("Average", averagePace))
                        .foregroundStyle(Color.white.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 3]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("Avg")
                                .font(.system(size: 8, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(Color.clear).contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        let x = value.location.x - geo[proxy.plotAreaFrame].origin.x
                                        if let km: String = proxy.value(atX: x) {
                                            selectedSplitKm = km
                                        }
                                    }
                                    .onEnded { _ in
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                            withAnimation { selectedSplitKm = nil }
                                        }
                                    }
                            )
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisValueLabel {
                            if let sec = value.as(Double.self) {
                                Text(formatPace(sec))
                                    .font(.system(size: 9))
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel {
                            if let label = value.as(String.self) {
                                Text(label.replacingOccurrences(of: "Km ", with: ""))
                                    .font(.system(size: 9))
                            }
                        }
                    }
                }
                .frame(height: 140)
            }
            
            // Split type indicator
            splitTypeIndicator
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func paceColor(_ pace: Double) -> Color {
        let diff = pace - averagePace
        if diff < -10 { return Color(hex: "10B981") } // Faster than avg
        if diff > 10 { return Color(hex: "EF4444") } // Slower than avg
        return Color(hex: "3B82F6") // Near avg
    }
    
    private var splitTypeIndicator: some View {
        let splitType = determineSplitType()
        
        return HStack(spacing: 8) {
            Image(systemName: splitType.icon)
                .foregroundColor(Color(hex: splitType.color))
            Text(splitType.label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
            Spacer()
            Text(splitType.description)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
        }
    }
    
    private func determineSplitType() -> (label: String, icon: String, color: String, description: String) {
        guard currentSplits.count >= 2 else {
            return ("Single Split", "1.circle", "6B7280", "Not enough data")
        }
        
        let firstHalf = Array(currentSplits.prefix(currentSplits.count / 2))
        let secondHalf = Array(currentSplits.suffix(currentSplits.count / 2))
        
        let firstAvg = firstHalf.reduce(0) { $0 + $1.pace } / Double(firstHalf.count)
        let secondAvg = secondHalf.reduce(0) { $0 + $1.pace } / Double(secondHalf.count)
        
        let diff = secondAvg - firstAvg
        
        if diff < -5 {
            return ("Negative Split", "arrow.down.right", "10B981", "Finished faster!")
        } else if diff > 15 {
            return ("Positive Split", "arrow.up.right", "EF4444", "Slowed down")
        } else {
            return ("Even Split", "arrow.right", "3B82F6", "Consistent pacing")
        }
    }
    
    private func formatPace(_ seconds: Double) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

// MARK: - Weekly Mileage Calendar (GitHub-style)
struct WeeklyMileageCalendar: View {
    let dailyMileage: [Date: Double] // Last 12 weeks
    @Environment(\.colorScheme) private var colorScheme
    
    private let columns = 7 // Days per week
    private let rows = 12 // Weeks
    
    private var calendarData: [[DayData]] {
        let calendar = Calendar.current
        var data: [[DayData]] = []
        
        // Start from 12 weeks ago
        guard let startDate = calendar.date(byAdding: .weekOfYear, value: -11, to: Date()) else {
            return data
        }
        
        let weekStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: startDate))!
        
        for week in 0..<rows {
            var weekData: [DayData] = []
            for day in 0..<columns {
                if let date = calendar.date(byAdding: .day, value: week * 7 + day, to: weekStart) {
                    let mileage = dailyMileage[calendar.startOfDay(for: date)] ?? 0
                    weekData.append(DayData(date: date, mileage: mileage))
                }
            }
            data.append(weekData)
        }
        
        return data
    }
    
    private var maxMileage: Double {
        dailyMileage.values.max() ?? 10
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                Image(systemName: "calendar")
                    .foregroundColor(Color(hex: "10B981"))
                
                Text("Running Activity")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text("\(Int(dailyMileage.values.reduce(0, +))) km total")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(hex: "10B981"))
            }
            
            // Day labels
            HStack(spacing: 4) {
                ForEach(["M", "T", "W", "T", "F", "S", "S"], id: \.self) { day in
                    Text(day)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 16)
                }
            }
            
            // Grid
            VStack(spacing: 3) {
                ForEach(Array(calendarData.enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 3) {
                        ForEach(week, id: \.date) { day in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(dayColor(mileage: day.mileage))
                                .frame(width: 16, height: 16)
                        }
                    }
                }
            }
            
            // Legend
            HStack(spacing: 4) {
                Text("Less")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                
                ForEach(0..<5) { level in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(levelColor(level: level))
                        .frame(width: 12, height: 12)
                }
                
                Text("More")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func dayColor(mileage: Double) -> Color {
        if mileage == 0 {
            return colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "E5E5E5")
        }
        
        let intensity = min(mileage / maxMileage, 1.0)
        return Color(hex: "10B981").opacity(0.2 + intensity * 0.8)
    }
    
    private func levelColor(level: Int) -> Color {
        if level == 0 {
            return colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "E5E5E5")
        }
        return Color(hex: "10B981").opacity(Double(level) * 0.25)
    }
}

struct DayData {
    let date: Date
    let mileage: Double
}

// MARK: - Pace Distribution Histogram
struct PaceDistributionChart: View {
    let paces: [Double] // seconds per km
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedPaceBucket: String? = nil
    
    private var paceDistribution: [PaceBucket] {
        let bucketSize: Double = 30 // 30 second buckets
        var buckets: [Double: Int] = [:]
        
        for pace in paces {
            let bucket = floor(pace / bucketSize) * bucketSize
            buckets[bucket, default: 0] += 1
        }
        
        return buckets.map { PaceBucket(minPace: $0.key, count: $0.value) }
            .sorted { $0.minPace < $1.minPace }
    }
    
    private var averagePace: Double {
        guard !paces.isEmpty else { return 0 }
        return paces.reduce(0, +) / Double(paces.count)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                Image(systemName: "chart.bar.fill")
                    .foregroundColor(Color(hex: "F59E0B"))
                
                Text("Pace Distribution")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                if let sel = selectedPaceBucket,
                   let bucket = paceDistribution.first(where: { formatPace($0.minPace) == sel }) {
                    Text("\(sel)/km: \(bucket.count) splits")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(Color(hex: "F59E0B"))
                        .transition(.opacity)
                } else {
                    Text("Avg: \(formatPace(averagePace))/km")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(hex: "F59E0B"))
                }
            }
            .animation(.easeInOut(duration: 0.15), value: selectedPaceBucket)

            // Chart
            if #available(iOS 16.0, *) {
                Chart {
                    ForEach(paceDistribution, id: \.minPace) { bucket in
                        BarMark(
                            x: .value("Pace", formatPace(bucket.minPace)),
                            y: .value("Count", bucket.count)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(hex: "F59E0B"), Color(hex: "F97316")],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .cornerRadius(4)
                        .opacity(selectedPaceBucket == nil || selectedPaceBucket == formatPace(bucket.minPace) ? 1.0 : 0.4)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(Color.clear).contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        let x = value.location.x - geo[proxy.plotAreaFrame].origin.x
                                        if let bucket: String = proxy.value(atX: x) {
                                            selectedPaceBucket = bucket
                                        }
                                    }
                                    .onEnded { _ in
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                            withAnimation { selectedPaceBucket = nil }
                                        }
                                    }
                            )
                    }
                }
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel {
                            if let label = value.as(String.self) {
                                Text(label)
                                    .font(.system(size: 8))
                                    .rotationEffect(.degrees(-45))
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3))
                }
                .frame(height: 120)
            }
            
            // Stats row
            HStack {
                statItem(label: "Fastest", value: formatPace(paces.min() ?? 0), color: Color(hex: "10B981"))
                Spacer()
                statItem(label: "Slowest", value: formatPace(paces.max() ?? 0), color: Color(hex: "EF4444"))
                Spacer()
                statItem(label: "Range", value: formatPace((paces.max() ?? 0) - (paces.min() ?? 0)), color: Color(hex: "3B82F6"))
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func statItem(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(color)
        }
    }
    
    private func formatPace(_ seconds: Double) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

struct PaceBucket {
    let minPace: Double
    let count: Int
}

// MARK: - When You Run Card
struct WhenYouRunCard: View {
    let runs: [(hour: Int, pace: Double, distance: Double)]
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedHour: Int? = nil
    
    private var hourlyData: [HourlyRunData] {
        var data: [Int: (totalPace: Double, totalDistance: Double, count: Int)] = [:]
        
        for run in runs {
            let existing = data[run.hour] ?? (0, 0, 0)
            data[run.hour] = (
                existing.totalPace + run.pace,
                existing.totalDistance + run.distance,
                existing.count + 1
            )
        }
        
        return (0..<24).map { hour in
            let hourData = data[hour] ?? (0, 0, 0)
            return HourlyRunData(
                hour: hour,
                avgPace: hourData.count > 0 ? hourData.totalPace / Double(hourData.count) : 0,
                totalDistance: hourData.totalDistance,
                runCount: hourData.count
            )
        }
    }
    
    private var favoriteTime: String {
        let grouped = [
            ("Morning", hourlyData.filter { $0.hour >= 5 && $0.hour < 12 }.reduce(0) { $0 + $1.runCount }),
            ("Afternoon", hourlyData.filter { $0.hour >= 12 && $0.hour < 17 }.reduce(0) { $0 + $1.runCount }),
            ("Evening", hourlyData.filter { $0.hour >= 17 && $0.hour < 22 }.reduce(0) { $0 + $1.runCount })
        ]
        return grouped.max(by: { $0.1 < $1.1 })?.0 ?? "Morning"
    }
    
    private var totalRuns: Int {
        hourlyData.reduce(0) { $0 + $1.runCount }
    }

    private var scheduleHours: [HourlyRunData] {
        hourlyData.filter { $0.hour >= 5 && $0.hour <= 22 }
    }

    private var scheduleMaxRuns: Int {
        max(scheduleHours.map(\.runCount).max() ?? 1, 1)
    }

    private var scheduleGridColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F3F4F6")
    }

    private var scheduleEmptyBarColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.06) : Color(hex: "E5E7EB")
    }

    private let scheduleXAxisHours: [Int] = [6, 9, 12, 15, 18, 21]

    private func scheduleBarStyle(for data: HourlyRunData) -> AnyShapeStyle {
        if data.runCount > 0 {
            return AnyShapeStyle(barGradient(for: data))
        }
        return AnyShapeStyle(scheduleEmptyBarColor)
    }

    @ViewBuilder
    private var scheduleChart: some View {
        if #available(iOS 16.0, *) {
            Chart {
                ForEach(scheduleHours, id: \.hour) { data in
                    BarMark(
                        x: .value("Hour", data.hour),
                        y: .value("Runs", data.runCount)
                    )
                    .foregroundStyle(scheduleBarStyle(for: data))
                    .cornerRadius(6)
                    .opacity(selectedHour == nil || selectedHour == data.hour ? 1.0 : 0.4)
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(Color.clear).contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let x = value.location.x - geo[proxy.plotAreaFrame].origin.x
                                    if let hour: Int = proxy.value(atX: x) {
                                        selectedHour = hour
                                    }
                                }
                                .onEnded { _ in
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                        withAnimation { selectedHour = nil }
                                    }
                                }
                        )
                }
            }
            .chartXScale(domain: 5...22)
            .chartYScale(domain: 0...Double(scheduleMaxRuns))
            .chartXAxis {
                // Use stride marks (Charts API-friendly) and only label the hours we care about.
                AxisMarks(values: .stride(by: 3)) { value in
                    if let h = value.as(Int.self), scheduleXAxisHours.contains(h) {
                        AxisGridLine()
                            .foregroundStyle(scheduleGridColor)
                        AxisValueLabel {
                            Text(formatHour(h))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine()
                        .foregroundStyle(scheduleGridColor)
                }
            }
            .chartPlotStyle { plotArea in
                plotArea.background(Color.clear)
            }
            .frame(height: 96)
        } else {
            // Fallback: simple aligned bars (no GeometryReader math)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(scheduleHours, id: \.hour) { data in
                    if data.runCount > 0 {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(barGradient(for: data))
                            .frame(height: max(6, CGFloat(data.runCount) / CGFloat(scheduleMaxRuns) * 70))
                    } else {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(scheduleEmptyBarColor)
                            .frame(height: 6)
                    }
                }
            }
            .frame(height: 96)
        }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Header
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("When You Run")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    if let h = selectedHour, let data = scheduleHours.first(where: { $0.hour == h }), data.runCount > 0 {
                        Text("\(formatHour(h)): \(data.runCount) runs")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundColor(Color(hex: "F59E0B"))
                            .transition(.opacity)
                    } else {
                        Text("Your running schedule")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
                .animation(.easeInOut(duration: 0.15), value: selectedHour)

                Spacer()

                // Favorite time badge
                HStack(spacing: 6) {
                    Image(systemName: favoriteTimeIcon)
                        .font(.system(size: 12, weight: .semibold))
                    Text(favoriteTime)
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: favoriteTimeGradient,
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
            }
            
            // Visual chart - use Charts for perfectly aligned bars/axis (less "wonky")
            scheduleChart
            
            // Time period breakdown - cleaner cards
            HStack(spacing: 10) {
                timePeriodCard(
                    icon: "sunrise.fill",
                    label: "Morning",
                    count: morningCount,
                    color: Color(hex: "F59E0B"),
                    isTop: favoriteTime == "Morning"
                )
                
                timePeriodCard(
                    icon: "sun.max.fill",
                    label: "Afternoon",
                    count: afternoonCount,
                    color: Color(hex: "EF4444"),
                    isTop: favoriteTime == "Afternoon"
                )
                
                timePeriodCard(
                    icon: "moon.stars.fill",
                    label: "Evening",
                    count: eveningCount,
                    color: Color(hex: "8B5CF6"),
                    isTop: favoriteTime == "Evening"
                )
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func timePeriodCard(icon: String, label: String, count: Int, color: Color, isTop: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(color)
            
            Text("\(count)")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isTop ? color.opacity(0.12) : (colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F9FAFB")))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isTop ? color.opacity(0.3) : Color.clear, lineWidth: 1)
        )
    }
    
    private func barShadowColor(for data: HourlyRunData) -> Color {
        guard data.runCount > 0 else { return .clear }
        if data.hour >= 5 && data.hour < 12 {
            return Color(hex: "F59E0B").opacity(0.3)
        } else if data.hour >= 12 && data.hour < 17 {
            return Color(hex: "EF4444").opacity(0.3)
        } else {
            return Color(hex: "8B5CF6").opacity(0.3)
        }
    }
    
    private var favoriteTimeIcon: String {
        switch favoriteTime {
        case "Morning": return "sunrise.fill"
        case "Afternoon": return "sun.max.fill"
        default: return "moon.stars.fill"
        }
    }
    
    private var favoriteTimeGradient: [Color] {
        switch favoriteTime {
        case "Morning": return [Color(hex: "F59E0B"), Color(hex: "FBBF24")]
        case "Afternoon": return [Color(hex: "EF4444"), Color(hex: "F97316")]
        default: return [Color(hex: "6366F1"), Color(hex: "8B5CF6")]
        }
    }
    
    private func barGradient(for data: HourlyRunData) -> LinearGradient {
        guard data.runCount > 0 else {
            return LinearGradient(
                colors: [colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "E5E7EB")],
                startPoint: .bottom,
                endPoint: .top
            )
        }
        
        // Color based on time of day
        let colors: [Color]
        if data.hour >= 5 && data.hour < 12 {
            colors = [Color(hex: "F59E0B").opacity(0.7), Color(hex: "FBBF24")]
        } else if data.hour >= 12 && data.hour < 17 {
            colors = [Color(hex: "EF4444").opacity(0.7), Color(hex: "F97316")]
        } else {
            colors = [Color(hex: "6366F1").opacity(0.7), Color(hex: "8B5CF6")]
        }
        
        return LinearGradient(colors: colors, startPoint: .bottom, endPoint: .top)
    }
    
    private func barHeight(for data: HourlyRunData) -> CGFloat {
        let maxRuns = hourlyData.map(\.runCount).max() ?? 1
        guard maxRuns > 0, data.runCount > 0 else { return 6 }
        return CGFloat(data.runCount) / CGFloat(maxRuns) * 60 + 12
    }
    
    private func formatHour(_ hour: Int) -> String {
        if hour == 0 || hour == 12 {
            return hour == 0 ? "12a" : "12p"
        }
        return hour < 12 ? "\(hour)a" : "\(hour - 12)p"
    }
    
    private var morningCount: Int {
        hourlyData.filter { $0.hour >= 5 && $0.hour < 12 }.reduce(0) { $0 + $1.runCount }
    }
    
    private var afternoonCount: Int {
        hourlyData.filter { $0.hour >= 12 && $0.hour < 17 }.reduce(0) { $0 + $1.runCount }
    }
    
    private var eveningCount: Int {
        hourlyData.filter { $0.hour >= 17 && $0.hour < 22 }.reduce(0) { $0 + $1.runCount }
    }
    
}

struct HourlyRunData {
    let hour: Int
    let avgPace: Double
    let totalDistance: Double
    let runCount: Int
}

// MARK: - Heart Rate Zone Route Map
struct HeartRateZoneRouteMap: View {
    let points: [RoutePoint]
    let heartRateSeries: [HeartRateSamplePoint]
    let zones: HeartRateZoneBoundaries
    @State private var position: MapCameraPosition
    @Environment(\.colorScheme) private var colorScheme
    
    // Cached computed values for performance
    private let cachedValidPoints: [RoutePoint]
    private let cachedHRZoneSegments: [HRZoneSegment]
    
    init(points: [RoutePoint], heartRateSeries: [HeartRateSamplePoint], zones: HeartRateZoneBoundaries) {
        self.points = points
        self.heartRateSeries = heartRateSeries
        self.zones = zones
        
        // Pre-compute valid points once
        let filtered = points.filter { p in
            p.latitude != 0 && p.longitude != 0 &&
            p.latitude >= -90 && p.latitude <= 90 &&
            p.longitude >= -180 && p.longitude <= 180
        }
        self.cachedValidPoints = filtered
        
        // Pre-compute HR zone segments once
        self.cachedHRZoneSegments = Self.computeHRZoneSegments(validPoints: filtered, heartRateSeries: heartRateSeries, zones: zones)
        
        if let region = Self.calculateRegion(for: filtered) {
            _position = State(initialValue: .region(region))
        } else {
            _position = State(initialValue: .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194),
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
            )))
        }
    }
    
    var body: some View {
        ZStack {
            if cachedValidPoints.count >= 2 {
                Map(position: $position) {
                    ForEach(cachedHRZoneSegments, id: \.id) { segment in
                        MapPolyline(coordinates: segment.coordinates)
                            .stroke(segment.color, lineWidth: 5)
                    }
                    
                    if let start = cachedValidPoints.first?.coordinate {
                        Annotation("", coordinate: start) {
                            startMarker
                        }
                    }
                    
                    if let end = cachedValidPoints.last?.coordinate {
                        Annotation("", coordinate: end) {
                            finishMarker
                        }
                    }
                }
                .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
                
                VStack {
                    Spacer()
                    hrZoneLegend
                }
                .padding()
            } else {
                noRouteView
            }
        }
    }
    
    // MARK: - Static computation for caching
    private static func computeHRZoneSegments(validPoints: [RoutePoint], heartRateSeries: [HeartRateSamplePoint], zones: HeartRateZoneBoundaries) -> [HRZoneSegment] {
        guard !heartRateSeries.isEmpty, validPoints.count >= 2 else {
            return [HRZoneSegment(id: 0, coordinates: validPoints.map(\.coordinate), color: Color(hex: "10B981"))]
        }
        
        var segments: [HRZoneSegment] = []
        let pointsPerSample = max(1, validPoints.count / max(heartRateSeries.count, 1))
        
        for (index, sample) in heartRateSeries.enumerated() {
            let startIdx = index * pointsPerSample
            let endIdx = min((index + 1) * pointsPerSample + 1, validPoints.count)
            
            guard startIdx < endIdx else { continue }
            
            let segmentPoints = Array(validPoints[startIdx..<endIdx])
            let color = hrZoneColorStatic(for: sample.bpm, zones: zones)
            
            segments.append(HRZoneSegment(
                id: index,
                coordinates: segmentPoints.map(\.coordinate),
                color: color
            ))
        }
        
        return segments
    }
    
    private static func hrZoneColorStatic(for bpm: Int, zones: HeartRateZoneBoundaries) -> Color {
        if bpm <= zones.zone1Max { return Color(hex: "6B7280") } // Zone 1 - Gray
        if bpm <= zones.zone2Max { return Color(hex: "10B981") } // Zone 2 - Green
        if bpm <= zones.zone3Max { return Color(hex: "FBBF24") } // Zone 3 - Yellow
        if bpm <= zones.zone4Max { return Color(hex: "F97316") } // Zone 4 - Orange
        return Color(hex: "EF4444") // Zone 5 - Red
    }
    
    private func hrZoneColor(for bpm: Int) -> Color {
        Self.hrZoneColorStatic(for: bpm, zones: zones)
    }
    
    private var hrZoneLegend: some View {
        HStack(spacing: 8) {
            ForEach([
                ("Z1", Color(hex: "6B7280")),
                ("Z2", Color(hex: "10B981")),
                ("Z3", Color(hex: "FBBF24")),
                ("Z4", Color(hex: "F97316")),
                ("Z5", Color(hex: "EF4444"))
            ], id: \.0) { zone in
                HStack(spacing: 4) {
                    Circle()
                        .fill(zone.1)
                        .frame(width: 8, height: 8)
                    Text(zone.0)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.white)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
    }
    
    private var startMarker: some View {
        ZStack {
            Circle()
                .fill(Color(hex: "10B981").opacity(0.3))
                .frame(width: 28, height: 28)
            Circle()
                .fill(Color(hex: "10B981"))
                .frame(width: 16, height: 16)
                .overlay(Circle().stroke(Color.white, lineWidth: 2))
        }
    }
    
    private var finishMarker: some View {
        ZStack {
            Circle()
                .fill(Color(hex: "EF4444").opacity(0.3))
                .frame(width: 28, height: 28)
            Circle()
                .fill(Color(hex: "EF4444"))
                .frame(width: 16, height: 16)
                .overlay(Circle().stroke(Color.white, lineWidth: 2))
        }
    }
    
    private var noRouteView: some View {
        ZStack {
            Color(hex: colorScheme == .dark ? "1A1A1A" : "F5F5F5")
            VStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 32, weight: .light))
                    .foregroundColor(.secondary.opacity(0.5))
                Text("HR route not available")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
    }
    
    private static func calculateRegion(for points: [RoutePoint]) -> MKCoordinateRegion? {
        guard points.count >= 2 else { return nil }
        
        let lats = points.map { $0.latitude }
        let lons = points.map { $0.longitude }
        
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return nil }
        
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(latitudeDelta: max(0.005, (maxLat - minLat) * 1.4), longitudeDelta: max(0.005, (maxLon - minLon) * 1.4))
        )
    }
}

struct HRZoneSegment {
    let id: Int
    let coordinates: [CLLocationCoordinate2D]
    let color: Color
}

// MARK: - Run Summary Share Card
struct RunSummaryShareCard: View {
    let run: AdvancedRunData
    let userName: String
    @Environment(\.colorScheme) private var colorScheme
    
    var body: some View {
        VStack(spacing: 0) {
            // Top section - dark background with distance hero and route
            ZStack {
                // Background
                Color(hex: "0A0A0A")
                
                // Route line in background (if route exists)
                if run.routePoints.count >= 2 {
                    RouteLineView(routePoints: run.routePoints)
                        .opacity(0.3)
                        .padding(16)
                }
                
                // Content overlay
                VStack(spacing: 16) {
                    // Date row
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar")
                                .font(.system(size: 11, weight: .medium))
                            Text(run.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(.white.opacity(0.6))
                        
                        Spacer()
                        
                        HStack(spacing: 6) {
                            Image(systemName: "clock")
                                .font(.system(size: 11, weight: .medium))
                            Text(formattedTime)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(.white.opacity(0.6))
                    }
                    
                    // Distance hero
                    VStack(spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(formattedDistanceValue)
                                .font(.system(size: 58, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                            Text("km")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundColor(.white.opacity(0.6))
                                .offset(y: -4)
                        }
                        
                        // Intensity badge (based on dominant HR zone)
                        Text(intensityLabel)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(intensityColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(intensityColor.opacity(0.2)))
                    }
                    
                    // Primary stats row
                    HStack(spacing: 0) {
                        primaryStat(value: formattedDuration, label: "Duration")
                        
                        Rectangle()
                            .fill(.white.opacity(0.12))
                            .frame(width: 1, height: 40)
                        
                        primaryStat(value: formattedPace, label: "Avg Pace")
                        
                        Rectangle()
                            .fill(.white.opacity(0.12))
                            .frame(width: 1, height: 40)
                        
                        primaryStat(value: "\(run.avgHeartRate)", label: "Avg HR", unit: "bpm")
                    }
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(.white.opacity(0.06))
                    )
                }
                .padding(20)
            }
            
            // Bottom section - white with more stats
            VStack(spacing: 14) {
                // Secondary stats grid
                HStack(spacing: 0) {
                    secondaryStat(icon: "flame.fill", value: formattedCalories, label: "Calories", color: Color(hex: "F59E0B"))
                    secondaryStat(icon: "arrow.up.right", value: formattedElevation, label: "Elevation", color: Color(hex: "8B5CF6"))
                    secondaryStat(icon: "heart.fill", value: "\(run.maxHeartRate)", label: "Max HR", color: Color(hex: "EF4444"))
                }
                
                // Divider
                Rectangle()
                    .fill(Color(hex: "E5E7EB"))
                    .frame(height: 1)
                    .padding(.horizontal, 8)
                
                // Additional stats row
                HStack(spacing: 0) {
                    secondaryStat(icon: "metronome", value: formattedCadence, label: "Cadence", color: Color(hex: "3B82F6"))
                    secondaryStat(icon: "waveform.path.ecg", value: formattedHRV, label: "HRV", color: Color(hex: "10B981"))
                    secondaryStat(icon: "bolt.fill", value: formattedTrainingStress, label: "TSS", color: Color(hex: "EC4899"))
                }
                
                // Footer with user
                HStack {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(Color(hex: "10B981").opacity(0.15))
                                .frame(width: 28, height: 28)
                            Image(systemName: "figure.run")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color(hex: "10B981"))
                        }
                        Text(userName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Color(hex: "1A1A1A"))
                    }
                    
                    Spacer()
                    
                    // Splits indicator
                    if !run.splits.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "chart.bar.fill")
                                .font(.system(size: 10))
                            Text("\(run.splits.count) splits")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(Color(hex: "6B7280"))
                    }
                }
                .padding(.top, 4)
            }
            .padding(16)
            .background(Color.white)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 16, y: 8)
    }
    
    private func primaryStat(value: String, label: String, unit: String? = nil) -> some View {
        VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                if let unit = unit {
                    Text(unit)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.5))
                }
            }
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.white.opacity(0.45))
        }
        .frame(maxWidth: .infinity)
    }
    
    private func secondaryStat(icon: String, value: String, label: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundColor(Color(hex: "1A1A1A"))
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(Color(hex: "6B7280"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private var formattedDistanceValue: String {
        String(format: "%.2f", run.distance)
    }
    
    private var formattedTime: String {
        run.date.formatted(date: .omitted, time: .shortened)
    }
    
    private var formattedDuration: String {
        let hours = Int(run.duration) / 3600
        let minutes = (Int(run.duration) % 3600) / 60
        let seconds = Int(run.duration) % 60
        
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    private var formattedPace: String {
        guard run.pace > 0 else { return "--" }
        let mins = Int(run.pace) / 60
        let secs = Int(run.pace) % 60
        return String(format: "%d'%02d\"", mins, secs)
    }

    private var formattedCalories: String {
        run.calories > 0 ? "\(Int(run.calories))" : "--"
    }

    private var formattedElevation: String {
        run.elevationGain > 0 ? "+\(Int(run.elevationGain))m" : "--"
    }
    
    private var formattedCadence: String {
        if let cadence = run.cadence, cadence > 0 {
            return "\(Int(cadence))"
        }
        return "--"
    }
    
    private var formattedHRV: String {
        run.heartRateVariability > 0 ? String(format: "%.0f", run.heartRateVariability) : "--"
    }
    
    private var formattedTrainingStress: String {
        run.trainingStress > 0 ? String(format: "%.0f", run.trainingStress) : "--"
    }
    
    // MARK: - Physiological Intensity (matches recent runs list)
    
    /// Determines intensity from dominant HR zone (time-in-zone) or avg HR using HRR zones
    private var dominantZone: Int {
        // First try dominant zone from time-in-zone data
        if let dominant = run.heartRateZones.filter({ $0.duration > 0 }).max(by: { $0.duration < $1.duration }) {
            return dominant.zone
        }
        
        // Fallback to avg HR using HRR-based zones
        if run.avgHeartRate > 0 {
            let zones = UserProfileManager.shared.getHeartRateZones()
            return zones.zoneFor(heartRate: run.avgHeartRate)
        }
        
        return 0
    }
    
    private var intensityLabel: String {
        switch dominantZone {
        case 1: return "Recovery"
        case 2: return "Aerobic Base"
        case 3: return "Tempo"
        case 4: return "Threshold"
        case 5: return "VO2 Max"
        default: return "Unknown"
        }
    }
    
    private var intensityColor: Color {
        switch dominantZone {
        case 1: return Color(hex: "6EE7B7")
        case 2: return Color(hex: "34D399")
        case 3: return Color(hex: "FBBF24")
        case 4: return Color(hex: "F97316")
        case 5: return Color(hex: "EF4444")
        default: return Color(hex: "9CA3AF")
        }
    }
}

// MARK: - Route Line View (for share card background)
struct RouteLineView: View {
    let routePoints: [RoutePoint]
    
    var body: some View {
        GeometryReader { geometry in
            let normalizedPath = normalizedRoutePath(in: geometry.size)
            
            ZStack {
                // Glow effect
                normalizedPath
                    .stroke(
                        LinearGradient(
                            colors: [Color(hex: "10B981").opacity(0.4), Color(hex: "3B82F6").opacity(0.4)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
                    )
                    .blur(radius: 4)
                
                // Main route line
                normalizedPath
                    .stroke(
                        LinearGradient(
                            colors: [Color(hex: "10B981"), Color(hex: "3B82F6")],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                    )
                
                // Start marker
                if let startPoint = normalizedPoints(in: geometry.size).first {
                    Circle()
                        .fill(Color(hex: "10B981"))
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                        .position(startPoint)
                }
                
                // End marker
                if let endPoint = normalizedPoints(in: geometry.size).last, normalizedPoints(in: geometry.size).count > 1 {
                    Circle()
                        .fill(Color(hex: "EF4444"))
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                        .position(endPoint)
                }
            }
        }
    }
    
    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard routePoints.count >= 2 else { return [] }
        
        let lats = routePoints.map { $0.latitude }
        let lons = routePoints.map { $0.longitude }
        
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return [] }
        
        let latRange = max(maxLat - minLat, 0.0001)
        let lonRange = max(maxLon - minLon, 0.0001)
        
        // Add padding
        let padding: CGFloat = 20
        let availableWidth = size.width - (padding * 2)
        let availableHeight = size.height - (padding * 2)
        
        // Calculate scale to fit while maintaining aspect ratio
        let latScale = availableHeight / latRange
        let lonScale = availableWidth / lonRange
        let scale = min(latScale, lonScale)
        
        // Calculate offsets to center the route
        let scaledWidth = lonRange * scale
        let scaledHeight = latRange * scale
        let xOffset = padding + (availableWidth - scaledWidth) / 2
        let yOffset = padding + (availableHeight - scaledHeight) / 2
        
        // Downsample for performance (max 100 points)
        let step = max(1, routePoints.count / 100)
        var sampledPoints: [CGPoint] = []
        
        for i in stride(from: 0, to: routePoints.count, by: step) {
            let point = routePoints[i]
            let x = xOffset + (point.longitude - minLon) * scale
            let y = yOffset + (maxLat - point.latitude) * scale // Flip Y axis
            sampledPoints.append(CGPoint(x: x, y: y))
        }
        
        // Always include the last point
        if let lastPoint = routePoints.last {
            let x = xOffset + (lastPoint.longitude - minLon) * scale
            let y = yOffset + (maxLat - lastPoint.latitude) * scale
            let lastCGPoint = CGPoint(x: x, y: y)
            if sampledPoints.last != lastCGPoint {
                sampledPoints.append(lastCGPoint)
            }
        }
        
        return sampledPoints
    }
    
    private func normalizedRoutePath(in size: CGSize) -> Path {
        let points = normalizedPoints(in: size)
        guard points.count >= 2 else { return Path() }
        
        var path = Path()
        path.move(to: points[0])
        
        // Use smooth curves for a nicer look
        for i in 1..<points.count {
            if i < points.count - 1 {
                let current = points[i]
                let next = points[i + 1]
                let control = CGPoint(
                    x: (current.x + next.x) / 2,
                    y: (current.y + next.y) / 2
                )
                path.addQuadCurve(to: control, control: current)
            } else {
                path.addLine(to: points[i])
            }
        }
        
        return path
    }
}

// MARK: - Personal Records Timeline
struct PersonalRecordsTimeline: View {
    let records: [PersonalBest]
    @Environment(\.colorScheme) private var colorScheme
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                Image(systemName: "trophy.fill")
                    .foregroundColor(Color(hex: "F59E0B"))
                
                Text("Personal Records")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text("\(records.count) PRs")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(hex: "F59E0B"))
            }
            
            // Timeline
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(records.sorted { $0.date > $1.date }) { record in
                        prCard(record)
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func prCard(_ record: PersonalBest) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Distance badge
            Text(record.distanceName)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(hex: "F59E0B"))
                .clipShape(Capsule())
            
            // Time
            Text(formatTime(record.time))
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            // Pace
            Text("\(formatPace(record.pace))/km")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
            
            // Date
            Text(record.date.formatted(date: .abbreviated, time: .omitted))
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F5F5F5"))
        )
    }
    
    private func formatTime(_ seconds: Double) -> String {
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        let secs = Int(seconds) % 60
        
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
    
    private func formatPace(_ seconds: Double) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

// MARK: - Speed vs Heart Rate Scatter Plot
struct SpeedHeartRateScatter: View {
    let dataPoints: [(speed: Double, heartRate: Int)] // speed in km/h
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedSpeed: Double? = nil
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                Image(systemName: "chart.xyaxis.line")
                    .foregroundColor(Color(hex: "EC4899"))
                
                Text("Speed vs Heart Rate")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                if let spd = selectedSpeed,
                   let closest = dataPoints.min(by: { abs($0.speed - spd) < abs($1.speed - spd) }) {
                    Text("\(String(format: "%.1f", closest.speed)) km/h · \(closest.heartRate) bpm")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(Color(hex: "EC4899"))
                        .transition(.opacity)
                } else if let efficiency = calculateEfficiency() {
                    Text("Efficiency: \(efficiency)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(hex: "EC4899"))
                }
            }
            .animation(.easeInOut(duration: 0.15), value: selectedSpeed)

            // Chart
            if #available(iOS 16.0, *) {
                Chart {
                    ForEach(Array(dataPoints.enumerated()), id: \.offset) { index, point in
                        PointMark(
                            x: .value("Speed", point.speed),
                            y: .value("Heart Rate", point.heartRate)
                        )
                        .foregroundStyle(Color(hex: "EC4899").opacity(0.7))
                        .symbolSize(selectedSpeed != nil && abs(point.speed - (selectedSpeed ?? 0)) < 0.5 ? 80 : 30)
                    }

                    if let spd = selectedSpeed {
                        RuleMark(x: .value("Selected", spd))
                            .foregroundStyle(Color(hex: "EC4899").opacity(0.4))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(Color.clear).contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        let x = value.location.x - geo[proxy.plotAreaFrame].origin.x
                                        if let speed: Double = proxy.value(atX: x) {
                                            selectedSpeed = speed
                                        }
                                    }
                                    .onEnded { _ in
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                            withAnimation { selectedSpeed = nil }
                                        }
                                    }
                            )
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) { value in
                        AxisValueLabel {
                            if let speed = value.as(Double.self) {
                                Text(String(format: "%.1f", speed))
                                    .font(.system(size: 9))
                            }
                        }
                        AxisGridLine()
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisValueLabel {
                            if let hr = value.as(Int.self) {
                                Text("\(hr)")
                                    .font(.system(size: 9))
                            }
                        }
                        AxisGridLine()
                    }
                }
                .frame(height: 150)
            }
            
            // Legend
            HStack {
                Text("X: Speed (km/h)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                Text("Y: Heart Rate (bpm)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func calculateEfficiency() -> String? {
        guard dataPoints.count >= 5 else { return nil }
        
        // Simple efficiency: lower HR per speed unit = more efficient
        let avgSpeed = dataPoints.reduce(0.0) { $0 + $1.speed } / Double(dataPoints.count)
        let avgHR = Double(dataPoints.reduce(0) { $0 + $1.heartRate }) / Double(dataPoints.count)
        
        let ratio = avgHR / avgSpeed
        
        if ratio < 12 { return "Excellent" }
        if ratio < 15 { return "Good" }
        if ratio < 18 { return "Average" }
        return "Building"
    }
}
