import Foundation
import IOKit.ps

/// Battery state, and the events worth interrupting the notch for.
final class PowerService {

    struct Snapshot: Equatable {
        var percentage: Int = 100
        var isCharging: Bool = false
        var isPluggedIn: Bool = false
        var hasBattery: Bool = false
        var timeToEmptyMinutes: Int = -1
        var timeToFullMinutes: Int = -1
    }

    enum Event {
        case pluggedIn(Snapshot)
        case unplugged(Snapshot)
        case fullyCharged(Snapshot)
        case low(Snapshot)
        case critical(Snapshot)
    }

    var onEvent: ((Event) -> Void)?
    private(set) var snapshot = Snapshot()

    private var loopSource: CFRunLoopSource?
    private var announcedLow = false
    private var announcedCritical = false
    private var announcedFull = false

    func start() {
        snapshot = read()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let me = Unmanaged<PowerService>.fromOpaque(context).takeUnretainedValue()
            me.poll()
        }
        guard let source = IOPSNotificationCreateRunLoopSource(
            callback, Unmanaged.passUnretained(self).toOpaque()
        )?.takeRetainedValue() else { return }
        loopSource = source
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
    }

    func stop() {
        if let loopSource { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), loopSource, .defaultMode) }
        loopSource = nil
    }

    private func poll() {
        let old = snapshot
        let new = read()
        snapshot = new
        guard new.hasBattery else { return }

        if new.isPluggedIn && !old.isPluggedIn {
            announcedLow = false; announcedCritical = false
            onEvent?(.pluggedIn(new))
        }
        if !new.isPluggedIn && old.isPluggedIn {
            announcedFull = false
            onEvent?(.unplugged(new))
        }
        if new.isPluggedIn && new.percentage >= 100 && !announcedFull {
            announcedFull = true
            onEvent?(.fullyCharged(new))
        }
        if !new.isPluggedIn {
            if new.percentage <= 10 && !announcedCritical {
                announcedCritical = true; announcedLow = true
                onEvent?(.critical(new))
            } else if new.percentage <= 20 && !announcedLow {
                announcedLow = true
                onEvent?(.low(new))
            }
        }
    }

    func read() -> Snapshot {
        var s = Snapshot()
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return s
        }
        for item in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue() as? [String: Any],
                  let type = desc[kIOPSTypeKey] as? String, type == kIOPSInternalBatteryType else { continue }
            s.hasBattery = true
            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            s.percentage = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current
            s.isCharging = desc[kIOPSIsChargingKey] as? Bool ?? false
            let state = desc[kIOPSPowerSourceStateKey] as? String ?? ""
            s.isPluggedIn = state == kIOPSACPowerValue
            s.timeToEmptyMinutes = desc[kIOPSTimeToEmptyKey] as? Int ?? -1
            s.timeToFullMinutes = desc[kIOPSTimeToFullChargeKey] as? Int ?? -1
            break
        }
        return s
    }
}
