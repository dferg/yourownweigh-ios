import Foundation

/// The Apple Health types a reading can be written to. Health has no type for
/// muscle, water or bone mass, or the vascular metrics.
public enum HealthQuantity: String, CaseIterable, Codable, Sendable, Identifiable {
    case bodyMass, bodyFatPercentage, leanBodyMass, heartRate

    public var id: String { rawValue }

    public var metric: Metric {
        switch self {
        case .bodyMass: .weight
        case .bodyFatPercentage: .fatRatio
        case .leanBodyMass: .fatFreeMass
        case .heartRate: .heartRate
        }
    }
}

/// A value ready for Health: kilograms, a 0–1 fraction, or beats per minute.
public struct HealthSample: Sendable, Equatable {
    public let quantity: HealthQuantity
    public let value: Double
    public let date: Date
    public let readingID: Int
    /// Stable per server, person, reading and type, so writing twice cannot duplicate.
    public let syncIdentifier: String
}

public enum HealthPlan {
    public static func namespace(server: URL, personID: Int) -> String {
        let host = server.host()?.lowercased() ?? "server"
        let port = server.port.map { ":\($0)" } ?? ""
        return "yourownweigh/\(host)\(port)/\(personID)"
    }

    public static func syncIdentifier(namespace: String, readingID: Int, quantity: HealthQuantity) -> String {
        "\(namespace)/\(readingID)/\(quantity.rawValue)"
    }

    /// The samples to write for one reading. Readings whose time came from the
    /// server rather than the scale are left out: Health needs the real moment.
    public static func samples(
        for reading: Reading, quantities: Set<HealthQuantity>, namespace: String
    ) -> [HealthSample] {
        guard reading.timeTrusted else { return [] }
        return HealthQuantity.allCases.compactMap { quantity in
            guard quantities.contains(quantity), let raw = reading.metrics[quantity.metric] else { return nil }
            let value: Double
            switch quantity {
            case .bodyMass, .leanBodyMass:
                guard raw > 0, raw < 500 else { return nil }
                value = raw
            case .bodyFatPercentage:
                guard raw > 0, raw < 100 else { return nil }
                value = raw / 100
            case .heartRate:
                guard raw > 0, raw < 300 else { return nil }
                value = raw
            }
            return HealthSample(
                quantity: quantity, value: value, date: reading.date, readingID: reading.id,
                syncIdentifier: syncIdentifier(namespace: namespace, readingID: reading.id, quantity: quantity)
            )
        }
    }
}

public enum Reconciliation {
    /// IDs held locally that the server no longer returns for this person
    /// (deleted, or reassigned to someone else). Only readings inside the fetched
    /// window can be judged; `windowStart` nil means all history was fetched.
    public static func removedIDs(
        local: [(id: Int, date: Date)], fetched: [Reading], windowStart: Date?
    ) -> Set<Int> {
        let present = Set(fetched.map(\.id))
        return Set(local.lazy.filter { item in
            !present.contains(item.id) && (windowStart.map { item.date >= $0 } ?? true)
        }.map(\.id))
    }
}
