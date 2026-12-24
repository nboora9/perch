import AppKit
import IOBluetooth
import IOKit

/// Announces Bluetooth devices coming and going — AirPods, keyboards, controllers.
final class DeviceService: NSObject {

    struct Device {
        let name: String
        let symbol: String
        let batteryPercent: Int?   // nil when the device doesn't report it
        var batteries: [DeviceBattery] = []
    }

    var onConnect: ((Device) -> Void)?
    var onDisconnect: ((Device) -> Void)?

    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [IOBluetoothUserNotification] = []

    func start() {
        // IOBluetooth's first use spins up a CoreBluetooth coordinator that blocks until a
        // callback arrives on the main queue — so doing it on the main thread deadlocks the
        // whole app. Warm it up in the background, then register on the main run loop.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
            DispatchQueue.main.async {
                guard let self else { return }
                self.connectNotification = IOBluetoothDevice.register(
                    forConnectNotifications: self,
                    selector: #selector(self.deviceConnected(_:device:))
                )
                // Devices already connected at launch get a disconnect watcher too.
                for device in paired where device.isConnected() {
                    self.watchForDisconnect(device)
                }
            }
        }
    }

    func stop() {
        connectNotification?.unregister()
        connectNotification = nil
        disconnectNotifications.forEach { $0.unregister() }
        disconnectNotifications.removeAll()
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        watchForDisconnect(device)
        // Headphones report their batteries a moment after the link comes up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            let d = self.describe(device)
            self.onConnect?(d)
        }
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        notification.unregister()
        disconnectNotifications.removeAll { $0 === notification }
        let d = describe(device)
        DispatchQueue.main.async { self.onDisconnect?(d) }
    }

    private func watchForDisconnect(_ device: IOBluetoothDevice) {
        if let n = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:))) {
            disconnectNotifications.append(n)
        }
    }

    private func describe(_ device: IOBluetoothDevice) -> Device {
        let name = device.name ?? device.addressString ?? "Bluetooth device"
        let batteries = Self.batteries(of: device, name: name)
        return Device(name: name, symbol: Self.symbol(for: name, device: device),
                      batteryPercent: batteries.first?.percent, batteries: batteries)
    }

    /// AirPods and Beats report each earbud and the case (IOBluetooth exposes them on
    /// Apple headphones); Magic keyboards, mice and trackpads report one level through
    /// the HID registry.
    static func batteries(of device: IOBluetoothDevice, name: String) -> [DeviceBattery] {
        func level(_ key: String) -> Int? {
            guard device.responds(to: NSSelectorFromString(key)),
                  let n = device.value(forKey: key) as? NSNumber, n.intValue > 0, n.intValue <= 100 else { return nil }
            return n.intValue
        }
        var out: [DeviceBattery] = []
        if let l = level("batteryPercentLeft") { out.append(DeviceBattery(label: "L", percent: l)) }
        if let r = level("batteryPercentRight") { out.append(DeviceBattery(label: "R", percent: r)) }
        if let c = level("batteryPercentCase") { out.append(DeviceBattery(label: "C", percent: c)) }
        if out.isEmpty, let single = level("batteryPercentSingle") ?? level("batteryPercentCombined") {
            out.append(DeviceBattery(label: "", percent: single))
        }
        if out.isEmpty, let hid = hidBattery(named: name) { out.append(DeviceBattery(label: "", percent: hid)) }
        return out
    }

    /// Battery of a Magic Keyboard / Mouse / Trackpad from the IORegistry, by product name.
    static func hidBattery(named name: String) -> Int? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service); service = IOIteratorNext(iterator) }
            let product = IORegistryEntryCreateCFProperty(service, "Product" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            let percent = IORegistryEntryCreateCFProperty(service, "BatteryPercent" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int
            if let product, let percent, product == name || name.contains(product) || product.contains(name) {
                return percent
            }
        }
        return nil
    }

    /// The icon for a device by name alone.
    static func symbolFor(name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpods.max" }
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpod") { return "airpods" }
        if lower.contains("beats") || lower.contains("headphone") { return "headphones" }
        if lower.contains("keyboard") { return "keyboard" }
        if lower.contains("mouse") { return "computermouse" }
        if lower.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if lower.contains("controller") || lower.contains("dualsense") || lower.contains("xbox") { return "gamecontroller" }
        return "headphones"
    }

    /// Best-effort icon guess from the device class and name.
    private static func symbol(for name: String, device: IOBluetoothDevice) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpods.max" }
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpod") { return "airpods" }
        if lower.contains("beats") || lower.contains("headphone") { return "headphones" }
        if lower.contains("keyboard") { return "keyboard" }
        if lower.contains("mouse") { return "computermouse" }
        if lower.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if lower.contains("controller") || lower.contains("dualsense") || lower.contains("xbox") { return "gamecontroller" }
        if lower.contains("speaker") || lower.contains("boom") { return "hifispeaker" }
        switch device.deviceClassMajor {
        case UInt32(kBluetoothDeviceClassMajorAudio): return "headphones"
        case UInt32(kBluetoothDeviceClassMajorPeripheral): return "keyboard"
        case UInt32(kBluetoothDeviceClassMajorPhone): return "iphone"
        default: return "dot.radiowaves.left.and.right"
        }
    }
}

