import Foundation
import Testing
@testable import YOWKit

final class StubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (Int, String))?
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        let (status, body) = Self.handler?(request) ?? (500, "")
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

func client(_ handler: @escaping @Sendable (URLRequest) -> (Int, String)) -> APIClient {
    StubProtocol.handler = handler
    StubProtocol.requests = []
    return APIClient(
        configuration: ServerConfiguration(baseURL: URL(string: "https://scale.test")!, password: "synthetic"),
        protocolClasses: [StubProtocol.self]
    )
}

let readingJSON = """
{"id":7,"scale":"Bathroom","meastime":1790000000,"timestamp":"2026-09-21T16:53:20.000Z",
 "time_quality":"trusted","received_at":"2026-09-21T16:53:25.000Z","ordering_time":1790000000,
 "weight_kg":80.25,"metrics":{"weight_kg":80.25,"fat_ratio_pct":21.5,"fat_free_mass_kg":63,
 "heart_rate_bpm":61,"something_new":4},"measures":[],"group":{},"value":80250,"unit":-3,
 "attribution":"auto","candidate_ids":[]}
"""

@Suite(.serialized) struct APIClientTests {
    @Test func registersAndRemovesAPushDevice() async throws {
        let token = String(repeating: "ab", count: 32)
        let enabled = try await client { _ in (200, #"{"push":"enabled"}"#) }
            .registerPushDevice(personID: 17, token: token, topic: "com.example.app", environment: .development)
        #expect(enabled)
        let request = try #require(StubProtocol.requests.first)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path() == "/api/users/17/push-devices/\(token)")
        let unavailable = try await client { _ in (200, #"{"push":"unavailable"}"#) }
            .registerPushDevice(personID: 17, token: token, topic: "com.example.app", environment: .production)
        #expect(!unavailable)
        await #expect(throws: APIError.unsupportedServer) {
            _ = try await client { _ in (404, "Not Found") }
                .registerPushDevice(personID: 17, token: token, topic: "com.example.app", environment: .development)
        }
        try await client { _ in (200, #"{"push":"removed"}"#) }.removePushDevice(personID: 17, token: token)
        #expect(StubProtocol.requests.first?.httpMethod == "DELETE")
    }

    @Test func listsPeopleWithBasicAuth() async throws {
        let api = client { _ in (200, #"{"users":[{"id":1,"name":"Alex","short_name":"ALX"}]}"#) }
        let people = try await api.people()
        #expect(people == [Person(id: 1, name: "Alex", shortName: "ALX")])
        let request = try #require(StubProtocol.requests.first)
        #expect(request.url?.absoluteString == "https://scale.test/api/users")
        let expected = "Basic " + Data("reader:synthetic".utf8).base64EncodedString()
        #expect(request.value(forHTTPHeaderField: "Authorization") == expected)
    }

    @Test func mapsStatusCodes() async {
        await #expect(throws: APIError.unauthorized) { try await client { _ in (401, "") }.people() }
        await #expect(throws: APIError.rateLimited) { try await client { _ in (429, "") }.people() }
        await #expect(throws: APIError.unsupportedServer) { try await client { _ in (404, "") }.people() }
        await #expect(throws: APIError.personNotFound) {
            try await client { _ in (404, "") }.readings(personID: 9)
        }
        await #expect(throws: APIError.invalidData) { try await client { _ in (200, "<html>") }.people() }
    }

    @Test func decodesAReadingAndIgnoresUnknownMetrics() async throws {
        let api = client { _ in (200, #"{"readings":[\#(readingJSON)],"next_cursor":null}"#) }
        let reading = try #require(try await api.readings(personID: 1).readings.first)
        #expect(reading.id == 7)
        #expect(reading.timeTrusted)
        #expect(reading.date == Date(timeIntervalSince1970: 1_790_000_000))
        #expect(reading.metrics == [.weight: 80.25, .fatRatio: 21.5, .fatFreeMass: 63, .heartRate: 61])
    }

    @Test func followsCursorsAndSendsSince() async throws {
        let api = client { request in
            let query = request.url?.query() ?? ""
            let page = query.contains("cursor=") ? #""next_cursor":null"# : #""next_cursor":"1790000000:7""#
            return (200, #"{"readings":[\#(readingJSON)],\#(page)}"#)
        }
        let all = try await api.allReadings(personID: 1, since: Date(timeIntervalSince1970: 1_790_000_000))
        #expect(all.count == 2)
        let queries = StubProtocol.requests.compactMap { $0.url?.query() }
        #expect(queries.count == 2)
        #expect(queries[0].contains("since=2026-09-21"))
        #expect(queries[1].contains("cursor=1790000000:7"))
    }
}

struct PlanningTests {
    let reading = Reading(
        id: 7, scale: "Bathroom", date: Date(timeIntervalSince1970: 1_790_000_000), timeTrusted: true,
        metrics: [.weight: 80.25, .fatRatio: 21.5, .fatFreeMass: 63, .heartRate: 61, .boneMass: 3.1]
    )

    @Test func addressParsing() throws {
        #expect(try ServerAddress.parse(" 192.168.1.5 ").absoluteString == "https://192.168.1.5")
        #expect(try ServerAddress.parse("http://nas.local:8080/").absoluteString == "http://nas.local:8080")
        #expect(throws: ServerAddress.Problem.empty) { try ServerAddress.parse("  ") }
        #expect(throws: ServerAddress.Problem.unsupportedScheme) { try ServerAddress.parse("ftp://host") }
        #expect(throws: ServerAddress.Problem.hasPath) { try ServerAddress.parse("https://host/api") }
        #expect(throws: ServerAddress.Problem.hasCredentials) { try ServerAddress.parse("https://a:b@host") }
    }

    @Test func samplesUseHealthUnitsAndStableIdentifiers() {
        let namespace = HealthPlan.namespace(server: URL(string: "https://Scale.test:8443")!, personID: 1)
        let samples = HealthPlan.samples(for: reading, quantities: Set(HealthQuantity.allCases), namespace: namespace)
        #expect(samples.map(\.quantity) == [.bodyMass, .bodyFatPercentage, .leanBodyMass, .heartRate])
        #expect(samples.map(\.value) == [80.25, 0.215, 63, 61])
        #expect(samples[0].syncIdentifier == "yourownweigh/scale.test:8443/1/7/bodyMass")
    }

    @Test func onlyChosenQuantitiesAndTrustedTimes() {
        #expect(HealthPlan.samples(for: reading, quantities: [.bodyMass], namespace: "n").count == 1)
        let untrusted = Reading(id: 8, scale: "", date: .now, timeTrusted: false, metrics: [.weight: 80])
        #expect(HealthPlan.samples(for: untrusted, quantities: [.bodyMass], namespace: "n").isEmpty)
        let absurd = Reading(id: 9, scale: "", date: .now, timeTrusted: true, metrics: [.weight: 0, .fatRatio: 140])
        #expect(HealthPlan.samples(for: absurd, quantities: Set(HealthQuantity.allCases), namespace: "n").isEmpty)
    }

    @Test func removalIsJudgedOnlyInsideTheFetchedWindow() {
        let old = Date(timeIntervalSince1970: 1_000), recent = Date(timeIntervalSince1970: 9_000)
        let local = [(id: 1, date: old), (id: 2, date: recent), (id: 3, date: recent)]
        let fetched = [Reading(id: 3, scale: "", date: recent, timeTrusted: true, metrics: [:])]
        #expect(Reconciliation.removedIDs(local: local, fetched: fetched, windowStart: Date(timeIntervalSince1970: 5_000)) == [2])
        #expect(Reconciliation.removedIDs(local: local, fetched: fetched, windowStart: nil) == [1, 2])
    }

    @Test func certificateParsingRejectsJunk() {
        #expect(TrustedCertificate.parse(Data("not a certificate".utf8)).isEmpty)
        #expect(TrustedCertificate.parse(Data("-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----".utf8)).isEmpty)
    }
}
