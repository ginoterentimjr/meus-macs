// Mostra quais teclas modificadoras o macOS está recebendo (só para o teste do controle).
import CoreGraphics
import Foundation
var antes: UInt64 = .max
var pos = CGPoint.zero
let fim = Date().addingTimeInterval(600)
setvbuf(stdout, nil, _IOLBF, 0)
// Só escuta: cliques, arrastos e rolagem que chegam ao macOS.
let tipos: [CGEventType] = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .leftMouseDragged, .scrollWheel]
let mascara = tipos.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
if let escuta = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mascara, callback: { _, tipo, e, _ in
    let nomes: [CGEventType: String] = [.leftMouseDown: "desce", .leftMouseUp: "sobe", .rightMouseDown: "direito", .leftMouseDragged: "arrasta", .scrollWheel: "rola"]
    print("evento=\(nomes[tipo] ?? "?") cliques=\(e.getIntegerValueField(.mouseEventClickState)) linhas=\(e.getIntegerValueField(.scrollWheelEventDeltaAxis1)) pontos=\(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)) em=\(Int(e.location.x)),\(Int(e.location.y))")
    return Unmanaged.passUnretained(e)
}, userInfo: nil) {
    CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, escuta, 0), .commonModes)
    print("escuta=ativa")
} else { print("escuta=negada") }
while Date() < fim {
    let f = CGEventSource.flagsState(.combinedSessionState).rawValue & 0x1E0000
    let p = CGEvent(source: nil)?.location ?? .zero
    if f != antes || p != pos { antes = f; pos = p; print("flags=\(String(f, radix: 16)) mouse=\(Int(p.x)),\(Int(p.y))") }
    CFRunLoopRunInMode(.defaultMode, 0.01, false)
}
