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

    /// Commit desta versão e pasta do repositório, gravados pelo scripts/compilar.sh.
    let currentCommit = (Bundle.main.object(forInfoDictionaryKey: "MeusMacsCommit") as? String) ?? ""
    private let repoPath = (Bundle.main.object(forInfoDictionaryKey: "MeusMacsRepo") as? String) ?? ""
    private static let latestURL = URL(string: "https://api.github.com/repos/ginoterentimjr/meus-macs/commits/main")!
    static let logPath = NSHomeDirectory() + "/Library/Logs/MeusMacs-atualizacao.log"

    var shortVersion: String {
        currentCommit.isEmpty ? "desenvolvimento" : String(currentCommit.prefix(7))
    }

    init() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(nanoseconds: 6 * 3600 * 1_000_000_000)
            }
        }
    }

    func check() async {
        guard state != .updating, !currentCommit.isEmpty, !repoPath.isEmpty,
              FileManager.default.fileExists(atPath: repoPath + "/.git") else { return }

        var request = URLRequest(url: Self.latestURL)
        request.setValue("application/vnd.github.sha", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return }

        let latest = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard latest.count >= 7, latest != currentCommit else { return }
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
