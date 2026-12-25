import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        GT.registerFonts()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Abre sozinho ao iniciar a sessão, para seguir atualizado e no menu.
        if SMAppService.mainApp.status != .enabled {
            try? SMAppService.mainApp.register()
        }
    }

    /// meusmacs://atualizar, enviado pelo agente quando outro Mac pede "Atualizar todos".
    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.scheme == "meusmacs" && $0.host == "atualizar" }) {
            NotificationCenter.default.post(name: Updater.externalRequest, object: nil)
        }
    }

    /// Menu do ícone no Dock (botão direito): os Macs, com as janelas abertas primeiro.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard let fleet = Fleet.shared else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let others = fleet.machines.filter { !$0.isSelf }
        let open = others.filter { !(fleet.openWindows[$0.id] ?? []).isEmpty }
        let rest = others.filter { (fleet.openWindows[$0.id] ?? []).isEmpty }
        if !open.isEmpty {
            let header = NSMenuItem(title: "Janelas abertas", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for machine in open {
                menu.addItem(DockAction.item(title: "▣ " + machine.name) { fleet.bringToFront(machine) })
            }
            menu.addItem(.separator())
        }
        for machine in rest {
            let item = DockAction.item(title: (machine.online ? "● " : "○ ") + machine.name) { fleet.control(machine) }
            item.isEnabled = machine.online
            menu.addItem(item)
        }
        return menu
    }

    /// Fechar a janela não encerra o app: ele continua no menu da barra superior.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

/// Item de menu que chama um bloco (o menu do Dock não usa SwiftUI).
@MainActor
final class DockAction: NSObject {
    private static var retained: [DockAction] = []
    private let run: () -> Void

    private init(_ run: @escaping () -> Void) { self.run = run }

    static func item(title: String, _ run: @escaping () -> Void) -> NSMenuItem {
        let action = DockAction(run)
        if retained.count > 200 { retained.removeFirst(100) }
        retained.append(action)
        let item = NSMenuItem(title: title, action: #selector(executar), keyEquivalent: "")
        item.target = action
        return item
    }

    @objc private func executar() { run() }
}

@main
struct MeusMacsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var fleet = Fleet()
    @StateObject private var updater = Updater()

    var body: some Scene {
        Window("Meus Macs", id: "principal") {
            ContentView()
                .environmentObject(fleet)
                .environmentObject(updater)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 720)

        Window("Acesso pelo celular", id: "celular") {
            CelularView()
        }
        .defaultSize(width: 560, height: 720)

        Settings {
            SettingsView()
                .environmentObject(updater)
                .environmentObject(fleet)
        }

        MenuBarExtra("Meus Macs", systemImage: "display.2") {
            MenuBarContent()
                .environmentObject(fleet)
                .environmentObject(updater)
        }
    }
}
