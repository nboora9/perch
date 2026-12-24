import AppKit
import IOKit
import IOKit.ps
import CoreWLAN

/// Live Mac metrics for the System, Network, Battery Health and Storage widgets.
/// Samples every 2 s — and only while one of those widgets is on screen (`attach`).
final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()

    // CPU and memory
    @Published private(set) var cpu: Double = 0                 // 0…1, all cores
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var memoryUsed: Double = 0          // bytes
    @Published private(set) var memoryTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    @Published private(set) var memoryPressure: Pressure = .normal
    @Published private(set) var thermal: ProcessInfo.ThermalState = .nominal

    // Network
    @Published private(set) var download: Double = 0            // bytes/s
    @Published private(set) var upload: Double = 0
    @Published private(set) var downloadHistory: [Double] = []
    @Published private(set) var uploadHistory: [Double] = []
    @Published private(set) var wifi: WiFi?

    // Battery
    @Published private(set) var battery: BatteryHealth?

    // Storage
    @Published private(set) var diskFree: Double = 0
    @Published private(set) var diskTotal: Double = 0

    enum Pressure: String { case normal = "Normal", warning = "Elevated", critical = "Critical" }

    struct WiFi: Equatable {
        let rssi: Int            // dBm
        let rate: Double         // Mbps
        let band: String         // "5 GHz"
        /// 0…4 bars, the way the menu bar draws it.
        var bars: Int { rssi >= -55 ? 4 : rssi >= -65 ? 3 : rssi >= -75 ? 2 : rssi > -90 ? 1 : 0 }
    }

    struct BatteryHealth: Equatable {
        let health: Double?      // max capacity / design capacity
        let cycles: Int?
        let temperature: Double? // °C
        let adapterWatts: Int?
        let powerDraw: Double?   // W, positive while discharging
        let condition: String
    }

    private var viewers = 0
    private var timer: Timer?
    private var lastCPU: [UInt32]?
    private var lastNet: (inBytes: UInt64, outBytes: UInt64, at: Date)?
    private static let historyLength = 40

    func attach() { viewers += 1; if viewers == 1 { start() } }
    func detach() { viewers = max(viewers - 1, 0); if viewers == 0 { timer?.invalidate(); timer = nil } }

    private func start() {
        sample()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.sample() }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func sample() {
        sampleCPU()
        sampleMemory()
        sampleNetwork()
        thermal = ProcessInfo.processInfo.thermalState
        let w = Self.readWiFi()
        if w != wifi { wifi = w }
        let b = Self.readBattery()
        if b != battery { battery = b }
        let disk = DiskSpace.read()
        if disk.free != diskFree { diskFree = disk.free }
        if disk.total != diskTotal { diskTotal = disk.total }
    }

    // MARK: CPU

    private func sampleCPU() {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)) }
        let ticks = (0..<Int(infoCount)).map { UInt32(bitPattern: info[$0]) }
        if let last = lastCPU, last.count == ticks.count {
            var busy: UInt64 = 0, total: UInt64 = 0
            for core in 0..<Int(count) {
                let base = core * Int(CPU_STATE_MAX)
                let user = UInt64(ticks[base + Int(CPU_STATE_USER)] &- last[base + Int(CPU_STATE_USER)])
                let system = UInt64(ticks[base + Int(CPU_STATE_SYSTEM)] &- last[base + Int(CPU_STATE_SYSTEM)])
                let nice = UInt64(ticks[base + Int(CPU_STATE_NICE)] &- last[base + Int(CPU_STATE_NICE)])
                let idle = UInt64(ticks[base + Int(CPU_STATE_IDLE)] &- last[base + Int(CPU_STATE_IDLE)])
                busy += user + system + nice
                total += user + system + nice + idle
            }
            cpu = total > 0 ? Double(busy) / Double(total) : 0
            cpuHistory = Array((cpuHistory + [cpu]).suffix(Self.historyLength))
        }
        lastCPU = ticks
    }

    // MARK: memory

    private func sampleMemory() {
        var stats = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size) }
        }
        guard result == KERN_SUCCESS else { return }
        let page = Double(vm_kernel_page_size)
        // What Activity Monitor calls "Memory Used": app memory + wired + compressed.
        let app = Double(stats.internal_page_count) - Double(stats.purgeable_count)
        memoryUsed = (app + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
        var level: Int32 = 0
        var len = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &len, nil, 0) == 0 {
            memoryPressure = level >= 4 ? .critical : level >= 2 ? .warning : .normal
        }
    }

    // MARK: network

    private func sampleNetwork() {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return }
        defer { freeifaddrs(ifaddr) }
        var inBytes: UInt64 = 0, outBytes: UInt64 = 0
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let a = p {
            let flags = Int32(a.pointee.ifa_flags)
            let name = String(cString: a.pointee.ifa_name)
            if a.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
               name.hasPrefix("en"), let data = a.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                inBytes += UInt64(data.pointee.ifi_ibytes)
                outBytes += UInt64(data.pointee.ifi_obytes)
            }
            p = a.pointee.ifa_next
        }
        let now = Date()
        if let last = lastNet {
            let dt = max(now.timeIntervalSince(last.at), 0.5)
            // The 32-bit counters wrap; a negative step means a wrap, not traffic.
            let dIn = inBytes >= last.inBytes ? Double(inBytes - last.inBytes) : 0
            let dOut = outBytes >= last.outBytes ? Double(outBytes - last.outBytes) : 0
            download = dIn / dt
            upload = dOut / dt
            downloadHistory = Array((downloadHistory + [download]).suffix(Self.historyLength))
            uploadHistory = Array((uploadHistory + [upload]).suffix(Self.historyLength))
        }
        lastNet = (inBytes, outBytes, now)
    }

    private static func readWiFi() -> WiFi? {
        guard let i = CWWiFiClient.shared().interface(), i.powerOn(), i.rssiValue() != 0 else { return nil }
        let band: String
        switch i.wlanChannel()?.channelBand {
        case .band2GHz: band = "2.4 GHz"
        case .band5GHz: band = "5 GHz"
        case .band6GHz: band = "6 GHz"
        default: band = "Wi-Fi"
        }
        return WiFi(rssi: i.rssiValue(), rate: i.transmitRate(), band: band)
    }

    // MARK: battery

    static func readBattery() -> BatteryHealth? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        // Newer macOS keeps most figures inside a nested "BatteryData" record; look there too.
        var nested = IORegistryEntryCreateCFProperty(service, "BatteryData" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any] ?? [:]
        // Some figures (temperature among them) live in a child entry's record.
        var children: io_iterator_t = 0
        if IORegistryEntryGetChildIterator(service, kIOServicePlane, &children) == KERN_SUCCESS {
            var child = IOIteratorNext(children)
            while child != 0 {
                if let more = IORegistryEntryCreateCFProperty(child, "BatteryData" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? [String: Any] {
                    nested.merge(more) { current, _ in current }
                }
                IOObjectRelease(child)
                child = IOIteratorNext(children)
            }
            IOObjectRelease(children)
        }
        func prop<T>(_ key: String) -> T? {
            if let v = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? T { return v }
            return nested[key] as? T
        }
        let design: Int? = prop("DesignCapacity")
        // "Maximum Capacity" in System Settings is the nominal full charge against the design.
        let rawMax: Int? = prop("NominalChargeCapacity") ?? prop("AppleRawMaxCapacity")
        let health = (design.flatMap { d in rawMax.map { Double($0) / Double(max(d, 1)) } }).map { min($0, 1) }
        let temp: Int? = prop("Temperature") ?? prop("VirtualTemperature")
        let amps: Int? = prop("InstantAmperage") ?? prop("Amperage")
        let volts: Int? = prop("Voltage")
        let adapter: [String: Any]? = prop("AdapterDetails")
        let watts = adapter?["Watts"] as? Int
        var draw: Double?
        if let a = amps, let v = volts { draw = -Double(Int16(truncatingIfNeeded: a)) * Double(v) / 1_000_000 }
        var condition = "Normal"
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
           let first = list.first,
           let desc = IOPSGetPowerSourceDescription(blob, first)?.takeUnretainedValue() as? [String: Any],
           let h = desc[kIOPSBatteryHealthKey] as? String {
            condition = h == kIOPSGoodValue ? "Normal" : (h == kIOPSFairValue ? "Fair" : "Service recommended")
        }
        return BatteryHealth(health: health, cycles: prop("CycleCount"), temperature: temp.map { Double($0) / 100 },
                             adapterWatts: (watts ?? 0) > 0 ? watts : nil, powerDraw: draw, condition: condition)
    }

    // MARK: storage


    // MARK: formatting

    static func rate(_ bytesPerSecond: Double) -> (value: String, unit: String) {
        let bits = bytesPerSecond * 8
        if bits >= 1_000_000_000 { return (String(format: "%.1f", bits / 1_000_000_000), "Gb/s") }
        if bits >= 1_000_000 { return (String(format: bits >= 100_000_000 ? "%.0f" : "%.1f", bits / 1_000_000), "Mb/s") }
        if bits >= 1_000 { return (String(format: "%.0f", bits / 1_000), "kb/s") }
        return ("0", "kb/s")
    }

    static func bytes(_ b: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .memory)
    }
}

