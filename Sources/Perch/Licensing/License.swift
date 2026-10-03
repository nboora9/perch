import CryptoKit
import Foundation

/// A Perch licence: who bought it and which major versions it covers, signed with our
/// private key. Perch checks the signature itself with the public key below, so a licence
/// keeps working with no network and even if our servers are gone (RULES.md §8).
///
/// Text form, short enough to paste: `<payload>.<signature>`, both base64url, where the
/// payload is JSON. `scripts/licence-tool.swift` issues them.
struct License: Codable, Equatable {
    /// Format version, so the payload can change later without breaking old licences.
    var v: Int = 1
    var id: String
    var name: String
    /// Every 1.x release is covered by a licence with `major: 1`.
    var major: Int
    var issued: String          // yyyy-MM-dd, informational

    /// The Ed25519 public key licences are checked against.
    /// Development key, generated 3 October 2026. Its private half is outside the repo
    /// (~/.perch-keys). Nothing has been sold with it: rotate it freely until the first sale.
    static let publicKey = "4GIg2Uug3dqdzUg9Vkfm6ZgmB3JzXiThN-3-X4TGiBU"

    enum Problem: Error, Equatable {
        case malformed, badSignature, wrongVersion(Int)
    }

    /// Reads and checks a licence. Whitespace and line breaks from email clients are ignored.
    static func verify(_ text: String, publicKey: String = publicKey, appMajor: Int) -> Result<License, Problem> {
        let compact = text.filter { !$0.isWhitespace }
        let parts = compact.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let payload = Data(base64URL: String(parts[0])),
              let signature = Data(base64URL: String(parts[1])),
              let keyData = Data(base64URL: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData)
        else { return .failure(.malformed) }
        guard key.isValidSignature(signature, for: payload) else { return .failure(.badSignature) }
        guard let licence = try? JSONDecoder().decode(License.self, from: payload) else { return .failure(.malformed) }
        guard licence.major >= appMajor else { return .failure(.wrongVersion(licence.major)) }
        return .success(licence)
    }
}

extension Data {
    init?(base64URL s: String) {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b += String(repeating: "=", count: (4 - b.count % 4) % 4)
        self.init(base64Encoded: b)
    }

    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
