import OSLog
import BackgroundTasks
import Foundation
import HealthKit
import Observation
import SwiftData
import YOWKit

@MainActor
@Observable
final class AppModel {
    enum SyncState: Equatable {
        case idle, syncing
        case failed(String)
    }

    static let refreshTaskIdentifier = "yourownweigh.refresh"
    /// One instance for the app, background refresh and Shortcuts, so they share a store.
    static let shared = AppModel()

    let container: ModelContainer
    let health = HealthExporter()

    private(set) var server: URL?
    private(set) var person: Person?
    private(set) var certificates: [TrustedCertificate] = []
    private(set) var lastSync: Date?
    private(set) var syncState = SyncState.idle
    /// Why some readings are not in Health yet, when there is a reason to show.
    private(set) var healthNote: String?
    private(set) var pushState = PushState.unknown
    @ObservationIgnored private var pushToken: String?

    var unit: WeightUnit { didSet { defaults.set(unit.rawValue, forKey: Key.unit) } }
    var healthEnabled: Bool { didSet { defaults.set(healthEnabled, forKey: Key.healthEnabled) } }
    var healthQuantities: Set<HealthQuantity> {
        didSet { defaults.set(healthQuantities.map(\.rawValue).sorted(), forKey: Key.healthQuantities) }
    }

