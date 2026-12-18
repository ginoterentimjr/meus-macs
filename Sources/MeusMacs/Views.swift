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
            UpdateBanner(state: updater.state)
            mainContent
        }
        .frame(minWidth: 700, minHeight: 480)
        .navigationTitle("Meus Macs")
        .navigationSubtitle(fleet.summary)
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await fleet.refresh() }
                } label: {
                    Label("Atualizar", systemImage: "arrow.clockwise")
                }
                .help("Atualizar agora")
            }
            ToolbarItem {
                SettingsLink {
                    Label("Ajustes", systemImage: "gearshape")
                }
                .help("Ajustes")
            }
        }
    }

    @ViewBuilder private var mainContent: some View {
        Group {
            if !fleet.hasToken {
                MissingTokenView()
            } else if fleet.machines.isEmpty {
                SearchingView()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(fleet.problems, id: \.self) { problem in
                            Label(problem, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .font(.callout)
                        }
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(fleet.machines) { machine in
                                MachineCard(machine: machine)
                            }
                        }
                    }
                    .padding(20)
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
                    .font(.callout)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Color.accentColor.opacity(0.12))
        case .failed(let message):
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(message).font(.callout)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Color.orange.opacity(0.12))
        }
    }
}

// MARK: - Cartão de cada Mac

struct MachineCard: View {
    @EnvironmentObject private var fleet: Fleet
    let machine: MachineView

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            screen

            HStack(alignment: .center, spacing: 10) {
                Image(systemName: machine.symbol)
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(machine.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(activity)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if machine.isSelf {
                    Text("Este Mac")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        fleet.control(machine)
                    } label: {
                        Label("Controlar", systemImage: "cursorarrow.rays")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!machine.online)
                }
            }

            if let status = machine.status, !status.screenSharingOn, !machine.isSelf {
                Label("Compartilhamento de Tela desligado neste Mac. Ative em Ajustes do Sistema › Geral › Compartilhamento.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor))
        )
        .opacity(machine.online ? 1 : 0.65)
        .contextMenu { menu }
    }

    // A tela em miniatura
    private var screen: some View {
        ZStack {
            Rectangle().fill(Color.black.opacity(0.88))
            if let image = machine.thumbnail {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .saturation(machine.online ? 1 : 0)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: placeholderSymbol)
                        .font(.system(size: 30))
                    Text(placeholderText)
                        .font(.caption)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.white.opacity(0.75))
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
        .help(machine.isSelf ? "Este é o Mac em que o painel está aberto" : "Clique duas vezes para controlar")
    }

    @ViewBuilder private var menu: some View {
        if !machine.isSelf {
            Button("Controlar") { fleet.control(machine) }
                .disabled(!machine.online)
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
            return "Falta liberar Gravação de Tela para o MeusMacsAgent neste Mac"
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
            Text(text).font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var color: Color {
        guard let status = machine.status else { return .gray }
        return status.screenLocked ? .orange : .green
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
                .foregroundStyle(battery.percent <= 15 && !battery.onAC ? Color.red : Color.secondary)
            Text("\(battery.percent)%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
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
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("Falta o token de acesso")
                .font(.title2.weight(.semibold))
            Text("Instale o agente neste Mac com scripts/instalar.sh (o painel lê o token sozinho)\nou cole em Ajustes o token mostrado na instalação dos outros Macs.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            SettingsLink { Text("Abrir Ajustes") }
                .buttonStyle(.borderedProminent)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SearchingView: View {
    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("Procurando seus Macs…")
                .font(.title2.weight(.semibold))
            Text("Na mesma rede, os Macs com o agente aparecem sozinhos.\nFora de casa, use o Tailscale e, se precisar, cadastre os endereços em Ajustes.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Ajustes

struct SettingsView: View {
    @EnvironmentObject private var updater: Updater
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
                if let message = updater.checkMessage {
                    Label(message, systemImage: message.hasPrefix("Você já está") ? "checkmark.circle.fill" : "info.circle")
                        .font(.callout)
                        .foregroundStyle(message.hasPrefix("Você já está") ? Color.green : Color.primary)
                }
                Text("Ao abrir, o painel confere o GitHub e, se houver versão nova, se atualiza e reabre sozinho.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Versão")
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 600)
    }
}

// MARK: - Menu na barra de menus

struct MenuBarContent: View {
    @EnvironmentObject private var fleet: Fleet
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let others = fleet.machines.filter { !$0.isSelf }
        if others.isEmpty {
            Text("Nenhum outro Mac encontrado")
        }
        ForEach(others) { machine in
            Button((machine.online ? "● " : "○ ") + machine.name) {
                fleet.control(machine)
            }
            .disabled(!machine.online)
        }
        Divider()
        Button("Abrir o painel") {
            openWindow(id: "principal")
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
