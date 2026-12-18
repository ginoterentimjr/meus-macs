import Foundation
import CoreGraphics
import IOKit.ps
import SystemConfiguration
import MeusMacsCore

/// Coleta as informações que o painel mostra em cada cartão.
final class SystemInfo {
    let id = hardwareUUID()
    let model: String = SystemInfo.sysctlString("hw.model") ?? "Mac"
    private(set) var modelName: String = "Mac"

    private let lock = NSLock()
    private var sharingCache: (date: Date, value: Bool)?

    init() {
        modelName = SystemInfo.guessModelName(model)
        // O nome comercial ("MacBook Air", "iMac") vem do system_profiler, que leva ~1 s: roda uma vez, em segundo plano.
        DispatchQueue.global(qos: .utility).async {
            if let name = SystemInfo.profilerModelName() {
                self.lock.lock()
                self.modelName = name
                self.lock.unlock()
            }
        }
    }

    func status() -> AgentStatus {
        lock.lock()
        let friendlyModel = modelName
        lock.unlock()

        let version = ProcessInfo.processInfo.operatingSystemVersion
        var osVersion = "macOS \(version.majorVersion).\(version.minorVersion)"
        if version.patchVersion > 0 { osVersion += ".\(version.patchVersion)" }

        return AgentStatus(
            id: id,
            computerName: Self.computerName(),
            localHostName: Self.localHostName(),
            model: model,
            modelName: friendlyModel,
            osVersion: osVersion,
            userName: NSFullUserName(),
            uptimeSeconds: ProcessInfo.processInfo.systemUptime,
            idleSeconds: Self.idleSeconds(),
            screenLocked: Self.isScreenLocked(),
            battery: Self.battery(),
            screenSharingOn: screenSharingOn(),
            screenCapturePermission: CGPreflightScreenCaptureAccess(),
            tailscaleIPs: Self.tailscaleIPs(),
            agentVersion: MeusMacs.agentVersion
        )
    }

    // MARK: - Nome e rede

    static func computerName() -> String {
        (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? Host.current().localizedName ?? "Mac"
    }

    static func localHostName() -> String {
        if let name = SCDynamicStoreCopyLocalHostName(nil) as String? {
            return name + ".local"
        }
        return ProcessInfo.processInfo.hostName
    }

    static func tailscaleIPs() -> [String] {
        var result: [String] = []
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return [] }
        defer { freeifaddrs(addresses) }

        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let address = pointer.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let ok = getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                                 nil, 0, NI_NUMERICHOST)
            guard ok == 0 else { continue }
            let ip = String(cString: host)
            if isTailscaleIPv4(ip) && !result.contains(ip) { result.append(ip) }
        }
        return result
    }

    // MARK: - Uso e tela

    static func idleSeconds() -> Double {
        let anyInput = CGEventType(rawValue: ~0) ?? .mouseMoved
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    static func isScreenLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    /// O Compartilhamento de Tela está ligado se a porta 5900 aceita conexão neste Mac. Resultado guardado por 60 s.
    func screenSharingOn() -> Bool {
        lock.lock()
        if let cache = sharingCache, Date().timeIntervalSince(cache.date) < 60 {
            lock.unlock()
            return cache.value
        }
        lock.unlock()

        let value = Self.isLocalPortOpen(5900)
        lock.lock()
        sharingCache = (Date(), value)
        lock.unlock()
        return value
    }

    static func isLocalPortOpen(_ port: UInt16) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    // MARK: - Bateria

    static func battery() -> AgentStatus.Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }

        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (description["Type"] as? String) == "InternalBattery" else { continue }
            let current = description["Current Capacity"] as? Int ?? 0
            let maximum = max(description["Max Capacity"] as? Int ?? 100, 1)
            return AgentStatus.Battery(
                percent: Int((Double(current) / Double(maximum) * 100).rounded()),
                charging: description["Is Charging"] as? Bool ?? false,
                onAC: (description["Power Source State"] as? String) == "AC Power"
            )
        }
        return nil   // Mac de mesa (iMac, Mac mini): sem bateria
    }

    // MARK: - Modelo

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    static func guessModelName(_ model: String) -> String {
        let lower = model.lowercased()
        if lower.contains("macbookair") { return "MacBook Air" }
        if lower.contains("macbookpro") { return "MacBook Pro" }
        if lower.contains("macbook") { return "MacBook" }
        if lower.contains("imac") { return "iMac" }
        if lower.contains("macmini") { return "Mac mini" }
        if lower.contains("macpro") { return "Mac Pro" }
        return "Mac"
    }

    static func profilerModelName() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPHardwareDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["SPHardwareDataType"] as? [[String: Any]],
              let name = items.first?["machine_name"] as? String, !name.isEmpty else { return nil }
        return name
    }
}
