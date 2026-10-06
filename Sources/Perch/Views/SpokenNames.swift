import SwiftUI

/// What VoiceOver says for an icon-only control, from its SF Symbol (P1-21).
enum SpokenName {
    static func of(_ symbol: String) -> String {
        let names: [(String, String)] = [
            ("backward", "Previous track"), ("forward", "Next track"), ("pause", "Pause"), ("play", "Play"),
            ("speaker.slash", "Unmute"), ("speaker", "Mute"), ("lock", "Lock screen"), ("cup", "Keep awake"),
            ("moon", "Dark Mode"), ("circle.lefthalf", "Dark Mode"), ("mic", "Voice command"),
            ("gearshape", "Settings"), ("slider.horizontal", "Edit Island"), ("timer", "Timer"),
            ("sun", "Brightness"), ("keyboard", "Keyboard light"), ("xmark", "Close"), ("plus", "Add"),
        ]
        return names.first { symbol.hasPrefix($0.0) || symbol.contains($0.0) }?.1
            ?? symbol.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: ".", with: " ")
    }
}
