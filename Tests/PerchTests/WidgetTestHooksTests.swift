import Foundation
import Testing
@testable import Perch

@Suite struct WidgetTestHooksTests {
    // AC-1 / AC-2: the probe can switch each widget's feature, so off-state work can be measured.
    @Test func AC2_parsesFeatureSwitch() {
        #expect(WidgetTestHooks.parse("feature:focus:off") == .feature(.focus, false))
        #expect(WidgetTestHooks.parse("feature:meetingMode:on") == .feature(.meetingMode, true))
        #expect(WidgetTestHooks.parse("feature:nope:on") == nil)
        #expect(WidgetTestHooks.parse("feature:focus:maybe") == nil)
    }

    @Test func AC2_parsesOtherCommands() {
        #expect(WidgetTestHooks.parse("focus:start") == .focus("start"))
        #expect(WidgetTestHooks.parse("focus:bad") == nil)
        #expect(WidgetTestHooks.parse("call:fake:on") == .callFake(true))
        #expect(WidgetTestHooks.parse("call:real:on") == nil)
        #expect(WidgetTestHooks.parse("clip:pin:hello:world") == .pin("hello:world"))
        #expect(WidgetTestHooks.parse("widgets:page") == .widgetsPage)
        #expect(WidgetTestHooks.parse("clip:fill:20") == .fill(20))   // AC-3 energy states
        #expect(WidgetTestHooks.parse("clip:fill:x") == nil)
        #expect(WidgetTestHooks.parse("widgets:today") == .todayPage)
        #expect(WidgetTestHooks.parse("open:1") == nil)
    }

    @Test func AC2_fakeCallIsNotARealApp() {
        #expect(WidgetTestHooks.fakeCall.bundleID == "app.perch.test.call")
    }

    // AC-2: the pin hook never saves into the real Pinned folder the installed Perch shares.
    @Test func AC2_pinHookUsesATemporaryFolder() {
        let real = ClipboardStore.defaultDirectory
        #expect(WidgetTestHooks.pinSandbox.path != real.path)
        #expect(WidgetTestHooks.pinSandbox.path.hasPrefix(FileManager.default.temporaryDirectory.path))
        let before = ClipboardStore.shared.pinned.count
        let text = "hook-pin-\(UUID().uuidString)"
        WidgetTestHooks.pin(text)
        #expect(WidgetTestHooks.sandboxStore.pinned.contains { if case .text(let t) = $0.content { return t == text } else { return false } })
        #expect(ClipboardStore.shared.pinned.count == before)
        try? FileManager.default.removeItem(at: WidgetTestHooks.pinSandbox)
    }
}
