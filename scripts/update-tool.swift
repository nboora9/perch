// Makes the update signing key and signs the update feed.
//
//   swift scripts/update-tool.swift keygen
//       Writes a new Ed25519 key to ~/.perch-keys/update-signing.key (never into the repo)
//       and prints the public key for UpdateService.publicKey.
//   swift scripts/update-tool.swift sign <pkg> <version> <build> <pkg-url> "<notes>"
//       Prints the signed feed (latest.feed) for that installer.
//
// Every copy of Perch trusts only this key for updates. Back it up; if it's lost, shipped
// copies can't verify new releases. If it leaks, someone could sign a fake update.
import CryptoKit
import Foundation

let keyFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".perch-keys/update-signing.key")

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

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "keygen":
    if FileManager.default.fileExists(atPath: keyFile.path) { fail("A key already exists at \(keyFile.path).") }
    let key = Curve25519.Signing.PrivateKey()
    try! FileManager.default.createDirectory(at: keyFile.deletingLastPathComponent(), withIntermediateDirectories: true,
                                             attributes: [.posixPermissions: 0o700])
    FileManager.default.createFile(atPath: keyFile.path, contents: b64url(key.rawRepresentation).data(using: .utf8),
                                   attributes: [.posixPermissions: 0o600])
    print(b64url(key.publicKey.rawRepresentation))

case "sign":
    guard args.count >= 5, let build = Int(args[3]) else { fail("Usage: sign <pkg> <version> <build> <pkg-url> \"<notes>\"") }
    guard let raw = try? String(contentsOf: keyFile, encoding: .utf8),
          let data = fromB64url(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) else { fail("No signing key at \(keyFile.path)") }
    guard let pkg = try? Data(contentsOf: URL(fileURLWithPath: args[1])) else { fail("Can't read \(args[1])") }
    let digest = SHA256.hash(data: pkg).map { String(format: "%02x", $0) }.joined()
    var release: [String: Any] = ["version": args[2], "build": build, "pkg": args[4], "sha256": digest]
    if args.count > 5, !args[5].isEmpty { release["notes"] = args[5] }
    let payload = try! JSONSerialization.data(withJSONObject: release, options: [.sortedKeys])
    print(b64url(payload) + "." + b64url(try! key.signature(for: payload)))

default:
    fail("Usage: update-tool.swift keygen | sign <pkg> <version> <build> <pkg-url> \"<notes>\"")
}
