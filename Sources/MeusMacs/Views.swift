import AppKit
import SwiftUI
import MeusMacsCore

// MARK: - Janela principal

struct ContentView: View {
    @EnvironmentObject private var fleet: Fleet
    @EnvironmentObject private var updater: Updater

    private let columns = [GridItem(.adaptive(minimum: 320, maximum: 560), spacing: 18)]

    var body: some View {
        VStack(spacing: 0) {
            BrandHeader(subtitle: fleet.summary) {
                Task { await fleet.refresh() }
            }
            UpdateBanner(state: updater.state)
            mainContent
        }
        .background(GT.paper)
        .ignoresSafeArea(edges: .top)
        .frame(minWidth: 760, minHeight: 520)
        .navigationTitle("Meus Macs")
        .preferredColorScheme(.light)
    }

    @ViewBuilder private var mainContent: some View {
        Group {
            if !fleet.hasToken {
                MissingTokenView()
            } else if fleet.machines.isEmpty {
                SearchingView()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Eyebrow(text: "01 · Seus Macs")
                        if !fleet.windowsPermission {
                            HStack(spacing: 10) {
                                Label("Para marcar em verde os Macs com janela aberta e trazê-las de volta, permita o Meus Macs em Acessibilidade.",
                                      systemImage: "macwindow.badge.plus")
                                    .font(GT.font(12, .medium))
                                    .foregroundStyle(GT.body)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Button("Permitir") { fleet.requestWindowsPermission() }
                                    .buttonStyle(BrandPrimaryButton())
                            }
                            .padding(12)
                            .background(GT.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(GT.rule))
                        }
                        ForEach(fleet.problems, id: \.self) { problem in
                            Label(problem, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(GT.terra)
                                .font(GT.font(13, .medium))
                        }
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(fleet.machines) { machine in
                                MachineCard(machine: machine)
                            }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 22)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct UpdateBanner: View {
    let state: Updater.State

    var body: some View {
        switch state {
        case .idle:
            EmptyView()
        case .updating:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Instalando a versão nova do GitHub… o painel fecha e reabre sozinho em 1 ou 2 minutos.")
                    .font(GT.font(13, .medium))
                    .foregroundStyle(GT.ink)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(GT.orange.opacity(0.14))
        case .failed(let message):
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(GT.terra)
                Text(message).font(GT.font(13, .medium)).foregroundStyle(GT.ink)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(GT.terra.opacity(0.12))
        }
    }
}

// MARK: - Cartão de cada Mac

struct MachineCard: View {
    @EnvironmentObject private var fleet: Fleet
    let machine: MachineView

    /// Janelas do Compartilhamento de Tela abertas para este Mac.
    private var windows: [RemoteWindow] { fleet.openWindows[machine.id] ?? [] }
    private var hasWindow: Bool { !windows.isEmpty && !machine.isSelf }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            screen

            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    Circle().fill(Color(hex: 0xF3E4D8))
                    Image(systemName: machine.symbol)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(GT.orange)
                }
                .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(machine.name)
                        .font(GT.font(15, .bold))
                        .foregroundStyle(GT.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(GT.font(11))
                        .foregroundStyle(GT.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let battery = machine.status?.battery {
                    BatteryLabel(battery: battery)
                }
            }

            HStack(spacing: 10) {
                if let endpoint = machine.endpoint {
                    Label(endpoint.route.label, systemImage: endpoint.route.symbol)
                        .font(GT.font(11))
                        .foregroundStyle(GT.body)
                        .lineLimit(1)
                        .fixedSize()
                }
                Text(activity)
                    .font(GT.font(11))
                    .foregroundStyle(GT.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)   // cede espaço ao botão
                Spacer()
                if machine.isSelf {
                    Text("ESTE MAC")
                        .font(GT.font(10, .bold))
                        .tracking(1.5)
                        .foregroundStyle(GT.orange)
                } else if hasWindow {
                    Button {
                        fleet.bringToFront(machine)
                    } label: {
                        Label("Trazer de volta", systemImage: "macwindow.on.rectangle")
                    }
                    .buttonStyle(BrandOpenButton())
                    .help("Traz para a frente a janela já aberta deste Mac, mesmo minimizada")
                    .layoutPriority(1)
                } else {
                    Button {
                        fleet.control(machine)
                    } label: {
                        Label("Controlar", systemImage: "cursorarrow.rays")
                    }
                    .buttonStyle(BrandPrimaryButton())
                    .disabled(!machine.online)
                    .layoutPriority(1)
                }
            }

            if hasWindow {
                Label(windowText, systemImage: "macwindow")
                    .font(GT.font(11, .medium))
                    .foregroundStyle(GT.green)
                    .lineLimit(1)
            }

            if let status = machine.status, !status.screenSharingOn, !machine.isSelf {
                Label("Compartilhamento de Tela desligado neste Mac. Ative em Ajustes do Sistema › Geral › Compartilhamento.",
                      systemImage: "exclamationmark.triangle")
                    .font(GT.font(11, .medium))
                    .foregroundStyle(GT.terra)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .padding(.top, 4)
        .background(
            // cartão claro com o filete no tom no alto
            ZStack(alignment: .top) {
                hasWindow ? GT.greenSoft : GT.card
                (hasWindow ? GT.green : machine.online ? GT.orange : GT.rule).frame(height: 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(hasWindow ? GT.green : GT.rule, lineWidth: hasWindow ? 2 : 1)
        )
        .opacity(machine.online ? 1 : 0.65)
        .contextMenu { menu }
    }

    // A tela em miniatura
    private var screen: some View {
        ZStack {
            Rectangle().fill(GT.dark)
            if let image = machine.thumbnail {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .saturation(machine.online ? 1 : 0)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: placeholderSymbol)
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(GT.gold)
                    Text(placeholderText)
                        .font(GT.font(12))
                        .foregroundStyle(GT.cream)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
        }
        .aspectRatio(16.0 / 10.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .topLeading) {
            StatusPill(machine: machine).padding(8)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { fleet.control(machine) }
        .help(machine.isSelf ? "Este é o Mac em que o painel está aberto"
              : hasWindow ? "Clique duas vezes para trazer a janela de volta" : "Clique duas vezes para controlar")
    }

    @ViewBuilder private var menu: some View {
        if !machine.isSelf {
            if hasWindow {
                Button("Trazer a janela de volta") { fleet.bringToFront(machine) }
                Button("Abrir outra janela") { fleet.controlInNewWindow(machine) }
                    .disabled(!machine.online)
            } else {
                Button("Controlar") { fleet.control(machine) }
                    .disabled(!machine.online)
            }
            if !machine.online {
                Button("Tentar conectar mesmo assim") { fleet.control(machine) }
            }
        }
        Button("Copiar endereço") { fleet.copyAddress(machine) }
        if machine.online {
            Button("Reiniciar o agente") { fleet.restartAgent(machine) }
        } else {
            Divider()
            Button("Esquecer este Mac", role: .destructive) { fleet.forget(machine) }
        }
    }

    private var windowText: String {
        let minimized = windows.filter(\.minimized).count
        if windows.count > 1 { return "\(windows.count) janelas abertas" + (minimized > 0 ? " (\(minimized) minimizada\(minimized > 1 ? "s" : ""))" : "") }
        return minimized > 0 ? "Janela aberta, minimizada" : "Janela aberta"
    }

    private var subtitle: String {
        if let status = machine.status { return "\(status.modelName) · \(status.osVersion)" }
        return machine.modelName
    }

    private var activity: String {
        guard let status = machine.status else {
            if let seen = machine.lastSeen { return "Visto \(relative(seen))" }
            return ""
        }
        if status.screenLocked { return "Tela bloqueada" }
        if status.idleSeconds < 60 { return "Em uso agora" }
        return "Parado há \(duration(status.idleSeconds))"
    }

    private var placeholderSymbol: String {
        if !machine.online { return "moon.zzz" }
        if machine.status?.screenCapturePermission == false { return "lock.rectangle" }
        return machine.isSelf ? "macwindow" : "display"
    }

    private var placeholderText: String {
        if !machine.online { return "Desligado, dormindo ou fora de alcance" }
        if machine.status?.screenCapturePermission == false {
            return "Sem permissão de Gravação de Tela neste Mac. Em Ajustes do Sistema › Privacidade e Segurança › Gravação de Tela, desligue e ligue o MeusMacsAgent."
        }
        if !PanelSettings.thumbnails { return "Miniaturas desligadas" }
        if let error = machine.thumbnailError { return error }
        return "Carregando a tela…"
    }
}

struct StatusPill: View {
    let machine: MachineView

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text.uppercased())
                .font(GT.font(9, .bold))
                .tracking(1.2)
                .foregroundStyle(GT.creamBright)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(GT.dark.opacity(0.78), in: Capsule())
        .overlay(Capsule().strokeBorder(GT.darkBorder))
    }

    private var color: Color {
        guard let status = machine.status else { return .gray }
        return status.screenLocked ? GT.orange : Color(hex: 0x5BBF6A)
    }

    private var text: String {
        guard let status = machine.status else { return "Desligado" }
        return status.screenLocked ? "Bloqueado" : "Ligado"
    }
}

struct BatteryLabel: View {
    let battery: AgentStatus.Battery

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .foregroundStyle(battery.percent <= 15 && !battery.onAC ? GT.terra : GT.muted)
            Text("\(battery.percent)%")
                .font(GT.font(11, .medium))
                .monospacedDigit()
                .foregroundStyle(GT.body)
        }
        .help(battery.onAC ? (battery.charging ? "Carregando" : "Na tomada") : "Na bateria")
    }

    private var symbol: String {
        if battery.charging { return "battery.100.bolt" }
        switch battery.percent {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }
}

// MARK: - Estados vazios

struct MissingTokenView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "key.horizontal")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(GT.orange)
            (Text("Falta o ").foregroundColor(GT.ink) + Text("token de acesso").foregroundColor(GT.orange))
                .font(GT.font(22, .bold))
            Text("Instale o agente neste Mac com scripts/instalar.sh (o painel lê o token sozinho)\nou cole em Ajustes o token mostrado na instalação dos outros Macs.")
                .font(GT.font(13))
                .multilineTextAlignment(.center)
                .foregroundStyle(GT.body)
            SettingsLink { Text("Abrir Ajustes") }
                .buttonStyle(BrandPrimaryButton())
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SearchingView: View {
    var body: some View {
        VStack(spacing: 14) {
            ProgressView().tint(GT.orange)
            (Text("Procurando seus ").foregroundColor(GT.ink) + Text("Macs…").foregroundColor(GT.orange))
                .font(GT.font(22, .bold))
            Text("Na mesma rede, os Macs com o agente aparecem sozinhos.\nFora de casa, use o Tailscale e, se precisar, cadastre os endereços em Ajustes.")
                .font(GT.font(13))
                .multilineTextAlignment(.center)
                .foregroundStyle(GT.body)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Ajustes

struct SettingsView: View {
    @EnvironmentObject private var updater: Updater
    @EnvironmentObject private var fleet: Fleet
    @AppStorage(PanelSettings.tokenKey) private var token = ""
    @AppStorage(PanelSettings.hostsKey) private var hosts = ""
    @AppStorage(PanelSettings.intervalKey) private var interval = 3.0
    @AppStorage(PanelSettings.thumbnailsKey) private var thumbnails = true

    var body: some View {
        Form {
            Section {
                SecureField("Token", text: $token)
                Text(AgentConfig.load() != nil
                     ? "Em branco, o painel usa o token do agente instalado neste Mac."
                     : "Cole o token mostrado ao instalar o agente nos outros Macs.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Token de acesso")
            }

            Section {
                TextEditor(text: $hosts)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 90)
                Text("Um por linha: o nome do Mac no Tailscale (ex.: imac) ou o endereço 100.x.y.z. Os Macs vistos em casa já ficam lembrados pelo endereço do Tailscale, então em geral não é preciso preencher nada aqui.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Macs fora da rede local")
            }

            Section {
                Picker("Atualizar a cada", selection: $interval) {
                    Text("2 segundos").tag(2.0)
                    Text("3 segundos").tag(3.0)
                    Text("5 segundos").tag(5.0)
                    Text("10 segundos").tag(10.0)
                }
                Toggle("Mostrar miniaturas das telas", isOn: $thumbnails)
            } header: {
                Text("Atualização")
            }

            Section {
                LabeledContent("Versão instalada", value: updater.shortVersion)
                HStack {
                    Button("Procurar versão nova agora") {
                        Task { await updater.check(manual: true) }
                    }
                    .disabled(updater.checking || updater.state == .updating)
                    if updater.checking {
                        ProgressView().controlSize(.small)
                    }
                }
                Button("Atualizar todos os Macs") {
                    Task { await updater.updateAll(fleet: fleet) }
                }
                .disabled(updater.checking || updater.state == .updating)
                if let message = updater.checkMessage {
                    Label(message, systemImage: message.hasPrefix("Você já está") ? "checkmark.circle.fill" : "info.circle")
                        .font(.callout)
                        .foregroundStyle(message.hasPrefix("Você já está") ? Color.green : Color.primary)
                }
                Text("O painel confere o GitHub ao abrir e a cada 30 minutos e, se houver versão nova, se atualiza e reabre sozinho. \"Atualizar todos os Macs\" pede o mesmo aos outros Macs ligados.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Versão")
            }
        }
        .formStyle(.grouped)
        .tint(GT.orange)
        .frame(width: 500, height: 600)
    }
}

// MARK: - Menu na barra de menus

struct MenuBarContent: View {
    @EnvironmentObject private var fleet: Fleet
    @EnvironmentObject private var updater: Updater
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let others = fleet.machines.filter { !$0.isSelf }
        if others.isEmpty {
            Text("Nenhum outro Mac encontrado")
        }
        ForEach(others) { machine in
            let open = !(fleet.openWindows[machine.id] ?? []).isEmpty
            Button((open ? "▣ " : machine.online ? "● " : "○ ") + machine.name + (open ? " · janela aberta" : "")) {
                fleet.control(machine)
            }
            .disabled(!machine.online && !open)
        }
        Divider()
        Button("Abrir o painel") {
            openWindow(id: "principal")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Atualizar todos os Macs") {
            Task { await updater.updateAll(fleet: fleet) }
        }
        Button("Acesso pelo celular…") {
            openWindow(id: "celular")
            NSApp.activate(ignoringOtherApps: true)
        }
        SettingsLink { Text("Ajustes…") }
        Divider()
        Button("Sair do Meus Macs") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

// MARK: - Utilidades

private func relative(_ date: Date) -> String {
    let formatter = RelativeDateTimeFormatter()
    formatter.locale = Locale(identifier: "pt_BR")
    formatter.unitsStyle = .full
    return formatter.localizedString(for: date, relativeTo: Date())
}

private func duration(_ seconds: Double) -> String {
    let minutes = Int(seconds / 60)
    if minutes < 60 { return "\(minutes) min" }
    let hours = minutes / 60
    if hours < 24 { return "\(hours) h" }
    return "\(hours / 24) d"
}
