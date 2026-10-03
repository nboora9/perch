// Creates the licence signing key and issues Perch licences.
//
//   swift scripts/licence-tool.swift keygen
//       Writes a new Ed25519 key to ~/.perch-keys/licence-signing.key (never into the repo)
//       and prints the public key to paste into License.publicKey.
//   swift scripts/licence-tool.swift issue "Buyer Name" [licence-id] [major]
//       Prints a signed licence, ready to send to the buyer.
//
// Back the key up somewhere safe (a password manager). Lose it and no new licence will
// verify against the shipped public key; leak it and anyone can make licences.
import CryptoKit
import Foundation

let keyFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".perch-keys/licence-signing.key")

func b64url(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}
func fromB64url(_ s: String) -> Data? {
    var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    b += String(repeating: "=", count: (4 - b.count % 4) % 4)
    return Data(base64Encoded: b)
}
func fail(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(1) }

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "keygen":
    if FileManager.default.fileExists(atPath: keyFile.path) { fail("A key already exists at \(keyFile.path). Move it away first.") }
    let key = Curve25519.Signing.PrivateKey()
    try! FileManager.default.createDirectory(at: keyFile.deletingLastPathComponent(), withIntermediateDirectories: true,
                                             attributes: [.posixPermissions: 0o700])
    FileManager.default.createFile(atPath: keyFile.path, contents: b64url(key.rawRepresentation).data(using: .utf8),
                                   attributes: [.posixPermissions: 0o600])
    print(b64url(key.publicKey.rawRepresentation))

case "issue":
    let rest = Array(args.dropFirst())
    guard let name = rest.first else { fail("Usage: issue \"Buyer Name\" [licence-id] [major]") }
    guard let raw = try? String(contentsOf: keyFile, encoding: .utf8),
          let data = fromB64url(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) else { fail("No signing key at \(keyFile.path)") }
    let id = rest.count > 1 ? rest[1] : UUID().uuidString.lowercased()
    let major = rest.count > 2 ? Int(rest[2]) ?? 1 : 1
    let day = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
    let payload = try! JSONSerialization.data(withJSONObject: ["v": 1, "id": id, "name": name, "major": major, "issued": day],
                                              options: [.sortedKeys])
    print(b64url(payload) + "." + b64url(try! key.signature(for: payload)))

default:
    fail("Usage: licence-tool.swift keygen | issue \"Buyer Name\" [licence-id] [major]")
}
