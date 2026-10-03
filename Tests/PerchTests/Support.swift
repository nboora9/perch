import CoreGraphics
@testable import Perch

/// A widget of a fixed size at a given centre. Giving `w` and `h` keeps tests independent
/// of each widget's natural width and of the user's settings.
func widget(_ tile: Tile = .clock, x: CGFloat, y: CGFloat, w: CGFloat = 120, h: CGFloat = 100) -> Placement {
    Placement(item: .tile(tile), x: x, y: y, w: w, h: h)
}

let notch = CanvasGeometry.defaultNotch   // 180 × 32, the size Perch designs for

/// True when no two frames in the list touch or overlap.
func noOverlaps(_ placements: [Placement]) -> Bool {
    let frames = placements.map { $0.frame(customs: []) }
    for i in frames.indices {
        for j in frames.indices where j > i && frames[i].intersects(frames[j]) { return false }
    }
    return true
}
