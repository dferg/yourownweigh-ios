import Foundation
import SwiftData
import YOWKit

/// A reading cached on the phone, so the app opens instantly and works offline.
@Model
final class StoredReading {
    @Attribute(.unique) var id: Int
    var date: Date
    var timeTrusted: Bool
    var scale: String
    /// Metric values keyed by the server's metric name.
    var values: [String: Double]
    var weight: Double?
    /// `HealthQuantity` names already written to Apple Health.
    var exported: [String]

    init(_ reading: Reading) {
        id = reading.id
        date = reading.date
        timeTrusted = reading.timeTrusted
        scale = reading.scale
        values = Self.values(of: reading)
        weight = reading.metrics[.weight]
        exported = []
    }

    func update(from reading: Reading) {
        let incoming = Self.values(of: reading)
        guard date != reading.date || timeTrusted != reading.timeTrusted || scale != reading.scale
            || values != incoming else { return }
        date = reading.date
        timeTrusted = reading.timeTrusted
        scale = reading.scale
        values = incoming
        weight = reading.metrics[.weight]
    }

    func value(_ metric: Metric) -> Double? { values[metric.rawValue] }

    var metrics: [Metric] { Metric.allCases.filter { values[$0.rawValue] != nil } }

    var reading: Reading {
        var known: [Metric: Double] = [:]
        for metric in Metric.allCases { known[metric] = values[metric.rawValue] }
        return Reading(id: id, scale: scale, date: date, timeTrusted: timeTrusted, metrics: known)
    }

    private static func values(of reading: Reading) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: reading.metrics.map { ($0.key.rawValue, $0.value) })
    }
}
