import Foundation
import Security

public struct ServerConfiguration: Sendable, Equatable {
    public var baseURL: URL
    public var password: String
    /// Extra certificate authorities to accept, DER encoded. System roots always count.
    public var trustedRoots: [Data]

    public init(baseURL: URL, password: String, trustedRoots: [Data] = []) {
        self.baseURL = baseURL
        self.password = password
        self.trustedRoots = trustedRoots
    }
}

public enum APIError: Error, Equatable, Sendable {
    /// The Sync API password was refused.
    case unauthorized
    /// Too many wrong passwords; the server is refusing attempts for a while.
    case rateLimited
    /// The server has no `GET /api/users`: it is older than the app needs.
    case unsupportedServer
    /// The person no longer exists on the server.
    case personNotFound
    /// The server's certificate is not trusted by the system or by an added authority.
    case untrustedCertificate
    case unreachable(String)
    case unexpectedResponse(Int)
    case invalidData
}

/// Read-only client for YourOwnWeigh's Readings API.
public enum PushEnvironment: String, Sendable {
    case development, production
}

private struct PushReply: Decodable {
    let push: String
}

public struct APIClient: Sendable {
    public static let username = "reader"

    private let configuration: ServerConfiguration
    private let session: URLSession

    public init(configuration: ServerConfiguration, protocolClasses: [AnyClass]? = nil) {
        self.configuration = configuration
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 20
        settings.timeoutIntervalForResource = 120
        settings.httpCookieStorage = nil
        settings.urlCache = nil
        settings.requestCachePolicy = .reloadIgnoringLocalCacheData
        settings.waitsForConnectivity = false
        if let protocolClasses { settings.protocolClasses = protocolClasses }
        session = URLSession(
            configuration: settings,
            delegate: SessionDelegate(trustedRoots: configuration.trustedRoots),
            delegateQueue: nil
        )
    }

    public func people() async throws(APIError) -> [Person] {
        do {
            return try await get("/api/users", as: PeopleResponse.self).users
        } catch {
            switch error {
            case .notFound: throw .unsupportedServer
            case .api(let error): throw error
            }
        }
    }

    /// Asks the server to wake this device when the person has a new reading.
    /// Returns false when the server keeps the registration but has no push key.
    /// Servers without the push feature throw `.unsupportedServer`.
    public func registerPushDevice(
        personID: Int, token: String, topic: String, environment: PushEnvironment
    ) async throws(APIError) -> Bool {
        let body = try? JSONEncoder().encode(["topic": topic, "environment": environment.rawValue])
        do {
            return try await send(
                "PUT", "/api/users/\(personID)/push-devices/\(token)", body: body, as: PushReply.self
            ).push == "enabled"
        } catch {
            switch error {
            case .notFound: throw .unsupportedServer
            case .api(let error): throw error
            }
        }
    }

    public func removePushDevice(personID: Int, token: String) async throws(APIError) {
        do {
            _ = try await send("DELETE", "/api/users/\(personID)/push-devices/\(token)", as: PushReply.self)
        } catch {
            switch error {
            case .notFound: return
            case .api(let error): throw error
            }
        }
    }

    /// One page of a person's measurement groups, newest first.
    /// `since` is inclusive and has day resolution (UTC), as the server defines it.
    public func readings(
        personID: Int, since: Date? = nil, cursor: String? = nil, limit: Int = 1000
    ) async throws(APIError) -> ReadingsPage {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let since { query.append(URLQueryItem(name: "since", value: Self.day(since))) }
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        do {
            return try await get("/api/users/\(personID)/readings", query: query, as: ReadingsPage.self)
        } catch {
            switch error {
            case .notFound: throw .personNotFound
            case .api(let error): throw error
            }
        }
    }

    /// Every measurement group since `since` (all history when nil), newest first.
    public func allReadings(personID: Int, since: Date? = nil) async throws(APIError) -> [Reading] {
        var all: [Reading] = []
        var cursor: String?
        var pages = 0
        repeat {
            let page = try await readings(personID: personID, since: since, cursor: cursor)
            all.append(contentsOf: page.readings)
            cursor = page.nextCursor
            pages += 1
        } while cursor != nil && pages < 500
        return all
    }

    /// The UTC day the server's `since` filter starts from for a given moment.
    public static func startOfUTCDay(_ date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.startOfDay(for: date)
    }

    static func day(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().dateSeparator(.dash))
    }

    private enum Failure: Error {
        case notFound
        case api(APIError)
    }

    private func get<T: Decodable>(
        _ path: String, query: [URLQueryItem] = [], as type: T.Type
    ) async throws(Failure) -> T {
        try await send("GET", path, query: query, as: type)
    }

    private func send<T: Decodable>(
        _ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil, as type: T.Type
    ) async throws(Failure) -> T {
        guard var parts = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            throw .api(.invalidData)
        }
        parts.path = path
        parts.queryItems = query.isEmpty ? nil : query
        guard let url = parts.url else { throw .api(.invalidData) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let credentials = Data("\(Self.username):\(configuration.password)".utf8).base64EncodedString()
        request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
                 .serverCertificateHasBadDate, .serverCertificateNotYetValid, .secureConnectionFailed:
                throw .api(.untrustedCertificate)
            default:
                throw .api(.unreachable(error.localizedDescription))
            }
        } catch {
            throw .api(.unreachable(error.localizedDescription))
        }
        guard let http = response as? HTTPURLResponse else { throw .api(.invalidData) }
        switch http.statusCode {
        case 200: break
        case 401: throw .api(.unauthorized)
        case 429: throw .api(.rateLimited)
        case 404: throw .notFound
        default: throw .api(.unexpectedResponse(http.statusCode))
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw .api(.invalidData)
        }
    }
}

/// Accepts the user's added certificate authorities and never follows a redirect,
/// so the password is not sent anywhere but the configured server.
private final class SessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    private let trustedRoots: [Data]

    init(trustedRoots: [Data]) {
        self.trustedRoots = trustedRoots
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }

    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust, !trustedRoots.isEmpty
        else { return (.performDefaultHandling, nil) }
        let anchors = trustedRoots.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
        // The host name is still checked: only the set of accepted authorities grows.
        SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, challenge.protectionSpace.host as CFString))
        SecTrustSetAnchorCertificates(trust, anchors as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, false)
        return SecTrustEvaluateWithError(trust, nil)
            ? (.useCredential, URLCredential(trust: trust))
            : (.cancelAuthenticationChallenge, nil)
    }
}
