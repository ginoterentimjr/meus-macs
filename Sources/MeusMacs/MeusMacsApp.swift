import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        GT.registerFonts()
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
        }

        MenuBarExtra("Meus Macs", systemImage: "display.2") {
            MenuBarContent()
                .environmentObject(fleet)
                .environmentObject(updater)
        }
    }
}
