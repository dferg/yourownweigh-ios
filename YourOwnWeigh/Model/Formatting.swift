import SwiftUI
import YOWKit

enum WeightUnit: String, CaseIterable, Identifiable {
    case automatic, kilograms, pounds, stones

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .automatic: "Automatic"
        case .kilograms: "Kilograms"
        case .pounds: "Pounds"
        case .stones: "Stones and pounds"
        }
    }

    var resolved: WeightUnit {
        guard self == .automatic else { return self }
        switch Locale.current.measurementSystem {
        case .us: return .pounds
        case .uk: return .stones
        default: return .kilograms
        }
    }
}

extension Metric {
    var title: String {
        switch self {
        case .weight: String(localized: "Weight")
        case .fatRatio: String(localized: "Body Fat")
        case .fatMass: String(localized: "Fat Mass")
        case .fatFreeMass: String(localized: "Lean Mass")
        case .muscleMass: String(localized: "Muscle Mass")
        case .waterMass: String(localized: "Water")
        case .boneMass: String(localized: "Bone Mass")
        case .heartRate: String(localized: "Heart Rate")
        case .visceralFat: String(localized: "Visceral Fat")
        case .basalMetabolicRate: String(localized: "Basal Metabolic Rate")
        case .metabolicAge: String(localized: "Metabolic Age")
        case .pulseWaveVelocity: String(localized: "Pulse Wave Velocity")
        case .vascularAge: String(localized: "Vascular Age")
        }
    }

    var symbol: String {
        switch self {
        case .weight: "scalemass.fill"
        case .fatRatio: "percent"
        case .fatMass: "drop.halffull"
        case .fatFreeMass: "figure.arms.open"
        case .muscleMass: "figure.strengthtraining.traditional"
        case .waterMass: "drop.fill"
        case .boneMass: "figure.stand"
        case .heartRate: "heart.fill"
        case .visceralFat: "circle.hexagongrid.fill"
        case .basalMetabolicRate: "flame.fill"
        case .metabolicAge: "hourglass"
        case .pulseWaveVelocity: "waveform.path.ecg"
        case .vascularAge: "heart.text.square.fill"
        }
    }

    var tint: Color {
        switch self {
        case .weight: .indigo
        case .fatRatio, .fatMass, .visceralFat: .orange
        case .fatFreeMass, .muscleMass: .green
        case .waterMass: .cyan
        case .boneMass: .brown
        case .heartRate, .pulseWaveVelocity, .vascularAge: .red
        case .basalMetabolicRate, .metabolicAge: .pink
        }
    }
}

/// Turns stored values (always kilograms for mass) into what the person reads.
struct MetricFormatter {
    let unit: WeightUnit

    init(_ unit: WeightUnit) {
        self.unit = unit.resolved
    }

    /// The number plotted on a chart axis.
    func plotted(_ value: Double, _ metric: Metric) -> Double {
        guard metric.kind == .mass else { return value }
        switch unit {
        case .pounds: return value * 2.204_622_621_8
        case .stones: return value * 2.204_622_621_8 / 14
        default: return value
        }
    }

    func unitLabel(_ metric: Metric) -> String {
        switch metric.kind {
        case .mass:
            switch unit {
            case .pounds: "lb"
            case .stones: "st"
            default: "kg"
            }
        case .percent: "%"
        case .beatsPerMinute: String(localized: "bpm")
        case .index: ""
        case .kilocaloriesPerDay: String(localized: "kcal/day")
        case .years: String(localized: "years")
        case .metresPerSecond: "m/s"
        }
    }

    /// The value without its unit, for large displays.
    func number(_ value: Double, _ metric: Metric) -> String {
        switch metric.kind {
        case .mass:
            if unit == .stones {
                let pounds = value * 2.204_622_621_8
                var stones = (pounds / 14).rounded(.down)
                var rest = (pounds - stones * 14).rounded()
                if rest == 14 { stones += 1; rest = 0 }
                return "\(stones.formatted(.number.precision(.fractionLength(0)))) st \(rest.formatted(.number.precision(.fractionLength(0))))"
            }
            return plotted(value, metric).formatted(.number.precision(.fractionLength(1)))
        case .percent, .metresPerSecond, .index:
            return value.formatted(.number.precision(.fractionLength(0...1)))
        case .beatsPerMinute, .kilocaloriesPerDay, .years:
            return value.formatted(.number.precision(.fractionLength(0)))
        }
    }

    func string(_ value: Double, _ metric: Metric) -> String {
        if metric.kind == .mass, unit == .stones { return number(value, metric) + " lb" }
        let label = unitLabel(metric)
        guard !label.isEmpty else { return number(value, metric) }
        return metric.kind == .percent ? number(value, metric) + label : number(value, metric) + " " + label
    }

    /// A signed change, such as "−0.4 kg".
    func change(_ delta: Double, _ metric: Metric) -> String {
        let shown = metric.kind == .mass
            ? delta * (unit == .kilograms ? 1 : 2.204_622_621_8)
            : delta
        let label = metric.kind == .mass ? (unit == .kilograms ? "kg" : "lb") : unitLabel(metric)
        let number = shown.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false)))
        return label.isEmpty ? number : (metric.kind == .percent ? number + label : number + " " + label)
    }
}
