import SwiftData
import SwiftUI
import YOWKit

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \StoredReading.date, order: .reverse) private var readings: [StoredReading]

    private var months: [(month: Date, readings: [StoredReading])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: readings) { reading in
            calendar.dateInterval(of: .month, for: reading.date)?.start ?? reading.date
        }
        return grouped.keys.sorted(by: >).map { (month: $0, readings: grouped[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(months, id: \.month) { section in
                    Section {
                        ForEach(section.readings) { reading in
                            NavigationLink(value: reading.id) { ReadingRow(reading: reading) }
                        }
                    } header: {
                        Text(section.month, format: .dateTime.month(.wide).year())
                    }
                }
            }
            .overlay {
                if readings.isEmpty {
                    ContentUnavailableView("No Readings Yet", systemImage: "list.bullet")
                }
            }
            .navigationTitle("History")
            .refreshable { await model.sync() }
            .navigationDestination(for: Int.self) { id in
                if let reading = readings.first(where: { $0.id == id }) {
                    ReadingDetailView(reading: reading)
                }
            }
        }
    }
}

struct ReadingRow: View {
    let reading: StoredReading
    @Environment(AppModel.self) private var model

    var body: some View {
        let formatter = model.formatter
        let headline = reading.value(.weight).map { (Metric.weight, $0) }
            ?? reading.metrics.first.flatMap { metric in reading.value(metric).map { (metric, $0) } }
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(reading.date, format: .dateTime.weekday(.wide).day())
                    .font(.body.weight(.medium))
                HStack(spacing: 8) {
                    Text(reading.date, format: .dateTime.hour().minute())
                    ForEach(reading.metrics.filter { $0 != headline?.0 && [.fatRatio, .heartRate].contains($0) }) { metric in
                        if let value = reading.value(metric) {
                            HStack(spacing: 3) {
                                Image(systemName: metric.symbol).imageScale(.small)
                                Text(formatter.string(value, metric))
                            }
                            .lineLimit(1)
                            .fixedSize()
                        }
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let (metric, value) = headline {
                Text(formatter.string(value, metric))
                    .font(.title3.weight(.semibold)).fontDesign(.rounded).monospacedDigit()
            }
            if !reading.exported.isEmpty {
                Image(systemName: "heart.fill").font(.caption).foregroundStyle(.pink)
                    .accessibilityLabel("In Apple Health")
            }
        }
    }
}

struct ReadingDetailView: View {
    let reading: StoredReading
    @Environment(AppModel.self) private var model

    var body: some View {
        let formatter = model.formatter
        List {
            Section {
                ForEach(reading.metrics) { metric in
                    if let value = reading.value(metric) {
                        LabeledContent {
                            Text(formatter.string(value, metric)).monospacedDigit()
                        } label: {
                            Label(metric.title, systemImage: metric.symbol)
                        }
                    }
                }
            }
            Section {
                LabeledContent("Measured") {
                    Text(reading.date, format: .dateTime.day().month().year().hour().minute())
                }
                if !reading.scale.isEmpty { LabeledContent("Scale", value: reading.scale) }
            } footer: {
                if !reading.timeTrusted {
                    Text("The scale's clock was not set, so this shows when the server received the reading. It is not written to Apple Health.")
                }
            }
            if reading.timeTrusted {
                Section("Apple Health") {
                    let written = reading.exported.compactMap(HealthQuantity.init(rawValue:))
                    if written.isEmpty {
                        Text("Not written to Apple Health.").foregroundStyle(.secondary)
                    } else {
                        ForEach(written) { quantity in
                            Label(quantity.title, systemImage: "heart.fill").foregroundStyle(.pink)
                        }
                    }
                }
            }
        }
        .navigationTitle(Text(reading.date, format: .dateTime.day().month().year()))
        .navigationBarTitleDisplayMode(.inline)
    }
}
