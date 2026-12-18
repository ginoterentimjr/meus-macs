import AppKit
import ServiceManagement
import SwiftUI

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

    /// Fechar a janela não encerra o app: ele continua no menu da barra superior.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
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
