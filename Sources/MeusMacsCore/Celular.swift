import Foundation

/// O que o agente conta ao painel deste Mac sobre o acesso pelo celular.
public struct EstadoCelular: Codable, Sendable, Equatable {
    public struct Aparelho: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var nome: String
        public var tipo: String            // iphone, ipad, android ou outro
        public var numero: String          // conferência: o mesmo número aparece no celular
        public var autorizado: Bool
        public var criado: Date
        public var ultimoUso: Date?

        public init(id: String, nome: String, tipo: String, numero: String, autorizado: Bool, criado: Date, ultimoUso: Date?) {
            self.id = id; self.nome = nome; self.tipo = tipo; self.numero = numero
            self.autorizado = autorizado; self.criado = criado; self.ultimoUso = ultimoUso
        }
    }

    public var ligado: Bool
    public var endereco: String?
    public var codigo: String?
    public var codigoExpira: Date?
    public var aparelhos: [Aparelho]
    public var aviso: String?
    /// Página do Tailscale em que o recurso é liberado, uma única vez.
    public var liberar: String?

    public init(ligado: Bool, endereco: String?, codigo: String?, codigoExpira: Date?, aparelhos: [Aparelho], aviso: String?, liberar: String?) {
        self.ligado = ligado; self.endereco = endereco; self.codigo = codigo; self.codigoExpira = codigoExpira
        self.aparelhos = aparelhos; self.aviso = aviso; self.liberar = liberar
    }
}

extension MeusMacs {
    /// Porta do painel do celular. Só atende neste próprio Mac; quem a publica é o Tailscale.
    public static let portaCelular: UInt16 = 47801
}
