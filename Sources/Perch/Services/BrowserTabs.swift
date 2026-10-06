import AppKit

/// Brings the browser tab that's playing to the front. Clicking the song on the island should
/// take you to where it's playing: for Music or Spotify that's the app, for a browser it's the
/// tab (YouTube Music, Spotify Web, SoundCloud…), not just whichever window was last open.
///
/// Uses the browsers' own AppleScript (Automation permission, asked once per browser). A tab
/// whose title has the song in it wins; else the first tab on a known music site; else the
/// browser simply comes forward.
enum BrowserTabs {
    private static let chromium: Set<String> = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac",
                                                "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "org.chromium.Chromium"]
    private static let safari: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    /// Sites a song is likely playing on, for when no tab's title names it.
    private static let musicSites = ["music.youtube.com", "open.spotify.com", "soundcloud.com", "youtube.com/watch",
                                     "music.apple.com", "jiosaavn.com", "gaana.com", "wynk.in", "deezer.com", "tidal.com"]
    private static let queue = DispatchQueue(label: "perch.browser-tabs")

    static func canReveal(_ bundleID: String) -> Bool { chromium.contains(bundleID) || safari.contains(bundleID) }

    /// Shows the tab playing `title` in the browser `bundleID`; `done(false)` if none matched.
    static func reveal(title: String, in bundleID: String, done: @escaping (Bool) -> Void = { _ in }) {
        guard let source = script(title: title, bundleID: bundleID) else { done(false); return }
        queue.async {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            let found = error == nil && result?.booleanValue == true
            DispatchQueue.main.async { done(found) }
        }
    }

    /// AppleScript string literal: backslashes and quotes escaped, line breaks flattened.
    static func quoted(_ s: String) -> String {
        let flat = s.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        return "\"" + flat.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func script(title: String, bundleID: String) -> String? {
        let song = quoted(title)
        let sites = musicSites.map { "u contains \(quoted($0))" }.joined(separator: " or ")
        if chromium.contains(bundleID) {
            func pass(_ test: String) -> String {
                """
                  repeat with w in windows
                    set i to 0
                    repeat with t in tabs of w
                      set i to i + 1
                      set u to URL of t
                      if \(test) then
                        set active tab index of w to i
                        set index of w to 1
                        activate
                        return true
                      end if
                    end repeat
                  end repeat
                """
            }
            return """
            tell application id \(quoted(bundleID))
            \(title.isEmpty ? "" : pass("(title of t) contains \(song)"))
            \(pass(sites))
              activate
              return false
            end tell
            """
        }
        if safari.contains(bundleID) {
            func pass(_ test: String) -> String {
                """
                  repeat with w in windows
                    repeat with t in tabs of w
                      set u to URL of t
                      if u is missing value then set u to ""
                      if \(test) then
                        set current tab of w to t
                        set index of w to 1
                        activate
                        return true
                      end if
                    end repeat
                  end repeat
                """
            }
            return """
            tell application id \(quoted(bundleID))
            \(title.isEmpty ? "" : pass("(name of t) contains \(song)"))
            \(pass(sites))
              activate
              return false
            end tell
            """
        }
        return nil
    }
}
