import Testing
import AppKit
import Carbon.HIToolbox
@testable import Perch

@Suite("Shortcut conflicts")
struct ShortcutConflictTests {
    private func fake(failing: Set<HotKeys.Combo>) -> HotKeys {
        HotKeys { combo, _ in (failing.contains(combo) ? OSStatus(eventHotKeyExistsErr) : noErr, nil) }
    }

    // AC-30
    @Test func failedRegistrationIsReported() {
        let snapLeft = AddOn.snapWindows.hotKeyCombos[0]
        let keys = fake(failing: [snapLeft])
        let id = keys.register(key: snapLeft.key, modifiers: snapLeft.modifiers) {}
        #expect(id == nil)
        #expect(keys.failed == [snapLeft])
        #expect(ShortcutConflicts.conflicts(failed: keys.failed, running: [.snapWindows], finderInFront: false) == [.snapWindows])
        // Switched off: no longer running, so no warning.
        #expect(ShortcutConflicts.conflicts(failed: keys.failed, running: [], finderInFront: false).isEmpty)
        // Other add-ons are not blamed.
        #expect(ShortcutConflicts.conflicts(failed: keys.failed, running: [.windowSwitcher, .finderCut], finderInFront: true).isEmpty)
    }

    @Test func successClearsAFailure() {
        var failing: Set<HotKeys.Combo> = [AddOn.newFile.hotKeyCombos[0]]
        let keys = HotKeys { combo, _ in (failing.contains(combo) ? OSStatus(eventHotKeyExistsErr) : noErr, nil) }
        let c = AddOn.newFile.hotKeyCombos[0]
        #expect(keys.register(key: c.key, modifiers: c.modifiers) {} == nil)
        failing = []
        let id = keys.register(key: c.key, modifiers: c.modifiers) {}
        #expect(id != nil)
        #expect(keys.failed.isEmpty)
        keys.unregister(id)
    }

    // AC-30
    @Test func newFileShortcutOnlyKnownInFinder() {
        let failed = Set(AddOn.newFile.hotKeyCombos)
        #expect(ShortcutConflicts.conflicts(failed: failed, running: [.newFile], finderInFront: false).isEmpty)
        #expect(ShortcutConflicts.conflicts(failed: failed, running: [.newFile], finderInFront: true) == [.newFile])
    }

    // AC-30
    @Test func everyShortcutAddOnHasCombos() {
        for a in AddOn.allCases where a.keys != nil && a != .finderCut {
            #expect(!a.hotKeyCombos.isEmpty, "\(a)")
        }
        #expect(AddOn.finderCut.hotKeyCombos.isEmpty)
        #expect(AddOn.snapWindows.hotKeyCombos.count == 5)
        #expect(AddOn.windowSwitcher.hotKeyCombos.count == 2)
    }
}