    var isConfigured: Bool { server != nil && person != nil }
    var formatter: MetricFormatter { MetricFormatter(unit) }

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let server = "server", personID = "personID", personName = "personName"
        static let personShortName = "personShortName", certificates = "certificates"
        static let lastSync = "lastSync", unit = "unit", healthEnabled = "healthEnabled"
        static let healthQuantities = "healthQuantities"
    }

    init(defaults: UserDefaults = .standard, inMemory: Bool = false) {
        self.defaults = defaults
        do {
            container = try ModelContainer(
                for: StoredReading.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: inMemory)
            )
        } catch {
            fatalError("The reading store could not be opened: \(error)")
        }
        unit = defaults.string(forKey: Key.unit).flatMap(WeightUnit.init(rawValue:)) ?? .automatic
        healthEnabled = defaults.bool(forKey: Key.healthEnabled)
        healthQuantities = Set(
            (defaults.stringArray(forKey: Key.healthQuantities) ?? HealthQuantity.allCases.map(\.rawValue))
                .compactMap(HealthQuantity.init(rawValue:))
        )
        server = defaults.url(forKey: Key.server)
        if defaults.object(forKey: Key.personID) != nil {
            person = Person(
                id: defaults.integer(forKey: Key.personID),
                name: defaults.string(forKey: Key.personName) ?? "",
                shortName: defaults.string(forKey: Key.personShortName) ?? ""
            )
        }
        certificates = (defaults.array(forKey: Key.certificates) as? [Data] ?? [])
            .compactMap(TrustedCertificate.init(der:))
        lastSync = defaults.object(forKey: Key.lastSync) as? Date
    }

    // MARK: Connection

    /// Checks an address and password and returns the people on that server.
    func people(at server: URL, password: String, certificates: [TrustedCertificate]) async throws(APIError) -> [Person] {
        try await APIClient(configuration: ServerConfiguration(
            baseURL: server, password: password, trustedRoots: certificates.map(\.der)
        )).people()
    }

    /// Saves a checked connection and starts fresh for the chosen person.
    func connect(server: URL, password: String, certificates: [TrustedCertificate], person: Person) {
        if let old = self.server, old != server { Keychain.removePassword(for: old) }
        let changed = self.server != server || self.person?.id != person.id
        Keychain.setPassword(password, for: server)
        self.server = server
        self.person = person
        self.certificates = certificates
        defaults.set(server, forKey: Key.server)
        defaults.set(person.id, forKey: Key.personID)
        defaults.set(person.name, forKey: Key.personName)
        defaults.set(person.shortName, forKey: Key.personShortName)
        defaults.set(certificates.map(\.der), forKey: Key.certificates)
        if changed { clearStore() }
        Task { await sync(full: true) }
        Task { await registerForPush() }
    }

    /// Forgets the server and the cached readings. Health data stays where it is.
    func disconnect() {
        if let server, let person, let pushToken, let password = Keychain.password(for: server) {
            let client = APIClient(configuration: ServerConfiguration(
                baseURL: server, password: password, trustedRoots: certificates.map(\.der)
            ))
            Task { try? await client.removePushDevice(personID: person.id, token: pushToken) }
        }
        pushState = .unknown
        if let server { Keychain.removePassword(for: server) }
        server = nil
        person = nil
        certificates = []
        syncState = .idle
        healthNote = nil
        for key in [Key.server, Key.personID, Key.personName, Key.personShortName, Key.certificates, Key.lastSync] {
            defaults.removeObject(forKey: key)
        }
        clearStore()
    }

    private func clearStore() {
        try? container.mainContext.delete(model: StoredReading.self)
        try? container.mainContext.save()
        lastSync = nil
        defaults.removeObject(forKey: Key.lastSync)
    }

    // MARK: Sync

    /// Fetches new readings, drops ones the server no longer has, and writes to Health.
    /// A normal sync re-reads the last two weeks; `full` re-reads everything.
    func sync(full: Bool = false) async {
        guard let server, let person, syncState != .syncing else { return }
        guard let password = Keychain.password(for: server) else {
            syncState = .failed(String(localized: "The password is missing. Connect again in Settings."))
            return
        }
        syncState = .syncing
        let client = APIClient(configuration: ServerConfiguration(
            baseURL: server, password: password, trustedRoots: certificates.map(\.der)
        ))
        let context = container.mainContext
        do {
            let stored = try context.fetch(FetchDescriptor<StoredReading>())
            let newest = stored.map(\.date).max()
            let since = full ? nil : newest.map { APIClient.startOfUTCDay($0.addingTimeInterval(-14 * 86_400)) }
            let fetched = try await client.allReadings(personID: person.id, since: since)
            guard self.server == server, self.person?.id == person.id else {
                syncState = .idle
                return
            }

            var byID = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for reading in fetched {
                if let existing = byID[reading.id] {
                    existing.update(from: reading)
                } else {
                    let new = StoredReading(reading)
                    context.insert(new)
                    byID[reading.id] = new
                }
            }
            let removed = Reconciliation.removedIDs(
                local: stored.map { (id: $0.id, date: $0.date) }, fetched: fetched, windowStart: since
            )
            let gone = stored.filter { removed.contains($0.id) }
            await removeFromHealth(gone, server: server, person: person)
            gone.forEach(context.delete)
            try context.save()

            await exportToHealth()
            lastSync = .now
            defaults.set(lastSync, forKey: Key.lastSync)
            syncState = .idle
        } catch let error as APIError {
            syncState = .failed(error.message)
        } catch {
            syncState = .failed(error.localizedDescription)
        }
    }

    // MARK: Apple Health

    /// Asks for permission for the chosen types, then writes anything pending.
    func enableHealth() async {
        guard HealthExporter.isAvailable else {
            healthNote = String(localized: "Apple Health is not available on this device.")
            healthEnabled = false
            return
        }
        do {
            try await health.requestAccess(healthQuantities)
            healthEnabled = true
            await exportToHealth()
        } catch {
            healthEnabled = false
            healthNote = error.localizedDescription
        }
    }

    func exportToHealth() async {
        guard healthEnabled, HealthExporter.isAvailable, let server, let person else {
            healthNote = nil
            return
        }
        let writable = healthQuantities.filter(health.canWrite)
        let refused = healthQuantities.subtracting(writable)
        let namespace = HealthPlan.namespace(server: server, personID: person.id)
        let context = container.mainContext
        do {
            let stored = try context.fetch(FetchDescriptor<StoredReading>(
                predicate: #Predicate { $0.timeTrusted }
            ))
            var pending: [(StoredReading, [HealthSample])] = []
            for item in stored {
                let wanted = writable.subtracting(item.exported.compactMap(HealthQuantity.init(rawValue:)))
                guard !wanted.isEmpty else { continue }
                let samples = HealthPlan.samples(for: item.reading, quantities: wanted, namespace: namespace)
                if !samples.isEmpty { pending.append((item, samples)) }
            }
            var start = 0
            while start < pending.count {
                let batch = pending[start..<min(start + 200, pending.count)]
                try await health.save(batch.flatMap(\.1))
                for (item, samples) in batch {
                    item.exported = Array(Set(item.exported).union(samples.map(\.quantity.rawValue))).sorted()
                }
                try context.save()
                start += 200
            }
            healthNote = refused.isEmpty ? nil : String(
                localized: "Health access is off for \(refused.map(\.title).sorted().formatted(.list(type: .and))). Turn it on in the Health app under Sharing › Apps."
            )
        } catch let error as HKError where error.code == .errorDatabaseInaccessible {
            // The phone is locked; Health cannot be written until it is unlocked.
            healthNote = String(localized: "Some readings are waiting for the phone to be unlocked.")
        } catch {
            healthNote = error.localizedDescription
        }
    }

    /// Deletes every sample this app wrote and forgets what was exported.
    func removeEverythingFromHealth() async -> Result<Int, Error> {
        do {
            let count = try await health.deleteEverything()
            let context = container.mainContext
            for item in try context.fetch(FetchDescriptor<StoredReading>()) where !item.exported.isEmpty {
                item.exported = []
            }
            try context.save()
            healthEnabled = false
            healthNote = nil
            return .success(count)
        } catch {
            return .failure(error)
        }
    }

    private func removeFromHealth(_ readings: [StoredReading], server: URL, person: Person) async {
        guard HealthExporter.isAvailable else { return }
        let namespace = HealthPlan.namespace(server: server, personID: person.id)
        for quantity in HealthQuantity.allCases {
            let identifiers = readings.filter { $0.exported.contains(quantity.rawValue) }.map {
                HealthPlan.syncIdentifier(namespace: namespace, readingID: $0.id, quantity: quantity)
            }
            try? await health.delete(identifiers, of: quantity)
        }
    }

    // MARK: Push wake-up

    func pushTokenChanged(_ token: String?) async {
        pushToken = token
        if token == nil { pushState = .deviceUnavailable }
        await registerForPush()
    }

    /// Tells the server where to send the wake-up. Repeated on every launch and
    /// after connecting: the server forgets devices it has not heard from.
    func registerForPush() async {
        guard let server, let person, let pushToken, let topic = Bundle.main.bundleIdentifier,
              let password = Keychain.password(for: server) else { return }
        let client = APIClient(configuration: ServerConfiguration(
            baseURL: server, password: password, trustedRoots: certificates.map(\.der)
        ))
        do {
            let enabled = try await client.registerPushDevice(
                personID: person.id, token: pushToken, topic: topic, environment: .current
            )
            pushState = enabled ? .enabled : .serverHasNoKey
        } catch {
            Logger(subsystem: "yourownweigh", category: "push")
                .error("Push registration failed: \(String(describing: error), privacy: .public)")
            switch error {
            // An older server answers this path with "not found" or its login redirect.
            case .unsupportedServer, .unexpectedResponse: pushState = .serverUnsupported
            default: pushState = .failed(error.message)
            }
        }
    }

    // MARK: Background refresh

    func scheduleBackgroundRefresh() {
        guard isConfigured else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        if #available(iOS 27.0, *) {
            Task { try? await BGTaskScheduler.shared.submitTaskRequest(request) }
        } else {
            try? BGTaskScheduler.shared.submit(request)
        }
    }

    func backgroundRefresh() async {
        scheduleBackgroundRefresh()
        await sync()
    }
}

extension APIError {
    var message: String {
        switch self {
        case .unauthorized: String(localized: "The server refused the Sync API password.")
        case .rateLimited: String(localized: "Too many wrong passwords. The server is refusing attempts for a while.")
        case .unsupportedServer: String(localized: "This server is too old for the app: it cannot list its people.")
        case .personNotFound: String(localized: "This person is no longer on the server.")
        case .untrustedCertificate: String(localized: "The server's certificate is not trusted. If the server uses a private certificate, add its certificate authority.")
        case .unreachable(let detail): detail
        case .unexpectedResponse(let status): String(localized: "The server answered with an error (\(status)).")
        case .invalidData: String(localized: "The answer did not look like a YourOwnWeigh server.")
        }
    }
}
