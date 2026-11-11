import SwiftUI
import Charts
import NutritionCore

struct Sparkline: View {
    let points: [TrendPoint]
    var lineWidth: CGFloat = 3
    var tint: Color = .purple
    var body: some View {
        Chart {
            ForEach(points, id: \.day) { p in
                LineMark(x: .value("Day", p.day), y: .value("Trend", p.trendKg))
                    .foregroundStyle(tint).lineStyle(StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            }
            if let last = points.last {
                PointMark(x: .value("Day", last.day), y: .value("Trend", last.trendKg)).foregroundStyle(tint).symbolSize(lineWidth * 16)
            }
        }
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: false))
    }
}
