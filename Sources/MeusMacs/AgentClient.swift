import Foundation
import MeusMacsCore

/// Um caminho até um agente: pela rede local (Bonjour), por um endereço digitado ou pelo Tailscale.
struct AgentEndpoint: Hashable, Codable, Sendable {
    enum Route: String, Codable, Sendable {
        case local, manual, tailscale

        /// Menor é melhor: a rede local é a mais rápida.
        var rank: Int {
            switch self {
            case .local: return 0
            case .manual: return 1
            case .tailscale: return 2
            }
        }

        var label: String {
            switch self {
            case .local: return "Rede local"
            case .manual: return "Endereço manual"
            case .tailscale: return "Tailscale"
            }
        }

        var symbol: String {
            switch self {
            case .local: return "wifi"
            case .manual: return "link"
            case .tailscale: return "globe"
            }
        }
    }

    var host: String
    var port: UInt16
    var route: Route

    /// Aceita "imac", "100.101.1.2", "imac.tail1234.ts.net" ou "host:porta".
    static func parse(_ text: String, route: Route) -> AgentEndpoint? {
        var host = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, !host.hasPrefix("#") else { return nil }
        for prefix in ["http://", "https://", "vnc://"] where host.lowercased().hasPrefix(prefix) {
            host = String(host.dropFirst(prefix.count))
        }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var port = MeusMacs.defaultPort
        // "host:porta" (só quando há um único ":", para não confundir com IPv6)
        if host.filter({ $0 == ":" }).count == 1, let colon = host.lastIndex(of: ":"),
           let parsed = UInt16(host[host.index(after: colon)...]) {
            port = parsed
            host = String(host[..<colon])
        }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !host.isEmpty else { return nil }
        return AgentEndpoint(host: host, port: port, route: route)
    }

    /// Host pronto para ir numa URL (IPv6 entre colchetes).
    var urlHost: String {
        host.contains(":") ? "[\(host)]" : host
    }
}

enum AgentError: LocalizedError {
    case unauthorized
    case badResponse
    case server(Int, String)

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "Token inválido"
        case .badResponse: return "Resposta inesperada do agente"
        case .server(_, let message): return message
        }
    }
}

/// Conversa com o MeusMacsAgent de um Mac.
struct AgentClient: Sendable {
    let token: String

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 3
        configuration.timeoutIntervalForResource = 6
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        configuration.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: configuration)
    }()

    func status(_ endpoint: AgentEndpoint) async throws -> AgentStatus {
        let data = try await request(endpoint, path: "/status")
        do {
            return try JSONDecoder().decode(AgentStatus.self, from: data)
        } catch {
            throw AgentError.badResponse
        }
    }

    func screenshot(_ endpoint: AgentEndpoint, width: Int) async throws -> Data {
        try await request(endpoint, path: "/screen.jpg?w=\(width)")
    }

    func requestUpdate(_ endpoint: AgentEndpoint) async throws {
        _ = try await request(endpoint, path: "/update", method: "POST")
    }

    func restart(_ endpoint: AgentEndpoint) async throws {
        _ = try await request(endpoint, path: "/restart", method: "POST")
    }

    private func request(_ endpoint: AgentEndpoint, path: String, method: String = "GET") async throws -> Data {
        guard let url = URL(string: "http://\(endpoint.urlHost):\(endpoint.port)\(path)") else {
            throw AgentError.badResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AgentError.badResponse }
        switch http.statusCode {
        case 200:
            return data
        case 401:
            throw AgentError.unauthorized
        default:
            let message = (try? JSONDecoder().decode([String: String].self, from: data))?["mensagem"]
            throw AgentError.server(http.statusCode, message ?? "Erro \(http.statusCode)")
        }
    }
}
