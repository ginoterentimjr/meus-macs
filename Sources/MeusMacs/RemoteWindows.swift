import AppKit
import ApplicationServices

/// Uma janela aberta do Compartilhamento de Tela (normalmente, uma por Mac controlado).
struct RemoteWindow {
    let element: AXUIElement
    let pid: pid_t
    let title: String
    let minimized: Bool

    func same(as other: RemoteWindow) -> Bool { CFEqual(element, other.element) }
}

/// Lê e traz para a frente as janelas do Compartilhamento de Tela do macOS.
/// Usa a Acessibilidade do macOS: sem essa permissão, a lista volta vazia e o painel
/// continua funcionando como antes (cada "Controlar" abre uma conexão).
enum RemoteWindows {
    static let bundleID = "com.apple.ScreenSharing"

    static var trusted: Bool { AXIsProcessTrusted() }

    /// Mostra o pedido de permissão de Acessibilidade do macOS (só aparece se ainda não foi dada).
    static func requestTrust() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Janelas de conexão abertas (inclusive minimizadas) do Compartilhamento de Tela.
    static func list() -> [RemoteWindow] {
        guard trusted else { return [] }
        var result: [RemoteWindow] = []
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
            let appName = app.localizedName ?? ""
            for window in windows(of: app) {
                guard let title = string(window, "AXTitle"), !title.isEmpty else { continue }
                // Só janelas comuns: ignora painéis, folhas e a janela principal do app (lista de conexões).
                if let subrole = string(window, "AXSubrole"), subrole != "AXStandardWindow" { continue }
                if isConnectionsList(title, appName: appName) { continue }
                result.append(RemoteWindow(element: window, pid: app.processIdentifier,
                                           title: title, minimized: bool(window, "AXMinimized") ?? false))
            }
        }
        return result
    }

    /// Traz a janela para a frente, desminimizando se preciso.
    @discardableResult
    static func bringToFront(_ window: RemoteWindow) -> Bool {
        guard trusted else { return false }
        // Confere que a janela ainda existe antes de agir.
        guard list().contains(where: { $0.same(as: window) }) else { return false }
        if window.minimized {
            AXUIElementSetAttributeValue(window.element, "AXMinimized" as CFString, kCFBooleanFalse)
        }
        AXUIElementPerformAction(window.element, "AXRaise" as CFString)
        AXUIElementSetAttributeValue(window.element, "AXMain" as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: window.pid)?.activate()
        return true
    }

    /// A lista de conexões do próprio app (não é a janela de um Mac).
    static func isConnectionsList(_ title: String, appName: String) -> Bool {
        let t = title.lowercased()
        return title == appName || title == "Screen Sharing" || title == "Compartilhamento de Tela"
            || t.contains("todas as conex") || t.contains("all connections")
    }

    /// Depois que uma conexão é fechada, o Compartilhamento de Tela mostra a lista
    /// "Todas as Conexões". Recolhe essa lista; sem nenhuma conexão restante, esconde o app.
    static func tidyAfterClose(remaining: Int) {
        guard trusted else { return }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
            if remaining == 0 {
                app.hide()
                continue
            }
            let appName = app.localizedName ?? ""
            for window in windows(of: app) {
                guard let title = string(window, "AXTitle"), isConnectionsList(title, appName: appName) else { continue }
                var button: CFTypeRef?
                if AXUIElementCopyAttributeValue(window, "AXCloseButton" as CFString, &button) == .success,
                   let button, CFGetTypeID(button) == AXUIElementGetTypeID() {
                    AXUIElementPerformAction(button as! AXUIElement, "AXPress" as CFString)
                }
            }
        }
    }

    // MARK: - Acessibilidade

    private static func windows(of app: NSRunningApplication) -> [AXUIElement] {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXWindows" as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func bool(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return (value as? NSNumber)?.boolValue
    }

    /// Texto simplificado para comparar o título da janela com o nome do Mac.
    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
            .replacingOccurrences(of: ".local", with: "")
            .filter { $0.isLetter || $0.isNumber }
    }
}
