import HealthKit
import YOWKit

extension HealthQuantity {
    var type: HKQuantityType {
        switch self {
        case .bodyMass: HKQuantityType(.bodyMass)
        case .bodyFatPercentage: HKQuantityType(.bodyFatPercentage)
        case .leanBodyMass: HKQuantityType(.leanBodyMass)
        case .heartRate: HKQuantityType(.heartRate)
        }
    }

    var unit: HKUnit {
        switch self {
        case .bodyMass, .leanBodyMass: .gramUnit(with: .kilo)
        case .bodyFatPercentage: .percent()
        case .heartRate: .count().unitDivided(by: .minute())
        }
    }

    var title: String {
        switch self {
        case .bodyMass: String(localized: "Weight")
        case .bodyFatPercentage: String(localized: "Body Fat Percentage")
        case .leanBodyMass: String(localized: "Lean Body Mass")
        case .heartRate: String(localized: "Heart Rate")
        }
    }
}

/// Writes samples to Apple Health. The app asks for write access only; it never
/// reads health data.
struct HealthExporter: Sendable {
    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private let store = HKHealthStore()

    func canWrite(_ quantity: HealthQuantity) -> Bool {
        store.authorizationStatus(for: quantity.type) == .sharingAuthorized
    }

    func isDenied(_ quantity: HealthQuantity) -> Bool {
        store.authorizationStatus(for: quantity.type) == .sharingDenied
    }

    func requestAccess(_ quantities: Set<HealthQuantity>) async throws {
        guard !quantities.isEmpty else { return }
        try await store.requestAuthorization(toShare: Set(quantities.map(\.type)), read: [])
    }

    /// Saving is idempotent: Health keeps one object per sync identifier.
    func save(_ samples: [HealthSample]) async throws {
        guard !samples.isEmpty else { return }
        let objects = samples.map { sample in
            HKQuantitySample(
                type: sample.quantity.type,
                quantity: HKQuantity(unit: sample.quantity.unit, doubleValue: sample.value),
                start: sample.date, end: sample.date,
                metadata: [
                    HKMetadataKeySyncIdentifier: sample.syncIdentifier,
                    HKMetadataKeySyncVersion: 1,
                    HKMetadataKeyWasUserEntered: false,
                ]
            )
        }
        try await store.save(objects)
    }

    /// Removes this app's samples with the given sync identifiers.
    func delete(_ identifiers: [String], of quantity: HealthQuantity) async throws {
        guard !identifiers.isEmpty, canWrite(quantity) else { return }
        let predicate = HKQuery.predicateForObjects(
            withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: identifiers
        )
        _ = try await store.deleteObjects(of: quantity.type, predicate: predicate)
    }

    /// Removes everything this app ever wrote. Returns how many samples went.
    func deleteEverything() async throws -> Int {
        var count = 0
        for quantity in HealthQuantity.allCases where canWrite(quantity) {
            let predicate = HKQuery.predicateForObjects(from: HKSource.default())
            count += try await store.deleteObjects(of: quantity.type, predicate: predicate)
        }
        return count
    }
}
