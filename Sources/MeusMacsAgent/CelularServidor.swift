import CryptoKit
import Foundation
import Network
import MeusMacsCore

/// O painel do celular. Escuta só em 127.0.0.1: quem o publica, com https, é o Tailscale (Funnel).
/// Fica separado do servidor dos Macs, que nunca é publicado, e não aceita o token dos Macs:
/// cada celular entra com a própria chave, e só depois de autorizado.
final class CelularServidor: @unchecked Sendable {
    static let cookie = "__Host-meusmacs"

    private let cadastro: CelularCadastro
    private let frota: CelularFrota
    private let portaAgente: UInt16
    private let web: URL
    private let queue = DispatchQueue(label: "meusmacs.agent.celular")
    private var listener: NWListener?
    private var abertas = 0
    private var pontes: [ObjectIdentifier: (ponte: CelularPonte, aparelho: String)] = [:]

    init(cadastro: CelularCadastro, frota: CelularFrota, portaAgente: UInt16, web: URL) {
        self.cadastro = cadastro; self.frota = frota; self.portaAgente = portaAgente; self.web = web
        cadastro.aoRemover = { [weak self] id in self?.derrubar(id) }
    }

    func ligar() {
        queue.async { [self] in
            guard listener == nil else { return }
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: MeusMacs.portaCelular)!)
            guard let l = try? NWListener(using: params) else { return agentLog("Celular: não foi possível abrir a porta \(MeusMacs.portaCelular)") }
            l.stateUpdateHandler = { [weak self] s in
                switch s {
                case .ready: agentLog("Celular: painel pronto em 127.0.0.1:\(MeusMacs.portaCelular)")
                case .failed(let e):
                    agentLog("Celular: falha no servidor: \(e)")
                    self?.listener = nil
                    self?.queue.asyncAfter(deadline: .now() + 10) { if self?.cadastro.ligado == true { self?.ligar() } }
                default: break
                }
            }
            l.newConnectionHandler = { [weak self] c in self?.aceitar(c) }
            l.start(queue: queue)
            listener = l
        }
    }

    func desligar() {
        queue.async { [self] in
            listener?.cancel(); listener = nil
            pontes.values.forEach { $0.ponte.encerrar() }
        }
    }

    private func derrubar(_ aparelho: String) {
        queue.async { [self] in pontes.values.filter { $0.aparelho == aparelho }.forEach { $0.ponte.encerrar() } }
    }

    // MARK: - Conexões

    private final class Pedido { var respondido = false }

    private func aceitar(_ c: NWConnection) {
        guard abertas < 60 else { c.cancel(); return }
        abertas += 1
        var contada = true
        c.stateUpdateHandler = { [weak self] s in
            switch s {
            case .cancelled: if contada { contada = false; self?.abertas -= 1 }
            case .failed: c.cancel()
            default: break
            }
        }
        c.start(queue: queue)
        let pedido = Pedido()
        queue.asyncAfter(deadline: .now() + 10) { if !pedido.respondido { c.cancel() } }   // quem não conclui o pedido sai
        receber(c, Data(), pedido)
    }

    private func receber(_ c: NWConnection, _ acumulado: Data, _ pedido: Pedido) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, fim, erro in
            guard let self else { return }
            var buffer = acumulado
            if let data { buffer.append(data) }
            if let r = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[buffer.startIndex..<r.lowerBound], as: UTF8.self)
                guard let req = HTTPServer.parse(head, remote: "celular") else { return self.enviar(c, .message("Requisição inválida", status: 400)) }
                let tamanho = Int(req.headers["content-length"] ?? "0") ?? -1
                guard (0...4096).contains(tamanho), req.headers["transfer-encoding"] == nil else {
                    pedido.respondido = true
                    return self.enviar(c, .message("Requisição inválida", status: 400))
                }
                let corpo = Data(buffer[r.upperBound...])
                if corpo.count >= tamanho {
                    pedido.respondido = true
                    return self.atender(c, req, corpo)
                }
            }
            if fim || erro != nil || buffer.count > 32_768 { c.cancel() } else { self.receber(c, buffer, pedido) }
        }
    }

    private func enviar(_ c: NWConnection, _ r: HTTPResponse, _ extras: [String] = [], cache: String = "no-store") {
        var head = "HTTP/1.1 \(r.status) \(r.reason)\r\nContent-Type: \(r.contentType)\r\nContent-Length: \(r.body.count)\r\nCache-Control: \(cache)\r\n"
        head += "X-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\nX-Frame-Options: DENY\r\nX-Robots-Tag: noindex, nofollow\r\n"
        head += "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' blob: data:; font-src 'self'; connect-src 'self'; manifest-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'\r\n"
        for e in extras { head += e + "\r\n" }
        head += "Connection: close\r\n\r\n"
        var tudo = Data(head.utf8); tudo.append(r.body)
        c.send(content: tudo, completion: .contentProcessed { _ in c.cancel() })
    }

    // MARK: - Rotas

    private static let arquivos: [String: (String, String)] = [
        "/": ("index.html", "text/html; charset=utf-8"), "/entrar": ("index.html", "text/html; charset=utf-8"),
        "/app.js": ("app.js", "text/javascript; charset=utf-8"), "/novnc.js": ("novnc.js", "text/javascript; charset=utf-8"),
        "/app.css": ("app.css", "text/css; charset=utf-8"), "/manifest.json": ("manifest.json", "application/manifest+json"),
        "/icone-180.png": ("icone-180.png", "image/png"), "/icone-512.png": ("icone-512.png", "image/png"), "/logo.png": ("logo.png", "image/png"),
        "/Poppins-Regular.ttf": ("Poppins-Regular.ttf", "font/ttf"), "/Poppins-Medium.ttf": ("Poppins-Medium.ttf", "font/ttf"),
        "/Poppins-Bold.ttf": ("Poppins-Bold.ttf", "font/ttf"),
    ]

    private func hostValido(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == cadastro.endereco || host == "127.0.0.1:\(MeusMacs.portaCelular)" || host == "localhost:\(MeusMacs.portaCelular)"
    }

    /// Só o próprio painel pode pedir algo: outra página aberta no celular não consegue.
    private func mesmaOrigem(_ req: HTTPRequest) -> Bool {
        guard let origem = req.headers["origin"], let host = req.headers["host"]?.lowercased() else { return false }
        return origem.lowercased() == "https://\(host)" || (origem.lowercased() == "http://\(host)" && !host.hasSuffix(".ts.net"))
    }

    private func chave(_ req: HTTPRequest) -> String? {
        for parte in (req.headers["cookie"] ?? "").split(separator: ";") {
            let t = parte.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix(Self.cookie + "=") { return String(t.dropFirst(Self.cookie.count + 1)) }
        }
        return nil
    }

    private func gravarChave(_ chave: String) -> String {
        "Set-Cookie: \(Self.cookie)=\(chave); Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=34560000"
    }

    private func atender(_ c: NWConnection, _ req: HTTPRequest, _ corpo: Data) {
        guard hostValido(req.headers["host"]) else { return enviar(c, .message("Não encontrado", status: 404)) }

        if req.method == "GET", let (nome, tipo) = Self.arquivos[req.path] {
            guard var data = try? Data(contentsOf: web.appendingPathComponent(nome)) else { return enviar(c, .message("Não encontrado", status: 404)) }
            // No iPhone, o aplicativo instalado tem armazenamento próprio: o código de cadastro vai junto no endereço inicial.
            if nome == "manifest.json", let codigo = req.query["codigo"], codigo.count == 10, codigo.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                data = Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: #""start_url": "/""#, with: "\"start_url\": \"/entrar#\(codigo)\"").utf8)
            }
            return enviar(c, HTTPResponse(status: 200, contentType: tipo, body: data), cache: tipo.hasPrefix("font") ? "max-age=604800" : "no-cache")
        }
        guard req.path.hasPrefix("/api/") else { return enviar(c, .message("Não encontrado", status: 404)) }
        if req.method == "POST", !mesmaOrigem(req) { return enviar(c, .message("Pedido recusado", status: 403)) }

        // Pedir cadastro: a única porta aberta a quem ainda não tem chave.
        if req.method == "POST", req.path == "/api/pedir" {
            struct Dados: Decodable { var codigo: String; var nome: String }
            let agente = (req.headers["user-agent"] ?? "").lowercased()
            let tipo = agente.contains("iphone") ? "iphone" : agente.contains("ipad") ? "ipad" : agente.contains("android") ? "android" : "outro"
            guard let d = try? JSONDecoder().decode(Dados.self, from: corpo), let r = cadastro.pedir(codigo: d.codigo, nome: d.nome, tipo: tipo) else {
                agentLog("Celular: código de cadastro inválido ou vencido")
                queue.asyncAfter(deadline: .now() + 1.5) { self.enviar(c, .message("Código inválido ou vencido. Gere outro no Mac.", status: 403)) }
                return
            }
            agentLog("Celular: \(d.nome.prefix(40)) pediu acesso e aguarda autorização")
            return enviar(c, .json(["estado": "pendente", "numero": r.numero]), [gravarChave(r.chave)])
        }

        guard let chave = chave(req), let aparelho = cadastro.aparelho(chave: chave) else {
            queue.asyncAfter(deadline: .now() + 0.5) { self.enviar(c, .json(["estado": "novo"], status: 401)) }
            return
        }
        if req.path == "/api/eu", req.method == "GET" {
            return enviar(c, .json(["estado": aparelho.autorizado ? "autorizado" : "pendente", "numero": aparelho.numero, "nome": aparelho.nome]), [gravarChave(chave)])
        }
        guard aparelho.autorizado else { return enviar(c, .json(["estado": "pendente"], status: 403)) }

        let mac = req.query["mac"] ?? ""
        switch (req.method, req.path) {
        case ("GET", "/api/macs"):
            Task { let m = await frota.macs(); self.responder(c, .json(m)) }
        case ("GET", "/api/tela"):
            let largura = min(max(Int(req.query["w"] ?? "") ?? 720, 160), 1600)
            Task {
                do { self.responder(c, .jpeg(try await self.frota.tela(mac, largura: largura))) }
                catch { self.responder(c, .message(error.localizedDescription, status: 503)) }
            }
        case ("POST", "/api/atualizar"), ("POST", "/api/reiniciar"):
            let acao: CelularFrota.Acao = req.path == "/api/atualizar" ? .atualizar : .reiniciar
            agentLog("Celular: \(aparelho.nome) pediu \(req.path)")
            Task {
                do { try await self.frota.agir(mac, acao, porta: self.portaAgente); self.responder(c, .message("Pedido enviado", status: 200)) }
                catch { self.responder(c, .message(error.localizedDescription, status: 503)) }
            }
        case ("POST", "/api/registro"):
            // O que o celular viu ao tentar controlar, para entender falhas pelo registro do Mac.
            let texto = (try? JSONDecoder().decode([String: String].self, from: corpo))?["texto"] ?? ""
            agentLog("Celular: \(aparelho.nome): \(texto.components(separatedBy: .controlCharacters).joined(separator: " ").prefix(160))")
            enviar(c, .message("Registrado", status: 200))
        case ("POST", "/api/sair"):
            cadastro.remover(aparelho.id)
            enviar(c, .message("Aparelho removido", status: 200), ["Set-Cookie: \(Self.cookie)=; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=0"])
        case ("GET", "/api/controle"):
            abrirControle(c, req, mac, aparelho)
        default:
            enviar(c, .message("Não encontrado", status: 404))
        }
    }

    private func responder(_ c: NWConnection, _ r: HTTPResponse) { queue.async { self.enviar(c, r) } }

    // MARK: - Controle (Compartilhamento de Tela por WebSocket)

    private func abrirControle(_ c: NWConnection, _ req: HTTPRequest, _ mac: String, _ aparelho: CelularCadastro.Registro) {
        guard mesmaOrigem(req), req.headers["upgrade"]?.lowercased() == "websocket", let k = req.headers["sec-websocket-key"] else {
            agentLog("Celular: pedido de controle sem os cabeçalhos esperados (origem \(req.headers["origin"] ?? "ausente"), upgrade \(req.headers["upgrade"] ?? "ausente"))")
            return enviar(c, .message("Pedido recusado", status: 403))
        }
        Task {
            guard let host = await frota.endereco(mac) else { return self.responder(c, .message("Mac desligado ou fora de alcance", status: 503)) }
            self.queue.async {
                let vnc = NWConnection(host: NWEndpoint.Host(host), port: 5900, using: .tcp)
                let aceite = Data(Insecure.SHA1.hash(data: Data((k + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
                let ponte = CelularPonte(celular: c, vnc: vnc, queue: self.queue)
                let id = ObjectIdentifier(ponte)
                self.pontes[id] = (ponte, aparelho.id)
                ponte.aoEncerrar = { [weak self] in self?.pontes[id] = nil; agentLog("Celular: \(aparelho.nome) encerrou o controle de \(host)") }
                agentLog("Celular: \(aparelho.nome) abriu o controle de \(host)")
                ponte.comecar(resposta: "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(aceite)\r\n\r\n") {
                    agentLog("Celular: a porta do Compartilhamento de Tela de \(host) não respondeu")
                    self.enviar(c, .message("O Compartilhamento de Tela deste Mac não respondeu", status: 503))
                }
            }
        }
    }
}

/// Liga o WebSocket do celular à porta do Compartilhamento de Tela do Mac. Só repassa bytes:
/// o usuário e a senha do Mac são trocados, cifrados, entre o celular e o próprio Mac.
final class CelularPonte: @unchecked Sendable {
    private let celular: NWConnection
    private let vnc: NWConnection
    private let queue: DispatchQueue
    private var buffer: [UInt8] = []
    private var acabou = false
    private var ligado = false
    var aoEncerrar: (() -> Void)?

    init(celular: NWConnection, vnc: NWConnection, queue: DispatchQueue) { self.celular = celular; self.vnc = vnc; self.queue = queue }

    func comecar(resposta: String, falhou: @escaping () -> Void) {
        let desistir = { [weak self] in
            guard let self, !self.ligado, !self.acabou else { return }
            self.acabou = true
            self.vnc.cancel(); falhou(); self.aoEncerrar?()
        }
        vnc.stateUpdateHandler = { [weak self] s in
            guard let self else { return }
            switch s {
            case .ready:
                guard !self.ligado, !self.acabou else { return }
                self.ligado = true
                self.celular.send(content: Data(resposta.utf8), completion: .contentProcessed { _ in })
                self.doCelular(); self.doMac(); self.pulsar()
            case .waiting, .failed: if self.ligado { self.encerrar() } else { desistir() }
            default: break
            }
        }
        vnc.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 6, execute: desistir)
    }

    func encerrar() {
        guard !acabou else { return }
        acabou = true
        quadro(8, Data([0x03, 0xE8])) { self.celular.cancel() }
        queue.asyncAfter(deadline: .now() + 1) { self.celular.cancel() }
        vnc.cancel()
        aoEncerrar?()
    }

    /// Mantém a conexão viva quando a tela está parada.
    private func pulsar() {
        queue.asyncAfter(deadline: .now() + 25) { [weak self] in
            guard let self, !self.acabou else { return }
            self.quadro(9, Data()) {}; self.pulsar()
        }
    }

    private func quadro(_ tipo: UInt8, _ dados: Data, _ depois: @escaping () -> Void) {
        var f = Data([0x80 | tipo])
        switch dados.count {
        case ..<126: f.append(UInt8(dados.count))
        case ..<65_536: f.append(126); f.append(UInt8(dados.count >> 8)); f.append(UInt8(dados.count & 0xFF))
        default: f.append(127); for i in (0..<8).reversed() { f.append(UInt8((UInt64(dados.count) >> (UInt64(i) * 8)) & 0xFF)) }
        }
        f.append(dados)
        celular.send(content: f, completion: .contentProcessed { [weak self] e in if e != nil { self?.encerrar() } else { depois() } })
    }

    private func doMac() {
        vnc.receive(minimumIncompleteLength: 1, maximumLength: 131_072) { [weak self] data, _, fim, erro in
            guard let self, !self.acabou else { return }
            if let data, !data.isEmpty {
                // Só lê mais depois que o celular recebeu: numa rede lenta, a imagem espera em vez de acumular.
                self.quadro(2, data) { if fim || erro != nil { self.encerrar() } else { self.doMac() } }
            } else if fim || erro != nil { self.encerrar() } else { self.doMac() }
        }
    }

    private func doCelular() {
        celular.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, fim, erro in
            guard let self, !self.acabou else { return }
            if let data { self.buffer.append(contentsOf: data) }
            guard self.desmontar() else { return self.encerrar() }
            if fim || erro != nil { self.encerrar() } else if !self.acabou { self.doCelular() }
        }
    }

    /// Abre os quadros do WebSocket que já chegaram inteiros. Devolve falso se o celular mandou algo inválido.
    private func desmontar() -> Bool {
        var i = 0
        defer { if i > 0 { buffer.removeFirst(i) } }
        while buffer.count - i >= 2 {
            let tipo = buffer[i] & 0x0F
            guard buffer[i + 1] & 0x80 != 0 else { return false }       // o navegador sempre mascara
            var n = Int(buffer[i + 1] & 0x7F), p = i + 2
            if n == 126 {
                guard buffer.count - i >= 4 else { return true }
                n = Int(buffer[p]) << 8 | Int(buffer[p + 1]); p += 2
            } else if n == 127 {
                guard buffer.count - i >= 10 else { return true }
                guard buffer[p..<(p + 4)].allSatisfy({ $0 == 0 }) else { return false }
                n = (4..<8).reduce(0) { $0 << 8 | Int(buffer[p + $1]) }; p += 8
            }
            guard n <= 1_048_576 else { return false }
            guard buffer.count >= p + 4 + n else { return true }
            let m = Array(buffer[p..<(p + 4)]); p += 4
            var dados = [UInt8](repeating: 0, count: n)
            for j in 0..<n { dados[j] = buffer[p + j] ^ m[j & 3] }
            i = p + n
            switch tipo {
            case 0, 1, 2: vnc.send(content: Data(dados), completion: .contentProcessed { [weak self] e in if e != nil { self?.encerrar() } })
            case 8: return false
            case 9: quadro(10, Data(dados)) {}
            default: break
            }
        }
        return true
    }
}
