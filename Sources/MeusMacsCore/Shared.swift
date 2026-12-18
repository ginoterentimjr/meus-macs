import Foundation
import IOKit

/// Constantes compartilhadas entre o painel e o agente.
public enum MeusMacs {
    public static let serviceType = "_meusmacs._tcp"
    public static let defaultPort: UInt16 = 47800
    public static let agentVersion = "1.0"
    public static let agentLabel = "com.ginoterentim.meusmacs.agent"

    /// Pasta de configuração: ~/Library/Application Support/MeusMacs
    public static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("MeusMacs", isDirectory: true)
    }

    public static var agentConfigURL: URL {
        supportDirectory.appendingPathComponent("agent.json")
    }
}

/// Configuração do agente, gravada pelo script de instalação.
public struct AgentConfig: Codable, Sendable {
    public var token: String
    public var port: UInt16
    /// Se falso, o agente só responde a conexões vindas do Tailscale (100.64.0.0/10) e do próprio Mac.
    public var allowLAN: Bool

    public init(token: String, port: UInt16 = MeusMacs.defaultPort, allowLAN: Bool = true) {
        self.token = token
        self.port = port
        self.allowLAN = allowLAN
    }

    public static func load() -> AgentConfig? {
        guard let data = try? Data(contentsOf: MeusMacs.agentConfigURL) else { return nil }
        return try? JSONDecoder().decode(AgentConfig.self, from: data)
    }
}

/// O que o agente devolve em GET /status.
public struct AgentStatus: Codable, Sendable, Equatable {
    public struct Battery: Codable, Sendable, Equatable {
        public var percent: Int
        public var charging: Bool
        public var onAC: Bool

        public init(percent: Int, charging: Bool, onAC: Bool) {
            self.percent = percent
            self.charging = charging
            self.onAC = onAC
        }
    }

    public var id: String
    public var computerName: String
    public var localHostName: String
    public var model: String
    public var modelName: String
    public var osVersion: String
    public var userName: String
    public var uptimeSeconds: Double
    public var idleSeconds: Double
    public var screenLocked: Bool
    public var battery: Battery?
    public var screenSharingOn: Bool
    public var screenCapturePermission: Bool
    public var tailscaleIPs: [String]
    public var agentVersion: String

    public init(
        id: String, computerName: String, localHostName: String, model: String, modelName: String,
        osVersion: String, userName: String, uptimeSeconds: Double, idleSeconds: Double,
        screenLocked: Bool, battery: Battery?, screenSharingOn: Bool, screenCapturePermission: Bool,
        tailscaleIPs: [String], agentVersion: String
    ) {
        self.id = id
        self.computerName = computerName
        self.localHostName = localHostName
        self.model = model
        self.modelName = modelName
        self.osVersion = osVersion
        self.userName = userName
        self.uptimeSeconds = uptimeSeconds
        self.idleSeconds = idleSeconds
        self.screenLocked = screenLocked
        self.battery = battery
        self.screenSharingOn = screenSharingOn
        self.screenCapturePermission = screenCapturePermission
        self.tailscaleIPs = tailscaleIPs
        self.agentVersion = agentVersion
    }
}

/// UUID de hardware do Mac: identifica a mesma máquina vista por caminhos diferentes (rede local e Tailscale).
public func hardwareUUID() -> String {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
    guard service != 0 else { return "desconhecido" }
    defer { IOObjectRelease(service) }
    let value = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)
    return (value?.takeRetainedValue() as? String) ?? "desconhecido"
}

/// Endereço IPv4 dentro da faixa do Tailscale (100.64.0.0/10)?
public func isTailscaleIPv4(_ ip: String) -> Bool {
    let parts = ip.split(separator: ".").compactMap { Int($0) }
    return parts.count == 4 && parts[0] == 100 && (64...127).contains(parts[1])
}

/// Endereço IPv6 do Tailscale (fd7a:115c:a1e0::/48)?
public func isTailscaleIPv6(_ ip: String) -> Bool {
    ip.lowercased().hasPrefix("fd7a:115c:a1e0:")
}
