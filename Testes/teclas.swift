// Mostra quais teclas modificadoras o macOS está recebendo (só para o teste do controle).
import CoreGraphics
import Foundation
var antes: UInt64 = .max
var pos = CGPoint.zero
let fim = Date().addingTimeInterval(600)
setvbuf(stdout, nil, _IOLBF, 0)
while Date() < fim {
    let f = CGEventSource.flagsState(.combinedSessionState).rawValue & 0x1E0000
    let p = CGEvent(source: nil)?.location ?? .zero
    if f != antes || p != pos { antes = f; pos = p; print("flags=\(String(f, radix: 16)) mouse=\(Int(p.x)),\(Int(p.y))") }
    usleep(10_000)
}
