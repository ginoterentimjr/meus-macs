import AppKit
import Foundation

/// Atualização automática: ao abrir (e a cada 6 horas), compara a versão deste painel
/// com a última publicada no GitHub. Se houver uma mais nova, baixa, recompila,
/// reinstala e reabre o painel sozinho.
@MainActor
final class Updater: ObservableObject {
    enum State: Equatable {
        case idle
        case updating
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    /// Resposta mostrada em Ajustes depois de "Procurar versão nova agora".
    @Published private(set) var checkMessage: String?
    @Published private(set) var checking = false

    /// Commit desta versão e pasta do repositório, gravados pelo scripts/compilar.sh.
    let currentCommit = (Bundle.main.object(forInfoDictionaryKey: "MeusMacsCommit") as? String) ?? ""
    private let repoPath = (Bundle.main.object(forInfoDictionaryKey: "MeusMacsRepo") as? String) ?? ""
    /// Acompanha o ramo de onde esta cópia foi instalada (main, salvo num Mac de teste).
    private static let branch = (Bundle.main.object(forInfoDictionaryKey: "MeusMacsBranch") as? String).flatMap { $0.isEmpty || $0 == "HEAD" ? nil : $0 } ?? "main"
    private static let latestURL = URL(string: "https://api.github.com/repos/ginoterentimjr/meus-macs/commits/\(branch)")!
    static let logPath = NSHomeDirectory() + "/Library/Logs/MeusMacs-atualizacao.log"

    var shortVersion: String {
        currentCommit.isEmpty ? "desenvolvimento" : String(currentCommit.prefix(7))
    }

    static let externalRequest = Notification.Name("MeusMacsAtualizar")

    init() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(nanoseconds: 30 * 60 * 1_000_000_000)   // a cada 30 minutos
            }
        }
        // Pedido vindo de outro Mac ("Atualizar todos"), entregue pelo agente via meusmacs://atualizar
        NotificationCenter.default.addObserver(forName: Self.externalRequest, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.check(manual: true) }
        }
    }

    /// Pede aos outros Macs que se atualizem e confere este também.
    func updateAll(fleet: Fleet) async {
        checking = true
        checkMessage = "Pedindo aos outros Macs que se atualizem…"
        let summary = await fleet.updateOthers()
        checking = false
        checkMessage = summary
        await check(manual: false)
        if state == .updating { checkMessage = summary + " Este Mac também está se atualizando." }
        else if !summary.isEmpty { checkMessage = summary + " Este Mac já está na versão mais nova." }
    }

    /// - Parameter manual: true quando a pessoa clicou em "Procurar versão nova agora".
    func check(manual: Bool = false) async {
        guard state != .updating else { return }
        guard !currentCommit.isEmpty, !repoPath.isEmpty,
              FileManager.default.fileExists(atPath: repoPath + "/.git") else {
            if manual { checkMessage = "Esta cópia não foi instalada pelo scripts/instalar.sh, então não se atualiza sozinha." }
            return
        }
        if manual {
            checking = true
            checkMessage = "Consultando o GitHub…"
        }
        defer { if manual { checking = false } }

        // Sem cache: sempre a resposta mais recente do GitHub.
        var components = URLComponents(url: Self.latestURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))]
        var request = URLRequest(url: components.url ?? Self.latestURL)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/vnd.github.sha", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            if manual { checkMessage = "Não consegui consultar o GitHub agora. Confira a internet e tente de novo." }
            return
        }

        let latest = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard latest.count >= 7 else {
            if manual { checkMessage = "O GitHub respondeu algo inesperado. Tente de novo em instantes." }
            return
        }
        guard latest != currentCommit else {
            if manual { checkMessage = "Você já está na versão mais nova (\(shortVersion))." }
            return
        }
        if manual { checkMessage = "Versão nova encontrada (\(latest.prefix(7))). Instalando…" }
        startUpdate()
    }

    private func startUpdate() {
        state = .updating
        // O instalador fecha o painel e o reabre já atualizado. Roda desligado do painel
        // (nohup), para continuar depois que o painel fecha.
        let command = "cd \(quote(repoPath)) && git pull --ff-only && ./scripts/instalar.sh"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", "nohup /bin/bash -lc \(quote(command)) > \(quote(Self.logPath)) 2>&1 &"]
        do {
            try process.run()
        } catch {
            state = .failed("Não foi possível iniciar a atualização.")
            return
        }
        // Se em 6 minutos o painel ainda estiver aberto, a atualização não deu certo.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 360 * 1_000_000_000)
            if self?.state == .updating {
                self?.state = .failed("A atualização não terminou. Detalhes em ~/Library/Logs/MeusMacs-atualizacao.log")
            }
        }
    }

    private func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