/// Apple's own network test (`/usr/bin/networkQuality`): download, upload and
/// responsiveness. Runs only when asked — it moves real data for about 15 seconds.
final class SpeedTest: ObservableObject {
    static let shared = SpeedTest()

    struct Result: Codable, Equatable {
        let download: Double   // bits/s
        let upload: Double
        let rpm: Int?          // round trips per minute (responsiveness)
        var latency: Double? = nil   // ms, idle round trip
        let date: Date
    }

    @Published private(set) var running = false
    @Published private(set) var last: Result?
    @Published private(set) var error: String?

    init() {
        if let data = UserDefaults.standard.data(forKey: "speedTest"),
           let r = try? JSONDecoder().decode(Result.self, from: data) { last = r }
    }

    func run() {
        guard !running else { return }
        running = true
        error = nil
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
            p.arguments = ["-c", "-s"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            var result: Result?
            var failure: String?
            do {
                try p.run()
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let dl = json["dl_throughput"] as? Double {
                    let ul = json["ul_throughput"] as? Double ?? 0
                    let rpm = (json["responsiveness"] as? Double) ?? (json["dl_responsiveness"] as? Double)
                    result = Result(download: dl, upload: ul, rpm: rpm.map { Int($0) },
                                    latency: json["base_rtt"] as? Double, date: Date())
                } else {
                    failure = "Couldn't reach Apple's test servers"
                }
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async {
                self.running = false
                if let result {
                    self.last = result
                    UserDefaults.standard.set(try? JSONEncoder().encode(result), forKey: "speedTest")
                } else {
                    self.error = failure
                }
            }
        }
    }
}

/// Free and total space on the startup disk, shared by every page that shows it.
///
/// "Available for important usage" makes macOS work out purgeable space, which is slow; asked
/// every two seconds while the Today or Mac page was open, it was most of the CPU those pages
/// used. Free space hardly moves in a minute, so one reading serves for that long.
enum DiskSpace {
    private static let lock = NSLock()
    private static var cached: (free: Double, total: Double, at: Date)?
    static let maxAge: TimeInterval = 60

    static func read(now: Date = Date()) -> (free: Double, total: Double) {
        lock.lock(); defer { lock.unlock() }
        if let c = cached, now.timeIntervalSince(c.at) < maxAge { return (c.free, c.total) }
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        let reading = (free: Double(v?.volumeAvailableCapacityForImportantUsage ?? 0), total: Double(v?.volumeTotalCapacity ?? 0))
        // A failed read isn't kept: try again next time.
        if reading.total > 0 { cached = (reading.free, reading.total, now) }
        return reading
    }
}
