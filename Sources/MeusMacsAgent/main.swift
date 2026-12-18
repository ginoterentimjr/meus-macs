import Foundation
import CoreGraphics
import Network
import MeusMacsCore

// MeusMacsAgent: roda em segundo plano em cada Mac (LaunchAgent) e responde ao painel.
//
//   GET  /ping        → {"app":"meusmacs"}            (sem token)
//   GET  /status      → AgentStatus em JSON            (com token)
//   GET  /screen.jpg  → miniatura da tela (?w=640)      (com token)
//   POST /restart     → encerra; o launchd reinicia    (com token)
//   POST /update      → pede ao painel deste Mac que se atualize (com token)

setvbuf(stdout, nil, _IOLBF, 0)

if CommandLine.arguments.contains("--versao") {
    print("MeusMacsAgent \(MeusMacs.agentVersion)")
    exit(0)
}

guard let config = AgentConfig.load(), !config.token.isEmpty else {
    agentLog("Configuração não encontrada em \(MeusMacs.agentConfigURL.path). Rode scripts/instalar.sh.")
    // Espera antes de sair para o launchd não reiniciar em ciclo apertado.
    sleep(30)
    exit(2)
}

// Evita que o App Nap deixe o agente lento para responder.
let activity = ProcessInfo.processInfo.beginActivity(
    options: [.userInitiatedAllowingIdleSystemSleep],
    reason: "Responder ao painel Meus Macs"
)

let systemInfo = SystemInfo()
let grabber = ScreenGrabber()

// Permissão de Gravação de Tela: pede uma vez. Quando o usuário liberar, o agente reinicia sozinho
// (o macOS só aplica a permissão a um processo novo).
var permissionTimer: DispatchSourceTimer?
let hadPermissionAtStart = CGPreflightScreenCaptureAccess()
if !hadPermissionAtStart {
    agentLog("Sem permissão de Gravação de Tela. Pedindo ao macOS…")
    prepareScreenCapturePermission()
    CGRequestScreenCaptureAccess()
    let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
    timer.schedule(deadline: .now() + 5, repeating: 5)
    timer.setEventHandler {
        if CGPreflightScreenCaptureAccess() {
            agentLog("Permissão de Gravação de Tela concedida. Reiniciando.")
            exit(0)
        }
    }
    timer.resume()
    permissionTimer = timer
}

let status = systemInfo.status()
let txt = NWTXTRecord([
    "id": status.id,
    "host": status.localHostName,
    "port": String(config.port),
    "v": MeusMacs.agentVersion,
])
let service = NWListener.Service(name: status.computerName, type: MeusMacs.serviceType, domain: nil, txtRecord: txt)

/// Sem permissão: apaga, uma vez, a linha antiga do macOS presa a uma assinatura
/// anterior do agente, e abre a tela exata da chave (no máximo a cada 6 horas),
/// para a pessoa só precisar ligar a chave.
func prepareScreenCapturePermission() {
    let fm = FileManager.default
    try? fm.createDirectory(at: MeusMacs.supportDirectory, withIntermediateDirectories: true)

    let resetMarker = MeusMacs.supportDirectory.appendingPathComponent("permissao-redefinida")
    if !fm.fileExists(atPath: resetMarker.path) {
        run("/usr/bin/tccutil", ["reset", "ScreenCapture", "com.ginoterentim.meusmacs.agent"])
        fm.createFile(atPath: resetMarker.path, contents: Data())
        agentLog("Linha antiga de Gravação de Tela redefinida")
    }

    let paneMarker = MeusMacs.supportDirectory.appendingPathComponent("ajustes-abertos")
    let lastOpened = (try? fm.attributesOfItem(atPath: paneMarker.path)[.modificationDate] as? Date) ?? .distantPast
    if Date().timeIntervalSince(lastOpened) > 6 * 3600 {
        run("/usr/bin/open", ["x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"])
        fm.createFile(atPath: paneMarker.path, contents: Data())
        agentLog("Tela de Gravação de Tela aberta para ligar a chave do MeusMacsAgent")
    }
}

@discardableResult
func run(_ path: String, _ arguments: [String]) -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return -1 }
    process.waitUntilExit()
    return process.terminationStatus
}

func authorized(_ request: HTTPRequest) -> Bool {
    guard let header = request.headers["authorization"], header.hasPrefix("Bearer ") else { return false }
    return constantTimeEquals(String(header.dropFirst(7)), config.token)
}

let server: HTTPServer
do {
    server = try HTTPServer(port: config.port, service: service, allowLAN: config.allowLAN) { request, respond in
        switch (request.method, request.path) {
        case ("GET", "/ping"):
            respond(.json(["app": "meusmacs", "versao": MeusMacs.agentVersion]))
            return
        default:
            break
        }

        guard authorized(request) else {
            agentLog("Token inválido vindo de \(request.remoteHost)")
            // Pequena espera para dificultar tentativas em série.
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.8) {
                respond(.message("Token inválido", status: 401))
            }
            return
        }

        switch (request.method, request.path) {
        case ("GET", "/status"):
            respond(.json(systemInfo.status()))

        case ("GET", "/screen.jpg"):
            let width = min(max(Int(request.query["w"] ?? "") ?? 640, 160), 1600)
            Task {
                do {
                    let data = try await grabber.jpeg(maxWidth: width)
                    respond(.jpeg(data))
                } catch {
                    respond(.message(error.localizedDescription, status: 503))
                }
            }

        case ("POST", "/restart"):
            agentLog("Reinício pedido por \(request.remoteHost)")
            respond(.message("Reiniciando", status: 200))
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { exit(0) }

        case ("POST", "/update"):
            agentLog("Atualização pedida por \(request.remoteHost)")
            let opener = Process()
            opener.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            opener.arguments = ["-g", "meusmacs://atualizar"]
            do {
                try opener.run()
                respond(.message("Atualização iniciada", status: 200))
            } catch {
                respond(.message("Não foi possível abrir o painel deste Mac", status: 503))
            }

        case (_, "/status"), (_, "/screen.jpg"), (_, "/restart"), (_, "/update"):
            respond(.message("Método não permitido", status: 405))

        default:
            respond(.message("Não encontrado", status: 404))
        }
    }
} catch {
    agentLog("Não foi possível abrir a porta \(config.port): \(error)")
    sleep(10)
    exit(1)
}

agentLog("MeusMacsAgent \(MeusMacs.agentVersion) em \(status.computerName) (\(status.localHostName))")
server.start()
withExtendedLifetime(activity) {
    dispatchMain()
}
