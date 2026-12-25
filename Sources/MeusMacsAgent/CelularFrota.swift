import Foundation
import MeusMacsCore

/// Os Macs vistos por este agente, para o celular: este mesmo e os outros, sempre pelo Tailscale
/// (criptografado), nunca pela rede local.
actor CelularFrota {
    struct Mac: Encodable {
        var id: String
        var nome: String
        var modelo: String
        var ligado: Bool
        var este: Bool
        var bloqueado = false
        var ocioso: Double = 0
        var bateria: Int?
        var carregando = false
        var tela = false
        var controle = false
        var visto: Double?
    }

    private let token: String
    private let cadastro: CelularCadastro
    private let info: SystemInfo
    private let grabber: ScreenGrabber
    private var enderecos: [String: String] = [:]     // id do Mac → IP no Tailscale
    private var peers: [String] = []
    private var peersEm = Date.distantPast
    private var lista: [Mac] = []
    private var listaEm = Date.distantPast
    private var emCurso: Task<[Mac], Never>?
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 4
        c.timeoutIntervalForResource = 10
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    init(token: String, cadastro: CelularCadastro, info: SystemInfo, grabber: ScreenGrabber) {
        self.token = token; self.cadastro = cadastro; self.info = info; self.grabber = grabber
    }

    func macs() async -> [Mac] {
        if Date().timeIntervalSince(listaEm) < 2 { return lista }
        if let emCurso { return await emCurso.value }
        let t = Task { await self.buscar() }
        emCurso = t
        let r = await t.value
        emCurso = nil; lista = r; listaEm = Date()
        return r
    }

    private func buscar() async -> [Mac] {
        if Date().timeIntervalSince(peersEm) > 20 {
            peersEm = Date()
            peers = await withCheckedContinuation { c in
                DispatchQueue.global(qos: .utility).async { c.resume(returning: Tailscale.rede()?.macs ?? []) }
            }
        }
        let meu = info.status()
        var vistos: [(AgentStatus, String)] = []
        let session = self.session, token = self.token
        await withTaskGroup(of: (AgentStatus, String)?.self) { grupo in
            for ip in Set(peers).union(enderecos.values) {
                grupo.addTask {
                    guard let d = try? await Self.pedir(session, token, ip, "/status"),
                          let s = try? JSONDecoder().decode(AgentStatus.self, from: d) else { return nil }
                    return (s, ip)
                }
            }
            for await r in grupo { if let r, r.0.id != meu.id { vistos.append(r) } }
        }
        for (s, ip) in vistos { enderecos[s.id] = ip }
        cadastro.lembrar(([meu] + vistos.map(\.0)).map { .init(id: $0.id, nome: $0.computerName, modelo: $0.modelName, visto: Date()) })

        func mac(_ s: AgentStatus, este: Bool) -> Mac {
            Mac(id: s.id, nome: s.computerName, modelo: s.modelName, ligado: true, este: este, bloqueado: s.screenLocked,
                ocioso: s.idleSeconds, bateria: s.battery?.percent, carregando: s.battery?.onAC ?? false,
                tela: s.screenCapturePermission, controle: s.screenSharingOn)
        }
        var r = [mac(meu, este: true)]
        for (s, _) in vistos where !r.contains(where: { $0.id == s.id }) { r.append(mac(s, este: false)) }
        for k in cadastro.macs where !r.contains(where: { $0.id == k.id }) {
            r.append(Mac(id: k.id, nome: k.nome, modelo: k.modelo, ligado: false, este: false, visto: k.visto.timeIntervalSince1970))
        }
        return r.sorted { a, b in
            if a.ligado != b.ligado { return a.ligado }
            return a.nome.localizedStandardCompare(b.nome) == .orderedAscending
        }
    }

    /// Endereço para controlar o Mac: o próprio, ou o do Tailscale.
    func endereco(_ id: String) async -> String? {
        if id == info.status().id { return "127.0.0.1" }
        if enderecos[id] == nil { _ = await macs() }
        return enderecos[id]
    }

    func tela(_ id: String, largura: Int) async throws -> Data {
        guard let host = await endereco(id) else { throw Falha.desligado }
        if host == "127.0.0.1" { return try await grabber.jpeg(maxWidth: largura) }
        return try await Self.pedir(session, token, host, "/screen.jpg?w=\(largura)")
    }

    enum Acao: String { case atualizar = "/update", reiniciar = "/restart" }

    func agir(_ id: String, _ acao: Acao, porta: UInt16) async throws {
        guard let host = await endereco(id) else { throw Falha.desligado }
        _ = try await Self.pedir(session, token, host, acao.rawValue, porta: host == "127.0.0.1" ? porta : MeusMacs.defaultPort, metodo: "POST")
    }

    enum Falha: LocalizedError {
        case desligado, resposta(String)
        var errorDescription: String? {
            switch self {
            case .desligado: return "Este Mac está desligado ou fora de alcance."
            case .resposta(let m): return m
            }
        }
    }

    private static func pedir(_ session: URLSession, _ token: String, _ host: String, _ caminho: String,
                              porta: UInt16 = MeusMacs.defaultPort, metodo: String = "GET") async throws -> Data {
        guard let url = URL(string: "http://\(host):\(porta)\(caminho)") else { throw Falha.desligado }
        var r = URLRequest(url: url)
        r.httpMethod = metodo
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, resposta) = try await session.data(for: r)
        guard (resposta as? HTTPURLResponse)?.statusCode == 200 else {
            throw Falha.resposta((try? JSONDecoder().decode([String: String].self, from: data))?["mensagem"] ?? "O Mac não respondeu como esperado.")
        }
        return data
    }
}
