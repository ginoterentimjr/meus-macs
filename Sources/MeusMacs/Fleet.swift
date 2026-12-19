import AppKit
import Foundation
import Network
import MeusMacsCore

/// Ajustes do painel (guardados nas preferências do usuário).
enum PanelSettings {
    static let tokenKey = "token"
    static let hostsKey = "hosts"
    static let intervalKey = "intervalo"
    static let thumbnailsKey = "miniaturas"

    /// Token digitado em Ajustes; se vazio, usa o do agente instalado neste Mac.
    static var token: String {
        let typed = (UserDefaults.standard.string(forKey: tokenKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? (AgentConfig.load()?.token ?? "") : typed
    }

    static var manualHosts: [String] {
        (UserDefaults.standard.string(forKey: hostsKey) ?? "")
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static var interval: Double {
        let value = UserDefaults.standard.double(forKey: intervalKey)
        return value > 0 ? value : 3
    }

    static var thumbnails: Bool {
        UserDefaults.standard.object(forKey: thumbnailsKey) as? Bool ?? true
    }
}

/// Um Mac já visto pelo painel. Fica guardado para aparecer como "desligado" quando sumir,
/// e para o painel tentar alcançá-lo pelo Tailscale quando você estiver fora de casa.
struct KnownMachine: Codable, Identifiable {
    var id: String
    var name: String
    var modelName: String
    var lastSeen: Date
    var localHost: String?
    var tailscaleIPs: [String]
}

/// O que um cartão do painel mostra.
struct MachineView: Identifiable {
    var id: String
    var name: String
    var modelName: String
    var status: AgentStatus?
    var endpoint: AgentEndpoint?
    var thumbnail: NSImage?
    var thumbnailError: String?
    var lastSeen: Date?
    var isSelf: Bool
    var fallbackHost: String?

    var online: Bool { status != nil }

    var symbol: String {
        let name = modelName.lowercased()
        if name.contains("macbook") { return "laptopcomputer" }
        if name.contains("mac mini") { return "macmini" }
        if name.contains("studio") { return "macstudio" }
        return "desktopcomputer"
    }
}

@MainActor
final class Fleet: ObservableObject {
    @Published private(set) var machines: [MachineView] = []
    @Published private(set) var problems: [String] = []
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var hasToken = !PanelSettings.token.isEmpty
    /// Janela aberta do Compartilhamento de Tela de cada Mac (chave: id do Mac).
    @Published private(set) var openWindows: [String: [RemoteWindow]] = [:]
    /// O painel tem permissão de Acessibilidade para ver e trazer as janelas para a frente.
    @Published private(set) var windowsPermission = RemoteWindows.trusted

    let selfID = hardwareUUID()

    private var bonjourEndpoints: Set<AgentEndpoint> = []
    private var known: [String: KnownMachine] = [:]
    private var current: [String: (endpoint: AgentEndpoint, status: AgentStatus)] = [:]
    private var thumbnails: [String: NSImage] = [:]
    private var thumbnailErrors: [String: String] = [:]
    private var browser: NWBrowser?
    private var loop: Task<Void, Never>?
    private var refreshing = false
    private var tailnetAddresses: [String] = []
    private var tailnetFetchedAt: Date?
    private var windowOwner: [(window: RemoteWindow, id: String)] = []   // janela → id do Mac
    private var pendingOpen: [(id: String, at: Date, before: [RemoteWindow])] = []
    private var windowLoop: Task<Void, Never>?
    private var askedPermission = false

    private static let knownKey = "macsConhecidos"

    /// O painel em uso, para o menu do Dock.
    static weak var shared: Fleet?

    init() {
        Fleet.shared = self
        loadKnown()
        publish()
        startBrowsing()
        startLoop()
        startWindowWatch()
    }

    var summary: String {
        let others = machines.filter { !$0.isSelf }
        guard !others.isEmpty else { return "Nenhum outro Mac encontrado ainda" }
        let on = others.filter(\.online).count
        return on == 1 ? "1 de \(others.count) ligado" : "\(on) de \(others.count) ligados"
    }

    // MARK: - Ações

    /// Abre o Compartilhamento de Tela do macOS apontando para o Mac.
    /// Se já houver uma janela aberta para ele (mesmo minimizada), só a traz para a frente.
    func control(_ machine: MachineView) {
        guard !machine.isSelf else { return }
        if bringToFront(machine) { return }
        guard let host = machine.endpoint?.urlHost ?? machine.fallbackHost else { return }
        if !RemoteWindows.trusted && !askedPermission {
            askedPermission = true
            RemoteWindows.requestTrust()
        }
        // Guarda quais janelas já existiam: a próxima que aparecer é a deste Mac.
        pendingOpen.removeAll { $0.id == machine.id }
        pendingOpen.append((id: machine.id, at: Date(), before: RemoteWindows.list()))
        if let url = URL(string: "vnc://\(host)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Traz para a frente a janela já aberta desse Mac. Devolve false se não houver.
    @discardableResult
    func bringToFront(_ machine: MachineView) -> Bool {
        refreshWindows()
        guard let window = openWindows[machine.id]?.first else { return false }
        return RemoteWindows.bringToFront(window)
    }

    /// Abre uma conexão nova mesmo que já exista uma janela para esse Mac.
    func controlInNewWindow(_ machine: MachineView) {
        guard !machine.isSelf, let host = machine.endpoint?.urlHost ?? machine.fallbackHost else { return }
        pendingOpen.removeAll { $0.id == machine.id }
        pendingOpen.append((id: machine.id, at: Date(), before: RemoteWindows.list()))
        if let url = URL(string: "vnc://\(host)") { NSWorkspace.shared.open(url) }
    }

    func requestWindowsPermission() {
        RemoteWindows.requestTrust()
        RemoteWindows.openAccessibilitySettings()
    }

    // MARK: - Janelas abertas do Compartilhamento de Tela

    private func startWindowWatch() {
        windowLoop = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshWindows()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    func refreshWindows() {
        let trusted = RemoteWindows.trusted
        if trusted != windowsPermission { windowsPermission = trusted }
        let windows = RemoteWindows.list()
        // Uma conexão foi fechada com o Compartilhamento de Tela na frente: recolhe a lista
        // "Todas as Conexões" e, se não sobrou nenhuma, volta para o painel.
        let closed = windowOwner.contains { entry in !windows.contains(where: { $0.same(as: entry.window) }) }
        if closed, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == RemoteWindows.bundleID {
            let remaining = windows.count
            RemoteWindows.tidyAfterClose(remaining: remaining)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                RemoteWindows.tidyAfterClose(remaining: RemoteWindows.list().count)
            }
            if remaining == 0 { NSApp.activate(ignoringOtherApps: true) }
        }
        // Esquece as janelas que fecharam e atualiza título e estado das que continuam.
        windowOwner = windowOwner.compactMap { entry in
            windows.first(where: { $0.same(as: entry.window) }).map { (window: $0, id: entry.id) }
        }
        pendingOpen.removeAll { Date().timeIntervalSince($0.at) > 60 }
        for window in windows where !windowOwner.contains(where: { $0.window.same(as: window) }) {
            // Janela nova logo depois de "Controlar": é do Mac pedido.
            if let index = pendingOpen.lastIndex(where: { p in !p.before.contains(where: { $0.same(as: window) }) }) {
                windowOwner.append((window: window, id: pendingOpen[index].id))
            } else if let id = machineMatching(title: window.title) {
                // Janela aberta por fora do painel: reconhece pelo nome ou pelo endereço no título.
                windowOwner.append((window: window, id: id))
            }
        }
        var result: [String: [RemoteWindow]] = [:]
        for entry in windowOwner { result[entry.id, default: []].append(entry.window) }
        let changed = result.count != openWindows.count || result.contains { id, list in
            guard let old = openWindows[id], old.count == list.count else { return true }
            return zip(old, list).contains { !$0.same(as: $1) || $0.title != $1.title || $0.minimized != $1.minimized }
        }
        if changed { openWindows = result }
    }

    private func machineMatching(title: String) -> String? {
        let text = RemoteWindows.normalized(title)
        guard !text.isEmpty else { return nil }
        for machine in machines where !machine.isSelf {
            var keys = [machine.name]
            if let host = machine.endpoint?.host ?? machine.fallbackHost {
                keys.append(host)
                keys.append(String(host.split(separator: ".").first ?? ""))
            }
            for key in keys {
                let value = RemoteWindows.normalized(key)
                if value.count >= 3, text.contains(value) || value.contains(text) { return machine.id }
            }
        }
        return nil
    }

    func copyAddress(_ machine: MachineView) {
        guard let host = machine.endpoint?.host ?? machine.fallbackHost else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(host, forType: .string)
    }

    func restartAgent(_ machine: MachineView) {
        guard let endpoint = machine.endpoint else { return }
        let client = AgentClient(token: PanelSettings.token)
        Task {
            try? await client.restart(endpoint)
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await refresh()
        }
    }

    /// Pede a cada outro Mac ligado que se atualize. Devolve um resumo para mostrar.
    func updateOthers() async -> String {
        let token = PanelSettings.token
        let targets = machines.filter { !$0.isSelf && $0.online }.compactMap { m in m.endpoint.map { (m.name, $0) } }
        guard !token.isEmpty, !targets.isEmpty else { return "Nenhum outro Mac ligado agora." }
        let client = AgentClient(token: token)
        var ok: [String] = [], old: [String] = [], failed: [String] = []
        await withTaskGroup(of: (String, Int).self) { group in
            for (name, endpoint) in targets {
                group.addTask {
                    do { try await client.requestUpdate(endpoint); return (name, 0) }
                    catch AgentError.server(let code, _) where code == 404 || code == 405 { return (name, 1) }
                    catch { return (name, 2) }
                }
            }
            for await (name, result) in group {
                switch result {
                case 0: ok.append(name)
                case 1: old.append(name)
                default: failed.append(name)
                }
            }
        }
        var parts: [String] = []
        if !ok.isEmpty { parts.append("Atualizando: \(ok.sorted().joined(separator: ", ")).") }
        if !old.isEmpty { parts.append("Ainda sem essa função (se atualizam sozinhos ao abrir o painel): \(old.sorted().joined(separator: ", ")).") }
        if !failed.isEmpty { parts.append("Não responderam: \(failed.sorted().joined(separator: ", ")).") }
        return parts.joined(separator: " ")
    }

    func forget(_ machine: MachineView) {
        known.removeValue(forKey: machine.id)
        current.removeValue(forKey: machine.id)
        thumbnails.removeValue(forKey: machine.id)
        thumbnailErrors.removeValue(forKey: machine.id)
        saveKnown()
        publish()
    }

    // MARK: - Atualização

    private func startLoop() {
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let seconds = PanelSettings.interval
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
        }
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }

        let token = PanelSettings.token
        hasToken = !token.isEmpty
        guard hasToken else {
            current = [:]
            problems = []
            publish()
            return
        }
        let client = AgentClient(token: token)

        // Macs da rede Tailscale: consulta a cada 30 s.
        if tailnetFetchedAt.map({ Date().timeIntervalSince($0) > 30 }) ?? true {
            tailnetFetchedAt = Date()
            tailnetAddresses = await TailscalePeers.onlineMacAddresses()
        }
        let endpoints = candidateEndpoints()

        // 1) Status de todos os caminhos, em paralelo.
        let results = await withTaskGroup(of: (AgentEndpoint, Result<AgentStatus, Error>).self) { group in
            for endpoint in endpoints {
                group.addTask {
                    do {
                        let status = try await client.status(endpoint)
                        return (endpoint, .success(status))
                    } catch {
                        return (endpoint, .failure(error))
                    }
                }
            }
            var collected: [(AgentEndpoint, Result<AgentStatus, Error>)] = []
            for await item in group { collected.append(item) }
            return collected
        }

        var best: [String: (endpoint: AgentEndpoint, status: AgentStatus)] = [:]
        var newProblems: [String] = []
        for (endpoint, result) in results {
            switch result {
            case .success(let status):
                if let existing = best[status.id], existing.endpoint.route.rank <= endpoint.route.rank { continue }
                best[status.id] = (endpoint, status)
            case .failure(let error):
                if let agentError = error as? AgentError, case .unauthorized = agentError {
                    newProblems.append("\(endpoint.host) recusou o token. Use o mesmo token em todos os Macs (Ajustes).")
                }
            }
        }

        for (id, entry) in best {
            known[id] = KnownMachine(
                id: id,
                name: entry.status.computerName,
                modelName: entry.status.modelName,
                lastSeen: Date(),
                localHost: entry.status.localHostName,
                tailscaleIPs: entry.status.tailscaleIPs
            )
        }
        saveKnown()
        current = best
        problems = newProblems
        lastRefresh = Date()
        publish()

        // 2) Miniaturas das telas, em paralelo.
        guard PanelSettings.thumbnails else { return }
        let targets = best.map { (id: $0.key, endpoint: $0.value.endpoint) }
        let shots = await withTaskGroup(of: (String, Result<Data, Error>).self) { group in
            for target in targets {
                group.addTask {
                    do {
                        let data = try await client.screenshot(target.endpoint, width: 720)
                        return (target.id, .success(data))
                    } catch {
                        return (target.id, .failure(error))
                    }
                }
            }
            var collected: [(String, Result<Data, Error>)] = []
            for await item in group { collected.append(item) }
            return collected
        }
        for (id, result) in shots {
            switch result {
            case .success(let data):
                if let image = NSImage(data: data) {
                    thumbnails[id] = image
                    thumbnailErrors[id] = nil
                }
            case .failure(let error):
                thumbnailErrors[id] = error.localizedDescription
            }
        }
        publish()
    }

    /// Todos os caminhos a tentar neste ciclo, sem repetir host.
    private func candidateEndpoints() -> [AgentEndpoint] {
        var all: [AgentEndpoint] = Array(bonjourEndpoints)
        all += PanelSettings.manualHosts.compactMap { AgentEndpoint.parse($0, route: .manual) }

        // Endereços do Tailscale aprendidos em casa. Se o Mac já respondeu pela rede local,
        // não precisa tentar o Tailscale (evita esperar por quem não tem Tailscale ligado).
        for machine in known.values {
            if current[machine.id]?.endpoint.route == .local { continue }
            for ip in machine.tailscaleIPs {
                all.append(AgentEndpoint(host: ip, port: MeusMacs.defaultPort, route: .tailscale))
            }
        }

        // Macs que o próprio Tailscale diz estarem ligados na sua rede.
        let reachedLocally = Set(known.values.filter { current[$0.id]?.endpoint.route == .local }.flatMap(\.tailscaleIPs))
        for ip in tailnetAddresses where !reachedLocally.contains(ip) {
            all.append(AgentEndpoint(host: ip, port: MeusMacs.defaultPort, route: .tailscale))
        }

        var byHost: [String: AgentEndpoint] = [:]
        for endpoint in all {
            let key = "\(endpoint.host.lowercased()):\(endpoint.port)"
            if let existing = byHost[key], existing.route.rank <= endpoint.route.rank { continue }
            byHost[key] = endpoint
        }
        return Array(byHost.values)
    }

    private func publish() {
        var list: [MachineView] = known.values.map { machine in
            let live = current[machine.id]
            return MachineView(
                id: machine.id,
                name: live?.status.computerName ?? machine.name,
                modelName: live?.status.modelName ?? machine.modelName,
                status: live?.status,
                endpoint: live?.endpoint,
                thumbnail: thumbnails[machine.id],
                thumbnailError: thumbnailErrors[machine.id],
                lastSeen: machine.lastSeen,
                isSelf: machine.id == selfID,
                fallbackHost: machine.tailscaleIPs.first ?? machine.localHost
            )
        }
        list.sort { a, b in
            if a.isSelf != b.isSelf { return !a.isSelf }      // este Mac por último
            if a.online != b.online { return a.online }        // ligados primeiro
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        machines = list
    }

    // MARK: - Bonjour

    private func startBrowsing() {
        let descriptor = NWBrowser.Descriptor.bonjourWithTXTRecord(type: MeusMacs.serviceType, domain: nil)
        let browser = NWBrowser(for: descriptor, using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            var found = Set<AgentEndpoint>()
            for result in results {
                guard case .bonjour(let txt) = result.metadata else { continue }
                let fields = txt.dictionary
                guard let host = fields["host"], !host.isEmpty else { continue }
                let port = UInt16(fields["port"] ?? "") ?? MeusMacs.defaultPort
                found.insert(AgentEndpoint(host: host, port: port, route: .local))
            }
            Task { @MainActor in
                guard let self else { return }
                self.bonjourEndpoints = found
                await self.refresh()
            }
        }
        browser.stateUpdateHandler = { state in
            if case .failed(let error) = state {
                NSLog("Meus Macs: busca na rede local falhou: \(error)")
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    // MARK: - Persistência

    private func loadKnown() {
        guard let data = UserDefaults.standard.data(forKey: Self.knownKey),
              let list = try? JSONDecoder().decode([KnownMachine].self, from: data) else { return }
        known = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
    }

    private func saveKnown() {
        if let data = try? JSONEncoder().encode(Array(known.values)) {
            UserDefaults.standard.set(data, forKey: Self.knownKey)
        }
    }
}
