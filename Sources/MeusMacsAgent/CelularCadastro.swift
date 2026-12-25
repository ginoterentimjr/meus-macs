import CryptoKit
import Foundation
import MeusMacsCore

/// O cadastro dos celulares: quem pediu acesso, quem foi autorizado e quem perdeu o acesso.
/// Nenhum aparelho enxerga nada antes de ser autorizado no painel deste Mac.
final class CelularCadastro: @unchecked Sendable {
    struct Registro: Codable {
        var id: String
        var nome: String
        var tipo: String
        var chaveHash: String       // a chave em si só existe no celular
        var numero: String
        var autorizado: Bool
        var criado: Date
        var ultimoUso: Date?
    }

    struct MacConhecido: Codable { var id: String; var nome: String; var modelo: String; var visto: Date }

    private struct Arquivo: Codable {
        var ligado = false
        var endereco: String?
        var aparelhos: [Registro] = []
        var macs: [MacConhecido] = []
    }

    private struct Convite { var codigo: String; var expira: Date; var erros = 0 }

    static let validadeConvite: TimeInterval = 10 * 60
    static let errosPorConvite = 5

    private let trava = NSLock()
    private let url: URL
    private var arquivo: Arquivo
    private var convite: Convite?
    private var aviso: String?
    private var liberar: String?
    private var gravado = Date.distantPast
    /// Chamado quando um aparelho perde o acesso, para derrubar o que ele tiver aberto.
    var aoRemover: ((String) -> Void)?

    init(url: URL = MeusMacs.supportDirectory.appendingPathComponent("celulares.json")) {
        self.url = url
        arquivo = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Arquivo.self, from: $0) } ?? Arquivo()
    }

    private func comTrava<T>(_ f: () -> T) -> T { trava.lock(); defer { trava.unlock() }; return f() }

    private func gravar() {
        guard let data = try? JSONEncoder().encode(arquivo) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        gravado = Date()
    }

    // MARK: - Endereço

    var ligado: Bool { comTrava { arquivo.ligado } }
    var endereco: String? { comTrava { arquivo.endereco } }

    func definir(ligado: Bool, endereco: String?, aviso: String? = nil, liberar: String? = nil) {
        comTrava {
            arquivo.ligado = ligado
            if let endereco { arquivo.endereco = endereco }
            self.aviso = aviso
            self.liberar = liberar
            if !ligado { convite = nil }
            gravar()
        }
    }

    // MARK: - Cadastro

    /// Código de uso único, válido por 10 minutos. Um novo código invalida o anterior.
    func novoConvite() {
        let letras = Array("ABCDEFGHJKMNPQRSTVWXYZ23456789")
        var gerador = SystemRandomNumberGenerator()
        let codigo = String((0..<10).map { _ in letras.randomElement(using: &gerador)! })
        comTrava { convite = Convite(codigo: codigo, expira: Date().addingTimeInterval(Self.validadeConvite)) }
    }

    func cancelarConvite() { comTrava { convite = nil } }

    /// Troca o código por uma chave própria do celular. Ele entra na lista como pendente, ainda sem acesso.
    func pedir(codigo: String, nome: String, tipo: String) -> (chave: String, numero: String)? {
        let limpo = codigo.uppercased().filter { $0.isLetter || $0.isNumber }
        return comTrava {
            guard var c = convite, c.expira > Date() else { convite = nil; return nil }
            guard constantTimeEquals(limpo, c.codigo) else {
                c.erros += 1
                convite = c.erros >= Self.errosPorConvite ? nil : c
                return nil
            }
            convite = nil
            let id = Self.aleatorio(8), segredo = Self.aleatorio(32)
            let numero = String(format: "%04d", Int.random(in: 0...9999))
            let limpoNome = String(nome.components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespaces).prefix(40))
            arquivo.aparelhos.removeAll { !$0.autorizado }      // um pedido por vez
            arquivo.aparelhos.append(Registro(id: id, nome: limpoNome.isEmpty ? "Celular" : limpoNome, tipo: tipo,
                                              chaveHash: Self.hash(segredo), numero: numero, autorizado: false, criado: Date()))
            gravar()
            return ("\(id).\(segredo)", numero)
        }
    }

    /// O aparelho dono da chave, se ela for válida.
    func aparelho(chave: String?) -> Registro? {
        guard let chave, chave.count < 200 else { return nil }
        let partes = chave.split(separator: ".", omittingEmptySubsequences: false)
        guard partes.count == 2 else { return nil }
        return comTrava {
            arquivo.aparelhos.removeAll { !$0.autorizado && Date().timeIntervalSince($0.criado) > Self.validadeConvite }
            guard let i = arquivo.aparelhos.firstIndex(where: { $0.id == partes[0] }),
                  constantTimeEquals(Self.hash(String(partes[1])), arquivo.aparelhos[i].chaveHash) else { return nil }
            if arquivo.aparelhos[i].autorizado {
                arquivo.aparelhos[i].ultimoUso = Date()
                if Date().timeIntervalSince(gravado) > 60 { gravar() }
            }
            return arquivo.aparelhos[i]
        }
    }

    func autorizar(_ id: String) -> Bool {
        comTrava {
            guard let i = arquivo.aparelhos.firstIndex(where: { $0.id == id }) else { return false }
            arquivo.aparelhos[i].autorizado = true
            gravar()
            return true
        }
    }

    func renomear(_ id: String, _ nome: String) {
        let limpo = String(nome.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !limpo.isEmpty else { return }
        comTrava {
            guard let i = arquivo.aparelhos.firstIndex(where: { $0.id == id }) else { return }
            arquivo.aparelhos[i].nome = limpo
            gravar()
        }
    }

    func remover(_ id: String) {
        comTrava { arquivo.aparelhos.removeAll { $0.id == id }; gravar() }
        aoRemover?(id)
    }

    func estado() -> EstadoCelular {
        comTrava {
            if let c = convite, c.expira <= Date() { convite = nil }
            arquivo.aparelhos.removeAll { !$0.autorizado && Date().timeIntervalSince($0.criado) > Self.validadeConvite }
            return EstadoCelular(
                ligado: arquivo.ligado, endereco: arquivo.endereco, codigo: convite?.codigo, codigoExpira: convite?.expira,
                aparelhos: arquivo.aparelhos.map {
                    .init(id: $0.id, nome: $0.nome, tipo: $0.tipo, numero: $0.numero, autorizado: $0.autorizado, criado: $0.criado, ultimoUso: $0.ultimoUso)
                },
                aviso: aviso, liberar: liberar)
        }
    }

    // MARK: - Macs já vistos (para aparecerem como desligados)

    var macs: [MacConhecido] { comTrava { arquivo.macs } }

    func lembrar(_ vistos: [MacConhecido]) {
        comTrava {
            var mudou = false
            for m in vistos {
                if let i = arquivo.macs.firstIndex(where: { $0.id == m.id }) {
                    if arquivo.macs[i].nome != m.nome || m.visto.timeIntervalSince(arquivo.macs[i].visto) > 60 { mudou = true; arquivo.macs[i] = m }
                } else { arquivo.macs.append(m); mudou = true }
            }
            if mudou { gravar() }
        }
    }

    // MARK: - Utilidades

    static func aleatorio(_ bytes: Int) -> String {
        SymmetricKey(size: .init(bitCount: bytes * 8)).withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
    }

    static func hash(_ texto: String) -> String {
        SHA256.hash(data: Data(texto.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
