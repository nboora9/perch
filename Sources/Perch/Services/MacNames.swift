import Foundation

// W-8 Feedback sender (REQ-24): the Mac in words. A built-in list turns a model code into a
// family name; the code itself never appears in report.txt.

enum MacNames {
    private static let air = "MacBook Air", pro = "MacBook Pro", mini = "Mac mini"
    private static let imac = "iMac", studio = "Mac Studio", macPro = "Mac Pro"

    /// Apple silicon codes (macOS 14 and later), family name only. Adding a Mac is one line.
    static let names: [String: String] = [
        // MacBook Air
        "MacBookAir10,1": air, "Mac14,2": air, "Mac14,15": air, "Mac15,12": air, "Mac15,13": air,
        "Mac16,12": air, "Mac16,13": air, "Mac17,3": air, "Mac17,4": air,
        // MacBook Pro
        "MacBookPro17,1": pro, "MacBookPro18,1": pro, "MacBookPro18,2": pro, "MacBookPro18,3": pro,
        "MacBookPro18,4": pro, "Mac14,5": pro, "Mac14,6": pro, "Mac14,7": pro, "Mac14,9": pro, "Mac14,10": pro,
        "Mac15,3": pro, "Mac15,6": pro, "Mac15,7": pro, "Mac15,8": pro, "Mac15,9": pro, "Mac15,10": pro,
        "Mac15,11": pro, "Mac16,1": pro, "Mac16,5": pro, "Mac16,6": pro, "Mac16,7": pro, "Mac16,8": pro,
        "Mac17,2": pro, "Mac17,6": pro, "Mac17,7": pro, "Mac17,8": pro, "Mac17,9": pro, "Mac17,10": pro,
        "Mac17,11": pro, "Mac17,12": pro, "Mac17,13": pro, "Mac18,1": pro,
        // Mac mini
        "Macmini9,1": mini, "Mac14,3": mini, "Mac14,12": mini, "Mac16,10": mini, "Mac16,11": mini, "Mac17,16": mini, "Mac18,5": mini,
        // iMac
        "iMac21,1": imac, "iMac21,2": imac, "Mac15,4": imac, "Mac15,5": imac, "Mac16,2": imac, "Mac16,3": imac, "Mac18,3": imac, "Mac18,4": imac,
        // Mac Studio
        "Mac13,1": studio, "Mac13,2": studio, "Mac14,13": studio, "Mac14,14": studio, "Mac15,14": studio,
        "Mac16,9": studio, "Mac17,14": studio, "Mac17,15": studio,
        // Mac Pro
        "Mac14,8": macPro,
    ]

    /// The family name for a model code, or nil when it is not on the list.
    static func name(for code: String) -> String? {
        if let n = names[code] { return n }
        // Intel codes keep their family prefix.
        for (prefix, family) in [("MacBookAir", air), ("MacBookPro", pro), ("Macmini", mini), ("iMac", imac), ("MacPro", macPro)]
        where code.hasPrefix(prefix) { return family }
        return nil
    }

    /// "MacBook Air, Apple M4, 16 GB · macOS 27.0.1 · Perch 0.9.0 (build 3)". An unknown code gives
    /// "Mac"; an empty chip or 0 GB leaves that part and its comma out. The code never appears.
    static func describe(code: String, chip: String, memoryGB: Int, macOS: String, perch: String) -> String {
        var hardware = [name(for: code) ?? "Mac"]
        if !chip.isEmpty { hardware.append(chip) }
        if memoryGB > 0 { hardware.append("\(memoryGB) GB") }
        return hardware.joined(separator: ", ") + " · macOS \(macOS) · Perch \(perch)"
    }
}
