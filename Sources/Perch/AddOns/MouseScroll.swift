import AppKit

/// macOS has one scroll direction for the trackpad and the mouse together, so whichever way
/// you set it, one of them feels backwards. This turns round a mouse wheel's notches (and
/// only those): the trackpad and a Magic Mouse, which scroll smoothly, keep the system's
/// direction. The tap runs on its own thread and only while the add-on is on.
final class MouseScroll {
    private(set) var isOn = false
    #if DEBUG
    private(set) var flipped = 0
    #endif

    private lazy var tap = EventTap(mask: CGEventMask(1 << CGEventType.scrollWheel.rawValue), ownThread: true) { [weak self] _, event in
        if Self.isWheelNotch(event) {
            Self.reverse(event)
            #if DEBUG
            self?.flipped += 1
            #endif
        }
        return event
    }

    func start() {
        guard !isOn else { return }
        isOn = true
        tap.start()
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        tap.stop()
    }

    /// A notch from a wheel mouse, rather than smooth scrolling from a trackpad or Magic Mouse.
    static func isWheelNotch(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0
    }

    /// Turns the event's scroll round, in every unit apps read it in.
    static func reverse(_ event: CGEvent) {
        let ints: [CGEventField] = [.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
                                    .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2]
        let fixed: [CGEventField] = [.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2]
        let i = ints.map { event.getIntegerValueField($0) }
        let f = fixed.map { event.getDoubleValueField($0) }
        for (field, v) in zip(ints, i) { event.setIntegerValueField(field, value: -v) }
        for (field, v) in zip(fixed, f) { event.setDoubleValueField(field, value: -v) }
    }
}
