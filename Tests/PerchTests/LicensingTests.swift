import CryptoKit
import Foundation
import Testing
@testable import Perch

/// A licence signed with a throwaway key, as `scripts/licence-tool.swift issue` makes them.
private func issue(_ licence: [String: Any], with key: Curve25519.Signing.PrivateKey) -> String {
    let payload = try! JSONSerialization.data(withJSONObject: licence, options: [.sortedKeys])
    return payload.base64URL + "." + (try! key.signature(for: payload)).base64URL
}

@Suite("Licence states and feature gating")
struct LicensingTests {
    let key = Curve25519.Signing.PrivateKey()
    var publicKey: String { key.publicKey.rawRepresentation.base64URL }
    let buyer: [String: Any] = ["v": 1, "id": "abc", "name": "Test Buyer", "major": 1, "issued": "2026-10-03"]
    let day: TimeInterval = 24 * 3600

    // MARK: P1-12 states

    @Test func firstLaunchIsAFullTrial() {
        let now = Date()
        #expect(LicenseState.resolve(trialStarted: nil, now: now, license: nil) == .trial(until: now.addingTimeInterval(14 * day)))
    }

    @Test func trialLastsFourteenDaysThenSettlesIntoFree() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        #expect(LicenseState.resolve(trialStarted: start, now: start.addingTimeInterval(13.9 * day), license: nil)
                == .trial(until: start.addingTimeInterval(14 * day)))
        #expect(LicenseState.resolve(trialStarted: start, now: start.addingTimeInterval(14 * day), license: nil) == .free)
        #expect(LicenseState.resolve(trialStarted: start, now: start.addingTimeInterval(400 * day), license: nil) == .free)
    }

    @Test func aLicenceWinsAtAnyPoint() {
        let licence = License(id: "x", name: "Y", major: 1, issued: "2026-10-03")
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        #expect(LicenseState.resolve(trialStarted: start, now: start.addingTimeInterval(day), license: licence) == .licensed(licence))
        #expect(LicenseState.resolve(trialStarted: start, now: start.addingTimeInterval(90 * day), license: licence) == .licensed(licence))
    }

    // MARK: P1-29 gating

    @Test func trialAndLicenceAllowEverything() {
        let licence = License(id: "x", name: "Y", major: 1, issued: "2026-10-03")
        for state in [LicenseState.trial(until: .distantFuture), .licensed(licence)] {
            #expect(Capability.allCases.allSatisfy { state.allows($0) })
        }
    }

    @Test func freeLocksExactlyThePaidSet() {
        let locked = Set(Capability.allCases.filter { !LicenseState.free.allows($0) })
        let paid = Set(Capability.allCases.filter { $0.tier == .paid })
        #expect(locked == paid)
    }

    /// Tripwire: "nothing shipped free ever becomes paid" (RULES.md §8). Changing this list
    /// must be a recorded decision in docs/PRD.md (P1-30), never a side effect.
    @Test func thePaidSetIsTheAgreedOne() {
        let paid = Set(Capability.allCases.filter { $0.tier == .paid }.map(\.rawValue))
        #expect(paid == ["layoutEditing", "universalNowPlaying", "timers", "unlimitedShelf", "deviceBatteries"])
    }

    @Test func everyPaidCapabilityHasItsInlineLine() {
        for c in Capability.allCases where c.tier == .paid {
            #expect(!c.lockedLine.isEmpty && !c.lockedLine.contains("\n"), "\(c)")
            #expect(!c.title.isEmpty)
        }
    }

    // MARK: licence files

    @Test func aGenuineLicenceVerifiesOffline() throws {
        let text = issue(buyer, with: key)
        let licence = try License.verify(text, publicKey: publicKey, appMajor: 1).get()
        #expect(licence.name == "Test Buyer")
        #expect(licence.major == 1)
    }

    @Test func lineBreaksFromEmailDoNotMatter() throws {
        let text = issue(buyer, with: key)
        let wrapped = stride(from: 0, to: text.count, by: 20).map {
            String(text.dropFirst($0).prefix(20))
        }.joined(separator: "\n  ")
        #expect(throws: Never.self) { try License.verify(wrapped, publicKey: publicKey, appMajor: 1).get() }
    }

    @Test func anEditedLicenceIsRejected() {
        let text = issue(buyer, with: key)
        let parts = text.split(separator: ".").map(String.init)
        var payload = try! JSONSerialization.jsonObject(with: Data(base64URL: parts[0])!) as! [String: Any]
        payload["major"] = 9
        let forged = (try! JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])).base64URL + "." + parts[1]
        #expect(License.verify(forged, publicKey: publicKey, appMajor: 1) == .failure(.badSignature))
    }

    @Test func aLicenceFromAnotherKeyIsRejected() {
        let text = issue(buyer, with: Curve25519.Signing.PrivateKey())
        #expect(License.verify(text, publicKey: publicKey, appMajor: 1) == .failure(.badSignature))
    }

    @Test func aOneXLicenceDoesNotCoverTwoX() {
        let text = issue(buyer, with: key)
        #expect(License.verify(text, publicKey: publicKey, appMajor: 2) == .failure(.wrongVersion(1)))
    }

    @Test(arguments: ["", "not a licence", "abc.def", "...", "a.b.c"])
    func garbageIsMalformed(_ text: String) {
        #expect(License.verify(text, publicKey: publicKey, appMajor: 1) == .failure(.malformed) ||
                License.verify(text, publicKey: publicKey, appMajor: 1) == .failure(.badSignature))
    }

    @Test func theShippedPublicKeyIsAValidKey() {
        let data = Data(base64URL: License.publicKey)
        #expect(data != nil)
        #expect((try? Curve25519.Signing.PublicKey(rawRepresentation: data!)) != nil)
    }

    // MARK: P1-31 downgrade keeps data

    @Test func freeShelfTurnsNewItemsAwayAndNeverEvicts() {
        // 8 items kept from the trial, now on Perch Free (cap 5): all 8 stay, nothing new comes in.
        #expect(ShelfStore.admit(current: 8, incoming: 3, userLimit: 20, freeCap: 5) == (0, 0))
        // Room for 2 of 3.
        #expect(ShelfStore.admit(current: 3, incoming: 3, userLimit: 20, freeCap: 5) == (2, 0))
    }

    @Test func licensedShelfFollowsTheUsersLimit() {
        #expect(ShelfStore.admit(current: 8, incoming: 3, userLimit: 20, freeCap: nil) == (3, 0))
        #expect(ShelfStore.admit(current: 10, incoming: 2, userLimit: 10, freeCap: nil) == (2, 2))   // oldest out
    }
}

