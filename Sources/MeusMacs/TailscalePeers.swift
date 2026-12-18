import Foundation
import MeusMacsCore

/// Descobre os outros Macs da sua rede Tailscale pelo próprio app do Tailscale
/// (comando "tailscale status --json"). Assim o painel acha os Macs mesmo que eles
/// nunca tenham estado na mesma rede local.
enum TailscalePeers {
    private static let cliPaths = [
        "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
        "/opt/homebrew/bin/tailscale",
        "/usr/local/bin/tailscale",
    ]

    /// Endereços IPv4 do Tailscale dos Macs ligados da sua rede (exceto este).
    static func onlineMacAddresses() async -> [String] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: run())
            }
        }
    }

    private static func run() -> [String] {
        guard let path = cliPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return [] }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["status", "--json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [] }

        // Não deixa o painel esperar mais de 5 s se o Tailscale não responder.
        let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: killer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        killer.cancel()

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let peers = json["Peer"] as? [String: [String: Any]] else { return [] }

        return peers.values.compactMap { peer in
            guard (peer["OS"] as? String)?.lowercased() == "macos",
                  (peer["Online"] as? Bool) ?? true else { return nil }
            return (peer["TailscaleIPs"] as? [String])?.first(where: isTailscaleIPv4)
        }
    }
}
