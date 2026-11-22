import SwiftData
import SwiftUI
import YOWKit

struct MetricDetailView: View {
    let metric: Metric
    @Environment(AppModel.self) private var model
    @Query(sort: \StoredReading.date, order: .reverse) private var readings: [StoredReading]
    @State private var range = ChartRange.quarter

    var body: some View {
        let formatter = model.formatter
        let points = readings.points(metric, from: range.start())
        List {
            Section {
                VStack(spacing: 12) {
                    RangePicker(range: $range)
                    TrendChart(points: points, metric: metric, formatter: formatter)
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
            }
            if let low = points.map(\.value).min(), let high = points.map(\.value).max() {
                Section("In This Period") {
                    LabeledContent("Average", value: formatter.string(points.map(\.value).reduce(0, +) / Double(points.count), metric))
                    LabeledContent("Lowest", value: formatter.string(low, metric))
                    LabeledContent("Highest", value: formatter.string(high, metric))
                    LabeledContent("Readings", value: points.count.formatted())
                }
            }
            Section("Readings") {
                ForEach(points.reversed().prefix(200)) { point in
                    LabeledContent {
                        Text(formatter.string(point.value, metric)).monospacedDigit()
                    } label: {
                        Text(point.date, format: .dateTime.weekday().day().month().year().hour().minute())
                    }
                }
            }
        }
        .navigationTitle(metric.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
