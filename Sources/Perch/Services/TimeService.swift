import Foundation
import Network
import Combine
import AppKit

/// The clock the Clock tile shows: the Mac's time zone (which macOS sets from your
/// location when "Set time zone automatically" is on), corrected against Apple's time
/// server over SNTP so the readout matches time.apple.com rather than trusting the
/// local clock blindly.
final class TimeService: ObservableObject {
    struct Sync: Equatable {
        let server: String
        let address: String?
        /// Apple time minus Mac time, in seconds.
        let offset: TimeInterval
        let roundTrip: TimeInterval
        let at: Date
    }

    @Published private(set) var sync: Sync?
    @Published private(set) var lastError: String?
    @Published private(set) var timeZone = TimeZone.autoupdatingCurrent

    /// The same server macOS itself syncs from, so Perch and the menu bar agree.
    let server: String = TimeService.systemTimeServer() ?? "time.apple.com"

    private var timer: Timer?
    private var connection: NWConnection?
    private var observers: [NSObjectProtocol] = []

    /// Now, according to Apple's clock.
    var now: Date { Date().addingTimeInterval(sync?.offset ?? 0) }

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.refresh() }

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.timeZone = TimeZone.autoupdatingCurrent
        })
        observers.append(center.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() })
    }

    func stop() {
        timer?.invalidate()
        connection?.cancel()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }

    /// One SNTP exchange (RFC 4330). Results land on the main thread.
    func refresh() {
        connection?.cancel()
        let connection = NWConnection(host: NWEndpoint.Host(server), port: 123, using: .udp)
        self.connection = connection
        let server = self.server
        var finished = false

        func finish(_ result: Result<Sync, Error>) {
            DispatchQueue.main.async { [weak self] in
                guard !finished else { return }
                finished = true
                connection.cancel()
                switch result {
                case .success(let sync):
                    self?.sync = sync
                    self?.lastError = nil
                case .failure(let error):
                    self?.lastError = error.localizedDescription
                }
            }
        }

        connection.stateUpdateHandler = { state in
            guard case .ready = state else {
                if case .failed(let error) = state { finish(.failure(error)) }
                return
            }
            var packet = Data(count: 48)
            packet[0] = 0x23                      // LI 0, version 4, mode 3 (client)
            let t1 = Date()
            packet.replaceSubrange(40..<48, with: Self.ntpBytes(t1))
            connection.send(content: packet, completion: .contentProcessed { error in
                if let error { finish(.failure(error)) }
            })
            connection.receiveMessage { data, _, _, error in
                let t4 = Date()
                if let error { return finish(.failure(error)) }
                guard let data, data.count >= 48,
                      let t2 = Self.date(fromNTP: data, at: 32),
                      let t3 = Self.date(fromNTP: data, at: 40) else {
                    return finish(.failure(SyncError.badReply))
                }
                let offset = (t2.timeIntervalSince(t1) + t3.timeIntervalSince(t4)) / 2
                let roundTrip = t4.timeIntervalSince(t1) - t3.timeIntervalSince(t2)
                var address: String?
                if case .hostPort(let host, _) = connection.currentPath?.remoteEndpoint {
                    address = "\(host)".components(separatedBy: "%").first
                }
                finish(.success(Sync(server: server, address: address, offset: offset, roundTrip: roundTrip, at: Date())))
            }
        }
        connection.start(queue: .global(qos: .utility))

        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            finish(.failure(SyncError.timedOut))
        }
    }

    enum SyncError: LocalizedError {
        case timedOut, badReply
        var errorDescription: String? {
            switch self {
            case .timedOut: return "No reply from the time server"
            case .badReply: return "The time server sent an unreadable reply"
            }
        }
    }

    // MARK: NTP timestamps

    /// Seconds between the NTP epoch (1900) and the Unix epoch (1970).
    private static let epochDelta: Double = 2_208_988_800

    private static func ntpBytes(_ date: Date) -> Data {
        let seconds = date.timeIntervalSince1970 + epochDelta
        let whole = UInt32(seconds)
        let fraction = UInt32((seconds - Double(whole)) * 4_294_967_296)
        var data = Data()
        withUnsafeBytes(of: whole.bigEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: fraction.bigEndian) { data.append(contentsOf: $0) }
        return data
    }

    private static func date(fromNTP data: Data, at offset: Int) -> Date? {
        let bytes = [UInt8](data[data.startIndex + offset ..< data.startIndex + offset + 8])
        let whole = bytes[0..<4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        let fraction = bytes[4..<8].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard whole != 0 else { return nil }
        return Date(timeIntervalSince1970: Double(whole) - epochDelta + Double(fraction) / 4_294_967_296)
    }

    /// Reads the `server` line macOS writes to /etc/ntp.conf (e.g. time.asia.apple.com).
    private static func systemTimeServer() -> String? {
        guard let conf = try? String(contentsOfFile: "/etc/ntp.conf", encoding: .utf8) else { return nil }
        for line in conf.split(separator: "\n") {
            let parts = line.split(separator: " ")
            if parts.count >= 2, parts[0] == "server" { return String(parts[1]) }
        }
        return nil
    }
}
