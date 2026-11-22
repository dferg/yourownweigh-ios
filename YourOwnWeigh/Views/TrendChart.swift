import Charts
import SwiftUI
import YOWKit

enum ChartRange: String, CaseIterable, Identifiable {
    case week = "W", month = "M", quarter = "3M", year = "Y", all = "All"

    var id: String { rawValue }

    func start(from now: Date = .now) -> Date? {
        let calendar = Calendar.current
        switch self {
        case .week: return calendar.date(byAdding: .day, value: -7, to: now)
        case .month: return calendar.date(byAdding: .month, value: -1, to: now)
        case .quarter: return calendar.date(byAdding: .month, value: -3, to: now)
        case .year: return calendar.date(byAdding: .year, value: -1, to: now)
        case .all: return nil
        }
    }

    var accessibilityName: LocalizedStringKey {
        switch self {
        case .week: "Week"
        case .month: "Month"
        case .quarter: "Three months"
        case .year: "Year"
        case .all: "All"
        }
    }
}

struct ChartPoint: Identifiable, Equatable {
    let id: Int
    let date: Date
    /// In the stored unit (kilograms for mass).
    let value: Double
}

extension [StoredReading] {
    /// Oldest first, for one metric, from `start` onwards.
    func points(_ metric: Metric, from start: Date? = nil) -> [ChartPoint] {
        compactMap { reading -> ChartPoint? in
            guard let value = reading.value(metric), start.map({ reading.date >= $0 }) ?? true else { return nil }
            return ChartPoint(id: reading.id, date: reading.date, value: value)
        }
        .sorted { $0.date < $1.date }
    }

    /// The newest reading carrying this metric.
    func latest(_ metric: Metric) -> StoredReading? {
        self.max { a, b in
            (a.value(metric) == nil ? .distantPast : a.date) < (b.value(metric) == nil ? .distantPast : b.date)
        }.flatMap { $0.value(metric) == nil ? nil : $0 }
    }
}

struct TrendChart: View {
    let points: [ChartPoint]
    let metric: Metric
    let formatter: MetricFormatter
    @State private var selectedDate: Date?

    private var selected: ChartPoint? {
        guard let selectedDate else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }

    private var domain: ClosedRange<Double> {
        let values = points.map { formatter.plotted($0.value, metric) }
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let margin = Swift.max((high - low) * 0.15, high == low ? Swift.max(abs(high) * 0.02, 0.5) : 0)
        return (low - margin)...(high + margin)
    }

    var body: some View {
        if points.isEmpty {
            ContentUnavailableView("No Readings in This Period", systemImage: "chart.xyaxis.line")
                .frame(height: 220)
        } else {
            Chart {
                ForEach(points) { point in
                    let y = formatter.plotted(point.value, metric)
                    AreaMark(
                        x: .value("Date", point.date),
                        yStart: .value("Base", domain.lowerBound),
                        yEnd: .value(metric.title, y)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(.linearGradient(
                        colors: [metric.tint.opacity(0.28), metric.tint.opacity(0.02)],
                        startPoint: .top, endPoint: .bottom
                    ))
                    LineMark(x: .value("Date", point.date), y: .value(metric.title, y))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(metric.tint)
                    if points.count <= 45 {
                        PointMark(x: .value("Date", point.date), y: .value(metric.title, y))
                            .symbolSize(points.count == 1 ? 90 : 26)
                            .foregroundStyle(metric.tint)
                    }
                }
                if let selected {
                    RuleMark(x: .value("Date", selected.date))
                        .foregroundStyle(.secondary.opacity(0.5))
                        .annotation(
                            position: .top, spacing: 4,
                            overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
                        ) {
                            VStack(spacing: 0) {
                                Text(formatter.string(selected.value, metric)).font(.callout.bold())
                                Text(selected.date, format: .dateTime.day().month().year())
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.thinMaterial, in: .rect(cornerRadius: 8))
                        }
                    PointMark(
                        x: .value("Date", selected.date),
                        y: .value(metric.title, formatter.plotted(selected.value, metric))
                    )
                    .symbolSize(110)
                    .foregroundStyle(metric.tint)
                }
            }
            .chartYScale(domain: domain)
            .chartXSelection(value: $selectedDate)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4))
            }
            .frame(height: 220)
            .accessibilityLabel(Text("\(metric.title) over time"))
        }
    }
}

struct RangePicker: View {
    @Binding var range: ChartRange

    var body: some View {
        Picker("Period", selection: $range) {
            ForEach(ChartRange.allCases) { range in
                Text(range.rawValue).accessibilityLabel(Text(range.accessibilityName)).tag(range)
            }
        }
        .pickerStyle(.segmented)
    }
}
