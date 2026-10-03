import Testing
@testable import Perch

/// `VoiceCommand` has no Equatable conformance, so commands are compared by description.
private func parsed(_ s: String) -> [String] { VoiceCommands.parse(s).map { String(describing: $0) } }

@Suite("Voice command grammar")
struct VoiceCommandTests {
    @Test(arguments: [
        ("set a timer for 10 minutes", "timer(10.0)"),
        ("timer 90 seconds", "timer(1.5)"),
        ("2 hour timer", "timer(120.0)"),
        ("timer 5", "timer(5.0)"),
    ])
    func timers(_ spoken: String, _ expected: String) {
        #expect(parsed(spoken) == [expected])
    }

    @Test(arguments: [
        ("volume 40", "setLevel(Perch.AdjustTarget.volume, 0.4)"),
        ("set brightness to 70 percent", "setLevel(Perch.AdjustTarget.brightness, 0.7)"),
        ("volume 250", "setLevel(Perch.AdjustTarget.volume, 1.0)"),      // capped at 100%
        ("brightness max", "setLevel(Perch.AdjustTarget.brightness, 1.0)"),
        ("Volume 40%", "setLevel(Perch.AdjustTarget.volume, 0.4)"),       // symbols and case
    ])
    func levels(_ spoken: String, _ expected: String) {
        #expect(parsed(spoken) == [expected])
    }

    @Test(arguments: [
        ("play", "action(Perch.PerchAction.playPause)"),
        ("skip this song", "action(Perch.PerchAction.nextTrack)"),
        ("please mute", "action(Perch.PerchAction.toggleMute)"),
        ("hey perch open the island", "action(Perch.PerchAction.openIsland)"),
        ("lock the screen", "action(Perch.PerchAction.lockScreen)"),
        ("what time is it", "query(\"time\")"),
        ("go to page 2", "page(1)"),
        ("start a pomodoro", "pomodoro(true)"),
        ("cancel the timer", "stopTimer"),
    ])
    func phrases(_ spoken: String, _ expected: String) {
        #expect(parsed(spoken) == [expected])
    }

    @Test func clausesJoinedWithAndBecomeSeveralCommands() {
        #expect(parsed("volume 20 and then next song") == [
            "setLevel(Perch.AdjustTarget.volume, 0.2)", "action(Perch.PerchAction.nextTrack)",
        ])
    }

    @Test func oneUnreadableClauseHandsTheWholeSentenceOn() {
        // Better to pass everything to the assistant than to do half of what was asked.
        #expect(parsed("volume 20 and write me a poem").isEmpty)
    }

    @Test func settingsByName() {
        #expect(parsed("turn off haptics") == ["setting(\"haptics\", Optional(false))"])
        #expect(parsed("keep the mac awake") == ["setting(\"awake\", Optional(true))"])
        #expect(parsed("glass") == ["setting(\"glass\", nil)"])
    }

    @Test func appsAndFeedback() {
        #expect(parsed("open safari") == ["openApp(\"safari\")"])
        #expect(parsed("quit music") == ["quitApp(\"music\")"])
        #expect(parsed("tell claude the island is too wide") == ["feedback(\"the island is too wide\")"])
    }
}
