import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import MeusMacsCore

/// Conversa com o agente deste Mac sobre o acesso pelo celular.
@MainActor
final class CelularModelo: ObservableObject {
    @Published private(set) var estado: EstadoCelular?
    @Published private(set) var erro: String?
    @Published private(set) var ocupado = false

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 50     // o Tailscale pode demorar para publicar o endereço
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    func acompanhar() async {
        while !Task.isCancelled {
            if !ocupado { await pedir("estado", metodo: "GET") }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    func fazer(_ acao: String, id: String? = nil, nome: String? = nil) {
        guard !ocupado else { return }
        ocupado = true
        Task {
            await pedir(acao, metodo: "POST", id: id, nome: nome)
            ocupado = false
        }
    }

    private func pedir(_ acao: String, metodo: String, id: String? = nil, nome: String? = nil) async {
        guard let config = AgentConfig.load() else {
            erro = "O agente não está instalado neste Mac. Execute scripts/instalar.sh."
            return
        }
        var c = URLComponents()
        c.scheme = "http"; c.host = "127.0.0.1"; c.port = Int(config.port); c.path = "/celular/" + acao
        c.queryItems = [URLQueryItem(name: "id", value: id), URLQueryItem(name: "nome", value: nome)].filter { $0.value != nil }
        guard let url = c.url else { return }
        var r = URLRequest(url: url)
        r.httpMethod = metodo
        r.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        do {
            let (data, resposta) = try await Self.session.data(for: r)
            guard (resposta as? HTTPURLResponse)?.statusCode == 200 else {
                erro = "O agente deste Mac ainda não tem o acesso pelo celular. Atualize o Meus Macs."
                return
            }
            let novo = try JSONDecoder().decode(EstadoCelular.self, from: data)
            if novo != estado { estado = novo }
            erro = nil
        } catch {
            if !Task.isCancelled { erro = "O agente deste Mac não respondeu." }
        }
    }
}

/// Janela "Celular": liga o acesso, mostra o QR Code e administra os aparelhos autorizados.
struct CelularView: View {
    @StateObject private var modelo = CelularModelo()
    @State private var confirmarDesligar = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                (Text("Acesso pelo ").foregroundColor(GT.ink) + Text("celular").foregroundColor(GT.orange))
                    .font(GT.font(26, .bold))
                if let erro = modelo.erro { aviso(erro) }
                if let e = modelo.estado {
                    if let texto = e.aviso { aviso(texto) }
                    if let url = e.liberar.flatMap(URL.init(string:)) {
                        Button("Liberar no Tailscale") { NSWorkspace.shared.open(url) }.buttonStyle(BrandPrimaryButton())
                        texto("Depois de liberar, volte a esta janela e clique em Ativar o acesso.")
                    }
                    if e.ligado { ligado(e) } else { desligado(e) }
                } else if modelo.erro == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 480, idealHeight: 720)
        .background(GT.paper)
        .preferredColorScheme(.light)
        .task { await modelo.acompanhar() }
    }

    // MARK: - Desativado

    @ViewBuilder private func desligado(_ e: EstadoCelular) -> some View {
        texto("Este Mac passa a oferecer o painel do celular em um endereço próprio na internet, publicado pelo Tailscale. Somente os aparelhos autorizados nesta janela têm acesso. No celular, não é preciso instalar o Tailscale nem configurar nada.")
        texto("Escolha o Mac que permanece ligado por mais tempo: o celular depende dele para alcançar os demais.")
        HStack(spacing: 12) {
            Button(modelo.ocupado ? "Ativando…" : "Ativar o acesso") { modelo.fazer("ligar") }
                .buttonStyle(BrandPrimaryButton()).disabled(modelo.ocupado)
            if modelo.ocupado { ProgressView().controlSize(.small) }
        }
        if !e.aparelhos.isEmpty { aparelhos(e) }
    }

    // MARK: - Ativo

