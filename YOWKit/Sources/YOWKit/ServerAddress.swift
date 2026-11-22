import Foundation

public enum ServerAddress {
    public enum Problem: Error, Equatable { case empty, invalid, unsupportedScheme, hasPath, hasCredentials }

    /// Turns what a person types ("192.168.1.5", "scale.example.net:8443",
    /// "https://host/") into the server's origin. https is assumed.
    public static func parse(_ text: String) throws(Problem) -> URL {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .empty }
        if !trimmed.contains("://") { trimmed = "https://" + trimmed }
        guard var parts = URLComponents(string: trimmed), let host = parts.host, !host.isEmpty else {
            throw .invalid
        }
        guard let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            throw .unsupportedScheme
        }
        guard parts.user == nil, parts.password == nil else { throw .hasCredentials }
        guard parts.path.isEmpty || parts.path == "/", parts.query == nil, parts.fragment == nil else {
            throw .hasPath
        }
        parts.scheme = scheme
        parts.path = ""
        guard let url = parts.url else { throw .invalid }
        return url
    }
}
