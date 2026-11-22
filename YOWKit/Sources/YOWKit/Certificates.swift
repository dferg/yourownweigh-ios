import CryptoKit
import Foundation
import Security

/// A certificate authority the user chose to trust for their own server
/// (for example Caddy's internal CA on a LAN address).
public struct TrustedCertificate: Sendable, Equatable, Identifiable {
    public let der: Data
    public let summary: String
    public let fingerprint: String

    public var id: String { fingerprint }

    public init?(der: Data) {
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData) else { return nil }
        self.der = der
        summary = (SecCertificateCopySubjectSummary(certificate) as String?) ?? "Certificate"
        fingerprint = SHA256.hash(data: der).map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    /// Reads every certificate from PEM text, or a single one from DER bytes.
    public static func parse(_ data: Data) -> [TrustedCertificate] {
        if let text = String(data: data, encoding: .utf8), text.contains("-----BEGIN CERTIFICATE-----") {
            return text.components(separatedBy: "-----BEGIN CERTIFICATE-----").dropFirst().compactMap { block in
                guard let end = block.range(of: "-----END CERTIFICATE-----") else { return nil }
                let base64 = block[..<end.lowerBound].filter { !$0.isWhitespace }
                return Data(base64Encoded: String(base64)).flatMap(TrustedCertificate.init(der:))
            }
        }
        return TrustedCertificate(der: data).map { [$0] } ?? []
    }
}
