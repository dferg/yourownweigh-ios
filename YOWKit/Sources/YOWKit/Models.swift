import Foundation

/// A whole-body metric the server names in a reading's `metrics` object.
public enum Metric: String, CaseIterable, Codable, Sendable, Identifiable {
    case weight = "weight_kg"
    case fatRatio = "fat_ratio_pct"
    case fatMass = "fat_mass_kg"
    case fatFreeMass = "fat_free_mass_kg"
    case muscleMass = "muscle_mass_kg"
    case waterMass = "water_mass_kg"
    case boneMass = "bone_mass_kg"
    case heartRate = "heart_rate_bpm"
    case visceralFat = "visceral_fat_index"
    case basalMetabolicRate = "basal_metabolic_rate_kcal"
    case metabolicAge = "metabolic_age_years"
    case pulseWaveVelocity = "pulse_wave_velocity_mps"
    case vascularAge = "vascular_age_years"

    public enum Kind: Sendable { case mass, percent, beatsPerMinute, index, kilocaloriesPerDay, years, metresPerSecond }

    public var id: String { rawValue }

    public var kind: Kind {
        switch self {
        case .weight, .fatMass, .fatFreeMass, .muscleMass, .waterMass, .boneMass: .mass
        case .fatRatio: .percent
        case .heartRate: .beatsPerMinute
        case .visceralFat: .index
        case .basalMetabolicRate: .kilocaloriesPerDay
        case .metabolicAge, .vascularAge: .years
        case .pulseWaveVelocity: .metresPerSecond
        }
    }
}

public struct Person: Codable, Sendable, Identifiable, Hashable {
    public let id: Int
    public let name: String
    public let shortName: String

    public init(id: Int, name: String, shortName: String) {
        self.id = id
        self.name = name
        self.shortName = shortName
    }

    enum CodingKeys: String, CodingKey {
        case id, name
        case shortName = "short_name"
    }
}

/// One measurement group. A weigh-in can produce several (weight and a separate
/// heart-rate group), so no metric is guaranteed to be present.
public struct Reading: Sendable, Identifiable, Equatable {
    public let id: Int
    public let scale: String
    /// When the measurement was taken; the time the server received it if the
    /// scale's clock was not trusted.
    public let date: Date
    public let timeTrusted: Bool
    public let metrics: [Metric: Double]

    public init(id: Int, scale: String, date: Date, timeTrusted: Bool, metrics: [Metric: Double]) {
        self.id = id
        self.scale = scale
        self.date = date
        self.timeTrusted = timeTrusted
        self.metrics = metrics
    }
}

extension Reading: Decodable {
    enum CodingKeys: String, CodingKey {
        case id, scale, metrics
        case orderingTime = "ordering_time"
        case timeQuality = "time_quality"
        case weight = "weight_kg"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        scale = try c.decodeIfPresent(String.self, forKey: .scale) ?? ""
        date = Date(timeIntervalSince1970: try c.decode(Double.self, forKey: .orderingTime))
        timeTrusted = try c.decodeIfPresent(String.self, forKey: .timeQuality) == "trusted"
        // Keys this version does not know are ignored, so a newer server still works.
        let named = try c.decodeIfPresent([String: Double].self, forKey: .metrics) ?? [:]
        var known: [Metric: Double] = [:]
        for (key, value) in named where value.isFinite {
            if let metric = Metric(rawValue: key) { known[metric] = value }
        }
        if known[.weight] == nil, let weight = try c.decodeIfPresent(Double.self, forKey: .weight) {
            known[.weight] = weight
        }
        metrics = known
    }
}

public struct ReadingsPage: Decodable, Sendable {
    public let readings: [Reading]
    public let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case readings
        case nextCursor = "next_cursor"
    }
}

struct PeopleResponse: Decodable {
    let users: [Person]
}