@Suite("Update feed")
struct UpdateFeedTests {
    let key = Curve25519.Signing.PrivateKey()
    var publicKey: String { key.publicKey.rawRepresentation.base64URL }

    func feed(_ release: [String: Any], signedBy k: Curve25519.Signing.PrivateKey) -> String {
        let payload = try! JSONSerialization.data(withJSONObject: release, options: [.sortedKeys])
        return payload.base64URL + "." + (try! k.signature(for: payload)).base64URL
    }
    let release: [String: Any] = ["version": "0.9.0", "build": 4, "pkg": "https://example.com/p.pkg", "sha256": "ab", "notes": "Fixes"]

    @Test func aSignedFeedIsRead() throws {
        let r = try #require(UpdateService.verify(feed(release, signedBy: key), publicKey: publicKey))
        #expect(r.build == 4 && r.version == "0.9.0" && r.notes == "Fixes")
    }

    @Test func aFeedSignedByAnyoneElseIsIgnored() {
        #expect(UpdateService.verify(feed(release, signedBy: Curve25519.Signing.PrivateKey()), publicKey: publicKey) == nil)
    }

    @Test func anEditedFeedIsIgnored() {
        let parts = feed(release, signedBy: key).split(separator: ".").map(String.init)
        var other = release; other["pkg"] = "https://attacker.example/p.pkg"
        let forged = (try! JSONSerialization.data(withJSONObject: other, options: [.sortedKeys])).base64URL + "." + parts[1]
        #expect(UpdateService.verify(forged, publicKey: publicKey) == nil)
    }

    @Test func theShippedUpdateKeyIsValid() {
        #expect((try? Curve25519.Signing.PublicKey(rawRepresentation: Data(base64URL: UpdateService.publicKey)!)) != nil)
    }
}
