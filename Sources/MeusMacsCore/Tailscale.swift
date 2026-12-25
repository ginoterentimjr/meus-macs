import Foundation

/// Conversa com o Tailscale instalado neste Mac, pela linha de comando do próprio app.
public enum Tailscale {
    private static let paths = [
        "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
        "/opt/homebrew/bin/tailscale",
        "/usr/local/bin/tailscale",
    ]

    public struct Rede: Sendable {
        /// Nome público deste Mac (ex.: mac-mini.tail1234.ts.net), sem o ponto final.
        public var nome: String
        /// Endereços IPv4 dos outros Macs ligados.
        public var macs: [String]
    }

    public static var instalado: Bool { caminho != nil }
    private static var caminho: String? { paths.first { FileManager.default.isExecutableFile(atPath: $0) } }

    /// Executa um comando e devolve o que ele escreveu. Nunca espera mais que `limite` segundos.
    /// Bloqueia: chamar fora da fila principal.
    public static func executar(_ argumentos: [String], limite: Double = 5) -> (saida: String, codigo: Int32)? {
        guard let caminho else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: caminho)
        process.arguments = argumentos
        var ambiente = ProcessInfo.processInfo.environment
        ambiente["TAILSCALE_BE_CLI"] = "1"      // o app da App Store: agir como linha de comando
        process.environment = ambiente
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + limite, execute: killer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        killer.cancel()
        return (String(decoding: data, as: UTF8.self), process.terminationStatus)
    }

    public static func rede() -> Rede? {
        guard let (texto, _) = executar(["status", "--json"]),
              let inicio = texto.firstIndex(of: "{"),
              let json = try? JSONSerialization.jsonObject(with: Data(texto[inicio...].utf8)) as? [String: Any],
              (json["BackendState"] as? String ?? "Running") == "Running" else { return nil }
        let eu = json["Self"] as? [String: Any]
        var nome = eu?["DNSName"] as? String ?? ""
        if nome.hasSuffix(".") { nome.removeLast() }
        let peers = json["Peer"] as? [String: [String: Any]] ?? [:]
        let macs = peers.values.compactMap { peer -> String? in
            guard (peer["OS"] as? String)?.lowercased() == "macos", (peer["Online"] as? Bool) ?? true else { return nil }
            return (peer["TailscaleIPs"] as? [String])?.first(where: isTailscaleIPv4)
        }
        return Rede(nome: nome.lowercased(), macs: macs)
    }

    // MARK: - Endereço público (Funnel)

    public enum ResultadoFunnel: Sendable {
        case ligado
        /// O Tailscale pede que o recurso seja liberado uma vez na conta, neste endereço.
        case precisaLiberar(String)
        case falhou(String)
    }

    /// Publica a porta local em https://nome-do-mac.ts.net. Não mexe se a porta 443 já serve outra coisa.
    public static func ligarFunnel(porta: UInt16) -> ResultadoFunnel {
        if let (texto, codigo) = executar(["funnel", "status", "--json"]), codigo == 0,
           let inicio = texto.firstIndex(of: "{"),
           let json = try? JSONSerialization.jsonObject(with: Data(texto[inicio...].utf8)) as? [String: Any],
           let tcp = json["TCP"] as? [String: Any], tcp["443"] != nil, !texto.contains("127.0.0.1:\(porta)") {
            return .falhou("O Tailscale deste Mac já publica outro serviço na porta 443. Nada foi alterado.")
        }
        guard let (texto, codigo) = executar(["funnel", "--bg", "--https=443", "http://127.0.0.1:\(porta)"], limite: 25) else {
            return .falhou("O Tailscale não está instalado neste Mac.")
        }
        if let r = texto.range(of: #"https://login\.tailscale\.com/\S+"#, options: .regularExpression) {
            return .precisaLiberar(String(texto[r]))
        }
        if codigo == 0 { return .ligado }
        let resumo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        return .falhou(resumo.isEmpty ? "O Tailscale não respondeu." : "O Tailscale respondeu: \(resumo.prefix(300))")
    }

    @discardableResult
    public static func desligarFunnel() -> Bool {
        executar(["funnel", "--https=443", "off"], limite: 15)?.codigo == 0
    }
}
