import Foundation
import Network
import MeusMacsCore

struct HTTPRequest {
    var method: String
    var path: String
    var query: [String: String]
    var headers: [String: String]   // chaves em minúsculas
    var remoteHost: String
}

struct HTTPResponse {
    var status: Int
    var contentType: String
    var body: Data

    static func json<T: Encodable>(_ value: T, status: Int = 200) -> HTTPResponse {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(value)) ?? Data("{}".utf8)
        return HTTPResponse(status: status, contentType: "application/json; charset=utf-8", body: data)
    }

    static func message(_ text: String, status: Int) -> HTTPResponse {
        json(["mensagem": text], status: status)
    }

    static func jpeg(_ data: Data) -> HTTPResponse {
        HTTPResponse(status: 200, contentType: "image/jpeg", body: data)
    }

    var reason: String {
        switch status {
        case 200: return "OK"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 503: return "Service Unavailable"
        default: return "Error"
        }
    }
}

/// Servidor HTTP/1.1 mínimo sobre Network.framework, que também anuncia o serviço por Bonjour.
final class HTTPServer {
    typealias Handler = (HTTPRequest, @escaping (HTTPResponse) -> Void) -> Void

    private let listener: NWListener
    private let queue = DispatchQueue(label: "meusmacs.agent.http")
    private let allowLAN: Bool
    private let handler: Handler

    init(port: UInt16, service: NWListener.Service?, allowLAN: Bool, handler: @escaping Handler) throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw NSError(domain: "MeusMacs", code: 1, userInfo: [NSLocalizedDescriptionKey: "Porta inválida"])
        }
        listener = try NWListener(using: params, on: nwPort)
        listener.service = service
        self.allowLAN = allowLAN
        self.handler = handler
    }

    func start() {
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                agentLog("Ouvindo na porta \(self.listener.port?.rawValue ?? 0)")
            case .failed(let error):
                agentLog("Falha no servidor: \(error). Encerrando para o launchd reiniciar.")
                exit(1)
            default:
                break
            }
        }
        listener.serviceRegistrationUpdateHandler = { change in
            if case .add(let endpoint) = change {
                agentLog("Anunciado na rede local como \(endpoint)")
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
    }

    // MARK: - Conexões

    private func accept(_ connection: NWConnection) {
        let remote = Self.hostString(connection.endpoint)
        if !isAllowed(remote) {
            agentLog("Conexão recusada de \(remote) (só Tailscale permitido)")
            connection.cancel()
            return
        }
        connection.start(queue: queue)
        receive(on: connection, buffer: Data(), remote: remote)
    }

    private func receive(on connection: NWConnection, buffer: Data, remote: String) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }

            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[buffer.startIndex..<end.lowerBound], as: UTF8.self)
                guard let request = Self.parse(head, remote: remote) else {
                    self.send(.message("Requisição inválida", status: 400), on: connection)
                    return
                }
                self.handler(request) { response in
                    self.queue.async { self.send(response, on: connection) }
                }
            } else if isComplete || error != nil || buffer.count > 65_536 {
                connection.cancel()
            } else {
                self.receive(on: connection, buffer: buffer, remote: remote)
            }
        }
    }

    private func send(_ response: HTTPResponse, on connection: NWConnection) {
        var head = "HTTP/1.1 \(response.status) \(response.reason)\r\n"
        head += "Content-Type: \(response.contentType)\r\n"
        head += "Content-Length: \(response.body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(response.body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - Utilidades

    private func isAllowed(_ host: String) -> Bool {
        if allowLAN { return true }
        let h = host.lowercased()
        if h == "127.0.0.1" || h == "::1" { return true }
        return isTailscaleIPv4(h) || isTailscaleIPv6(h)
    }

    static func hostString(_ endpoint: NWEndpoint) -> String {
        guard case .hostPort(let host, _) = endpoint else { return "\(endpoint)" }
        var text: String
        switch host {
        case .ipv4(let address): text = "\(address)"
        case .ipv6(let address): text = "\(address)"
        case .name(let name, _): text = name
        @unknown default: text = "\(host)"
        }
        // Remove o sufixo de interface (ex.: "%en0") e o prefixo IPv4 mapeado em IPv6.
        if let percent = text.firstIndex(of: "%") { text = String(text[..<percent]) }
        if text.hasPrefix("::ffff:") { text = String(text.dropFirst(7)) }
        return text
    }

    static func parse(_ head: String, remote: String) -> HTTPRequest? {
        let lines = head.components(separatedBy: "\r\n")
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ")
        guard parts.count >= 2 else { return nil }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        let target = String(parts[1])
        let components = URLComponents(string: "http://agente\(target)")
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            query[item.name] = item.value ?? ""
        }
        return HTTPRequest(
            method: String(parts[0]).uppercased(),
            path: components?.path ?? target,
            query: query,
            headers: headers,
            remoteHost: remote
        )
    }
}

/// Comparação em tempo constante, para não vazar o token por tempo de resposta.
func constantTimeEquals(_ a: String, _ b: String) -> Bool {
    let x = Array(a.utf8), y = Array(b.utf8)
    guard x.count == y.count else { return false }
    var diff: UInt8 = 0
    for i in 0..<x.count { diff |= x[i] ^ y[i] }
    return diff == 0
}

func agentLog(_ text: String) {
    let formatter = ISO8601DateFormatter()
    formatter.timeZone = .current
    print("[\(formatter.string(from: Date()))] \(text)")
}
