import Foundation

/// Every name a person sees, in one place. The product will be renamed, so user-facing text
/// says `Brand.name` (and the paid tier `Brand.intelligence`) instead of a literal.
/// Not covered on purpose, because changing them would break things people already have:
/// file and folder names, defaults keys, the bundle identifier, and Siri phrases.
enum Brand {
    static let name = "Perch"
    /// The paid tier: Perch's AI layer.
    static let intelligence = "Perch Intelligence"
    /// Where Send Feedback and Send Report address their email.
    static let feedbackEmail = "nboora9@gmail.com"
}
