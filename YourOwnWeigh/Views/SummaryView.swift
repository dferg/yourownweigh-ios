import SwiftData
import SwiftUI
import YOWKit

struct SummaryView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \StoredReading.date, order: .reverse) private var readings: [StoredReading]
    @State private var range = ChartRange.month
    @AppStorage("healthOfferDismissed") private var healthOfferDismissed = false

    private var formatter: MetricFormatter { model.formatter }

    var body: some View {
        NavigationStack {
            Group {
                if readings.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            weightCard
                            if showHealthOffer { healthOffer }
                            metricsGrid
                            SyncStatusView()
                        }
                        .padding()
                    }
                    .background(Color(.systemGroupedBackground))
                }
            }
            .navigationTitle(model.person?.name ?? "")
            .refreshable { await model.sync() }
            .navigationDestination(for: Metric.self) { MetricDetailView(metric: $0) }
        }
    }

    private var showHealthOffer: Bool {
        HealthExporter.isAvailable && !model.healthEnabled && !healthOfferDismissed
    }

    private var healthOffer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Apple Health", systemImage: "heart.fill")
                .font(.headline).foregroundStyle(.pink)
            Text("Write your weight, body fat, lean mass and heart rate to Health as readings arrive.")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack {
                Button("Turn On") { Task { await model.enableHealth() } }
                    .buttonStyle(.borderedProminent).tint(.pink)
                    .accessibilityIdentifier("healthOffer")
                Button("Not Now") { healthOfferDismissed = true }
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder private var emptyState: some View {
        switch model.syncState {
        case .syncing:
            ProgressView("Loading readings…")
        case .failed(let message):
            ContentUnavailableView {
                Label("Could Not Load Readings", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await model.sync() } }.buttonStyle(.borderedProminent)
            }
        case .idle:
            ContentUnavailableView(
                "No Readings Yet", systemImage: "scalemass",
                description: Text("Step on the scale. Readings assigned to \(model.person?.name ?? "") appear here.")
            )
        }
    }

    private var weightCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let latest = readings.latest(.weight), let weight = latest.value(.weight) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(formatter.number(weight, .weight))
                            .font(.system(size: 54, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                            .accessibilityIdentifier("latestWeight")
                        Text(formatter.unit == .stones ? "lb" : formatter.unitLabel(.weight))
                            .font(.title2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    Text(latest.date, format: .relative(presentation: .named))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                changes(latest: latest, weight: weight)
            }
            RangePicker(range: $range)
            TrendChart(points: readings.points(.weight, from: range.start()), metric: .weight, formatter: formatter)
        }
        .card()
    }

    @ViewBuilder
    private func changes(latest: StoredReading, weight: Double) -> some View {
        let weights = readings.filter { $0.weight != nil && $0.id != latest.id }
        let previous = weights.first
        let monthAgo = Calendar.current.date(byAdding: .day, value: -30, to: latest.date)
        let baseline = monthAgo.flatMap { cutoff in weights.first { $0.date <= cutoff } }
        HStack(spacing: 8) {
            if let previous, let value = previous.weight {
                ChangeChip(delta: weight - value, caption: "since last", formatter: formatter)
            }
            if let baseline, let value = baseline.weight {
                ChangeChip(delta: weight - value, caption: "in 30 days", formatter: formatter)
            }
        }
    }

    private var metricsGrid: some View {
        let others = Metric.allCases.filter { $0 != .weight && readings.latest($0) != nil }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            ForEach(others) { metric in
                if let latest = readings.latest(metric), let value = latest.value(metric) {
                    NavigationLink(value: metric) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(metric.title, systemImage: metric.symbol)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(metric.tint)
                                .lineLimit(1)
                            Text(formatter.string(value, metric))
                                .font(.title2.weight(.semibold)).fontDesign(.rounded)
                                .foregroundStyle(.primary)
                                .minimumScaleFactor(0.7).lineLimit(1)
                            Text(latest.date, format: .dateTime.day().month())
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card(padding: 14)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct ChangeChip: View {
    let delta: Double
    let caption: LocalizedStringKey
    let formatter: MetricFormatter

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: abs(delta) < 0.02 ? "equal" : (delta < 0 ? "arrow.down.right" : "arrow.up.right"))
                .font(.caption.weight(.bold))
            Text(formatter.change(delta, .weight)).fontWeight(.semibold)
            Text(caption).foregroundStyle(.secondary)
        }
        .font(.footnote)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color(.tertiarySystemFill), in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

/// When the app last heard from the server, or why it could not.
struct SyncStatusView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 4) {
            switch model.syncState {
            case .syncing:
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Syncing…") }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .idle:
                if let lastSync = model.lastSync {
                    Text("Updated \(lastSync, format: .relative(presentation: .named))")
                }
            }
            if let note = model.healthNote {
                Label(note, systemImage: "heart.slash").foregroundStyle(.orange)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
    }
}
