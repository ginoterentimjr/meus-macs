import Foundation
import MeusMacsCore

/// Descobre os outros Macs da sua rede Tailscale pelo próprio app do Tailscale. Assim o painel
/// acha os Macs mesmo que eles nunca tenham estado na mesma rede local.
enum TailscalePeers {
    /// Endereços IPv4 do Tailscale dos Macs ligados da sua rede (exceto este).
    static func onlineMacAddresses() async -> [String] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: Tailscale.rede()?.macs ?? [])
            }
        }
    }
}
