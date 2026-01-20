import SwiftUI
import MapKit
import CoreLocation

// MARK: - Weekly Heatmap Calendar
struct WeeklyHeatmapCalendar: View {
    let runDates: [Date]
    @Environment(\.colorScheme) private var colorScheme
    
    private let accentColor = Color(hex: "10B981")
    private let weeks = 12 // Show last 12 weeks
    private let daysOfWeek = ["S", "M", "T", "W", "T", "F", "S"]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            WeeklyHeatmapGrid(
                runDates: runDates,
                weeks: weeks,
                daysOfWeek: daysOfWeek,
                accentColor: accentColor
            )
            .drawingGroup() // Composite rendering for smoother performance
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(
                            colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04),
                            lineWidth: 1
                        )
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.3 : 0.04),
                    radius: 8,
                    x: 0,
                    y: 4
                )
        )
    }
    
    private var header: some View {
        HStack {
            Image(systemName: "calendar.badge.clock")
                .foregroundColor(accentColor)
            
            Text("Activity Heatmap")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Spacer()
            
            let totalRuns = runDates.count
            Text("\(totalRuns) \(totalRuns == 1 ? "run" : "runs")")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(accentColor)
        }
    }
}

private struct WeeklyHeatmapGrid: View {
    let runDates: [Date]
    let weeks: Int
    let daysOfWeek: [String]
    let accentColor: Color
    
    @Environment(\.colorScheme) private var colorScheme
    
    var body: some View {
        GeometryReader { geometry in
            let config = gridConfig(for: geometry.size.width)
            let runCounts = makeRunCounts(runDates)
            
            VStack(spacing: 12) {
                HStack {
                    Spacer(minLength: 0)
                    
                    VStack(alignment: .leading, spacing: config.cellSpacing) {
                        HStack(alignment: .top, spacing: config.cellSpacing) {
                            dayLabelsColumn(cell: config.cell, dayLabelWidth: config.dayLabelWidth, cellSpacing: config.cellSpacing)
                            cellsGrid(runCounts: runCounts, cell: config.cell, cellSpacing: config.cellSpacing)
                        }
                        
                        legendRow(dayLabelWidth: config.dayLabelWidth)
                    }
                    .frame(width: config.gridWidth, alignment: .center)
                    
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(height: 170)
    }
    
    private func dayLabelsColumn(cell: CGFloat, dayLabelWidth: CGFloat, cellSpacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: cellSpacing) {
            ForEach(0..<7, id: \.self) { day in
                Text(daysOfWeek[day])
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.35) : Color(hex: "9CA3AF"))
                    .frame(width: dayLabelWidth, alignment: .leading)
                    .frame(height: cell)
            }
        }
    }
    
    private func cellsGrid(runCounts: [Date: Int], cell: CGFloat, cellSpacing: CGFloat) -> some View {
        VStack(spacing: cellSpacing) {
            ForEach(0..<7, id: \.self) { day in
                HStack(spacing: cellSpacing) {
                    ForEach(0..<weeks, id: \.self) { week in
                        let date = dateFor(week: week, day: day)
                        let key = Calendar.current.startOfDay(for: date)
                        let runCount = runCounts[key, default: 0]
                        let hasRun = runCount > 0
                        
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(cellColor(runCount: runCount, hasRun: hasRun))
                            .frame(width: cell, height: cell)
                    }
                }
            }
        }
    }
    
    private func legendRow(dayLabelWidth: CGFloat) -> some View {
        HStack(spacing: 8) {
            Color.clear
                .frame(width: dayLabelWidth)
            
            Text("Less")
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.35) : Color(hex: "9CA3AF"))
            
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(legendColor(level: i))
                        .frame(width: 12, height: 12)
                }
            }
            
            Text("More")
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.35) : Color(hex: "9CA3AF"))
            
            Spacer(minLength: 0)
        }
    }
    
    private struct GridConfig {
        let dayLabelWidth: CGFloat
        let cellSpacing: CGFloat
        let cell: CGFloat
        let gridWidth: CGFloat
    }
    
    private func gridConfig(for availableWidth: CGFloat) -> GridConfig {
        let dayLabelWidth: CGFloat = 18
        let cellSpacing: CGFloat = 4
        let minCell: CGFloat = 10
        let maxCell: CGFloat = 18
        
        let rawCell = floor((availableWidth - dayLabelWidth - CGFloat(weeks - 1) * cellSpacing) / CGFloat(weeks))
        let cell = min(max(rawCell, minCell), maxCell)
        let gridWidth = dayLabelWidth + (CGFloat(weeks) * cell) + (CGFloat(weeks - 1) * cellSpacing)
        
        return GridConfig(dayLabelWidth: dayLabelWidth, cellSpacing: cellSpacing, cell: cell, gridWidth: gridWidth)
    }
    
    private func makeRunCounts(_ dates: [Date]) -> [Date: Int] {
        var dict: [Date: Int] = [:]
        dict.reserveCapacity(dates.count)
        for d in dates {
            let key = Calendar.current.startOfDay(for: d)
            dict[key, default: 0] += 1
        }
        return dict
    }
    
    private func dateFor(week: Int, day: Int) -> Date {
        let calendar = Calendar.current
        let today = Date()
        let startOfWeek = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today))!
        let weeksAgo = calendar.date(byAdding: .weekOfYear, value: -(weeks - 1 - week), to: startOfWeek)!
        return calendar.date(byAdding: .day, value: day, to: weeksAgo) ?? today
    }
    
    private func cellColor(runCount: Int, hasRun: Bool) -> Color {
        if !hasRun {
            return colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "E5E7EB")
        }
        
        switch runCount {
        case 1: return accentColor.opacity(0.3)
        case 2: return accentColor.opacity(0.5)
        case 3: return accentColor.opacity(0.7)
        default: return accentColor
        }
    }
    
    private func legendColor(level: Int) -> Color {
        if level == 0 {
            return colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "E5E7EB")
        }
        return accentColor.opacity(0.25 * Double(level))
    }
}

// MARK: - Preview
struct RouteHeatmapView_Previews: PreviewProvider {
    static var previews: some View {
    WeeklyHeatmapCalendar(runDates: [
        Date(),
        Date().addingTimeInterval(-86400),
        Date().addingTimeInterval(-86400 * 3),
        Date().addingTimeInterval(-86400 * 7),
        Date().addingTimeInterval(-86400 * 8)
    ])
    .padding()
    .background(Color(hex: "0A0A0B"))
}
}