/// Watches macOS Focus modes by tailing the Do Not Disturb assertion file.
final class FocusService {

    var onChange: ((String?) -> Void)?
    private(set) var currentFocus: String?

    private var timer: Timer?
    private let assertionsURL = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
    private let configURL = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/DoNotDisturb/DB/ModeConfigurations.json")

    func start() {
        currentFocus = readFocus()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = self.readFocus()
            if now != self.currentFocus {
                self.currentFocus = now
                DispatchQueue.main.async { self.onChange?(now) }
            }
        }
    }

    func stop() { timer?.invalidate(); timer = nil }

    /// The Focus that is on right now, read once (nil: none, or the file can't be read).
    static func current() -> String? { FocusService().readFocus() }

    /// Whether Perch can see Focus state at all. If not, "none is on" can't be trusted.
    static var isReadable: Bool {
        FileManager.default.isReadableFile(atPath: NSHomeDirectory() + "/Library/DoNotDisturb/DB/Assertions.json")
    }

    /// Returns the focus's display name, or nil when no focus is on.
    private func readFocus() -> String? {
        guard let data = try? Data(contentsOf: assertionsURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let records = json["data"] as? [[String: Any]],
              let first = records.first,
              let details = first["storeAssertionRecords"] as? [[String: Any]],
              let record = details.first,
              let payload = record["assertionDetails"] as? [String: Any],
              let identifier = payload["assertionDetailsModeIdentifier"] as? String
        else { return nil }
        return displayName(for: identifier) ?? friendly(identifier)
    }

    private func displayName(for identifier: String) -> String? {
        guard let data = try? Data(contentsOf: configURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let records = json["data"] as? [[String: Any]],
              let first = records.first,
              let configs = first["modeConfigurations"] as? [String: Any],
              let config = configs[identifier] as? [String: Any],
              let mode = config["mode"] as? [String: Any],
              let name = mode["name"] as? String
        else { return nil }
        return name
    }

    private func friendly(_ identifier: String) -> String {
        identifier
            .replacingOccurrences(of: "com.apple.donotdisturb.mode.", with: "")
            .replacingOccurrences(of: "com.apple.focus.", with: "")
            .replacingOccurrences(of: "-", with: " ")
            .capitalized
    }

    static func symbol(for name: String?) -> String {
        guard let name = name?.lowercased() else { return "moon.slash" }
        if name.contains("sleep") { return "bed.double.fill" }
        if name.contains("work") { return "briefcase.fill" }
        if name.contains("personal") { return "person.fill" }
        if name.contains("driving") { return "car.fill" }
        if name.contains("fitness") { return "figure.run" }
        if name.contains("game") { return "gamecontroller.fill" }
        if name.contains("reading") { return "book.fill" }
        if name.contains("mindful") { return "brain.head.profile" }
        return "moon.fill"
    }
}