    @ViewBuilder private func ligado(_ e: EstadoCelular) -> some View {
        ForEach(e.aparelhos.filter { !$0.autorizado }) { a in pedido(a) }

        if let codigo = e.codigo, let endereco = e.endereco {
            VStack(spacing: 12) {
                if let imagem = Self.qr("https://\(endereco)/entrar#\(codigo)") {
                    Image(nsImage: imagem).interpolation(.none).resizable().frame(width: 220, height: 220)
                        .padding(12).background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("QR Code de cadastro")
                }
                Text("Aponte a câmera do celular para o código")
                    .font(GT.font(15, .bold)).foregroundStyle(GT.ink)
                Text(codigo.prefix(5) + "-" + codigo.suffix(5))
                    .font(.system(size: 22, weight: .semibold, design: .monospaced)).foregroundStyle(GT.ink)
                    .textSelection(.enabled)
                if let fim = e.codigoExpira {
                    HStack(spacing: 4) {
                        Text("Uso único, válido por mais")
                        Text(fim, style: .timer).monospacedDigit()
                    }
                    .font(GT.font(12)).foregroundStyle(GT.body)
                }
                Button("Cancelar") { modelo.fazer("cancelar") }
            }
            .frame(maxWidth: .infinity)
            .padding(18)
            .background(GT.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(GT.rule))
        } else {
            Button("Conectar celular") { modelo.fazer("convite") }
                .buttonStyle(BrandPrimaryButton()).disabled(modelo.ocupado)
        }

        aparelhos(e)

        Divider()
        if let endereco = e.endereco {
            Text("Endereço: https://\(endereco)").font(GT.font(12)).foregroundStyle(GT.body).textSelection(.enabled)
        }
        Button("Desativar o acesso pelo celular", role: .destructive) { confirmarDesligar = true }
            .disabled(modelo.ocupado)
            .confirmationDialog("Desativar o acesso pelo celular?", isPresented: $confirmarDesligar) {
                Button("Desativar", role: .destructive) { modelo.fazer("desligar") }
            } message: {
                Text("O endereço sai da internet. Os aparelhos autorizados continuam na lista para quando o acesso voltar.")
            }
    }

    private func pedido(_ a: EstadoCelular.Aparelho) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(a.nome) solicita acesso").font(GT.font(17, .bold)).foregroundStyle(GT.ink)
            Text(a.numero).font(.system(size: 44, weight: .bold, design: .rounded)).tracking(4).foregroundStyle(GT.orange)
            texto("Autorize somente se este mesmo número estiver na tela do seu celular.")
            HStack(spacing: 10) {
                Button("Autorizar") { modelo.fazer("autorizar", id: a.id) }.buttonStyle(BrandPrimaryButton())
                Button("Recusar") { modelo.fazer("remover", id: a.id) }
            }
            .disabled(modelo.ocupado)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GT.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(GT.orange, lineWidth: 2))
    }

    @ViewBuilder private func aparelhos(_ e: EstadoCelular) -> some View {
        let lista = e.aparelhos.filter(\.autorizado)
        Eyebrow(text: "Aparelhos autorizados")
        if lista.isEmpty {
            texto("Nenhum aparelho autorizado. Ninguém tem acesso pelo celular.")
        }
        ForEach(lista) { a in LinhaAparelho(aparelho: a, modelo: modelo) }
    }

    private func texto(_ t: String) -> some View {
        Text(t).font(GT.font(13)).foregroundStyle(GT.body).fixedSize(horizontal: false, vertical: true)
    }

    private func aviso(_ t: String) -> some View {
        Label(t, systemImage: "exclamationmark.triangle.fill")
            .font(GT.font(13, .medium)).foregroundStyle(GT.terra).fixedSize(horizontal: false, vertical: true)
    }

    static func qr(_ texto: String) -> NSImage? {
        let filtro = CIFilter.qrCodeGenerator()
        filtro.message = Data(texto.utf8)
        filtro.correctionLevel = "M"
        guard let saida = filtro.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let rep = NSCIImageRep(ciImage: saida)
        let imagem = NSImage(size: rep.size)
        imagem.addRepresentation(rep)
        return imagem
    }
}

private struct LinhaAparelho: View {
    let aparelho: EstadoCelular.Aparelho
    @ObservedObject var modelo: CelularModelo
    @State private var confirmar = false
    @State private var renomear = false
    @State private var nome = ""

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: aparelho.tipo == "ipad" ? "ipad" : "iphone").font(.system(size: 20)).foregroundStyle(GT.orange).frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(aparelho.nome).font(GT.font(14, .bold)).foregroundStyle(GT.ink)
                Text(uso).font(GT.font(12)).foregroundStyle(GT.body)
            }
            Spacer(minLength: 8)
            Button("Renomear") { nome = aparelho.nome; renomear = true }
            Button("Remover", role: .destructive) { confirmar = true }
        }
        .padding(12)
        .background(GT.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(GT.rule))
        .confirmationDialog("Remover o acesso de \(aparelho.nome)?", isPresented: $confirmar) {
            Button("Remover", role: .destructive) { modelo.fazer("remover", id: aparelho.id) }
        } message: {
            Text("O aparelho perde o acesso imediatamente, inclusive o controle que estiver aberto.")
        }
        .alert("Nome do aparelho", isPresented: $renomear) {
            TextField("Nome", text: $nome)
            Button("Salvar") { modelo.fazer("renomear", id: aparelho.id, nome: nome) }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private var uso: String {
        guard let u = aparelho.ultimoUso else { return "Ainda sem uso" }
        if Date().timeIntervalSince(u) < 90 { return "Em uso agora" }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "pt_BR")
        return "Último acesso " + f.localizedString(for: u, relativeTo: Date())
    }
}
