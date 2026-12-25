import AppKit
import SwiftUI

/// Identidade visual Gino Terentim · Rethinking Learning.
enum GT {
    // Cores da casa
    static let orange = Color(hex: 0xE5662C)      // acento: fechamento de título, ação, destaque
    static let gold = Color(hex: 0xC9A24D)        // só grafismo
    static let terra = Color(hex: 0xB04A1C)
    static let green = Color(hex: 0x2E8B57)       // Mac com janela aberta
    static let greenDark = Color(hex: 0x1F6B41)
    static let greenSoft = Color(hex: 0xE3F1E8)
    static let paper = Color(hex: 0xF6F2EC)       // fundo claro
    static let card = Color(hex: 0xFAF7F1)
    static let ink = Color(hex: 0x2A211C)         // títulos
    static let body = Color(hex: 0x5A5045)        // corpo
    static let muted = Color(hex: 0x8D8377)       // metadados
    static let rule = Color(hex: 0xE2D9CD)        // filetes e bordas
    static let dark = Color(hex: 0x1B1512)        // fundo escuro
    static let darkCard = Color(hex: 0x241C17)
    static let darkBorder = Color(hex: 0x3A2E24)
    static let cream = Color(hex: 0xE8DED4)       // corpo sobre escuro
    static let creamBright = Color(hex: 0xFBEEE5)  // destaque sobre escuro

    enum Weight {
        case regular, medium, bold
        var postScriptName: String {
            switch self {
            case .regular: return "Poppins-Regular"
            case .medium: return "Poppins-Medium"
            case .bold: return "Poppins-Bold"
            }
        }
    }

    /// Poppins (embutida no app); se faltar, cai na fonte do sistema.
    static func font(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        .custom(weight.postScriptName, size: size)
    }

    /// O galgo com o sol.
    static let logo: NSImage? = Bundle.main.url(forResource: "logo-gt-mark", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    /// Garante a Poppins mesmo se o macOS não ler a chave ATSApplicationFontsPath.
    static func registerFonts() {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension.lowercased() == "ttf" {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

/// Hexágono de contorno, o grafismo dourado das páginas escuras.
struct Hexagon: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        for i in 0..<6 {
            let a = Double.pi / 3 * Double(i) + Double.pi / 6
            let pt = CGPoint(x: c.x + r * CGFloat(Foundation.cos(a)), y: c.y + r * CGFloat(Foundation.sin(a)))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}

/// Cabeçalho escuro da casa: galgo, assinatura, título em duas cores e ações.
struct BrandHeader: View {
    let subtitle: String
    let onRefresh: () -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack(alignment: .trailing) {
            GT.dark
            hexagons
            HStack(alignment: .center, spacing: 14) {
                if let logo = GT.logo {
                    Image(nsImage: logo)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 40)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("GINO TERENTIM")
                        .font(GT.font(13, .bold))
                        .tracking(2)
                        .foregroundStyle(GT.creamBright)
                    Text("RETHINKING LEARNING")
                        .font(GT.font(9, .medium))
                        .tracking(2.2)
                        .foregroundStyle(GT.muted)
                }
                Spacer(minLength: 20)
                VStack(alignment: .trailing, spacing: 2) {
                    (Text("Meus ").foregroundColor(GT.creamBright) + Text("Macs").foregroundColor(GT.orange))
                        .font(GT.font(26, .bold))
                    Text(subtitle)
                        .font(GT.font(12))
                        .foregroundStyle(GT.cream)
                }
                HStack(spacing: 8) {
                    Button(action: onRefresh) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(HeaderIconButton())
                    .help("Atualizar agora")
                    Button { openWindow(id: "celular") } label: {
                        Image(systemName: "iphone")
                    }
                    .buttonStyle(HeaderIconButton())
                    .help("Acesso pelo celular")
                    SettingsLink {
                        Image(systemName: "gearshape")
                    }
                    .buttonStyle(HeaderIconButton())
                    .help("Ajustes")
                }
                .padding(.leading, 8)
            }
            .padding(.horizontal, 24)
            .padding(.top, 30)       // espaço para os botões da janela
            .padding(.bottom, 18)
        }
        .frame(height: 104)
    }

    private var hexagons: some View {
        ZStack {
            Hexagon().stroke(GT.gold.opacity(0.35), lineWidth: 1.2).frame(width: 64, height: 64).offset(x: -250, y: -14)
            Hexagon().stroke(GT.gold.opacity(0.22), lineWidth: 1.2).frame(width: 64, height: 64).offset(x: -195, y: 18)
            Hexagon().stroke(GT.gold.opacity(0.14), lineWidth: 1.2).frame(width: 64, height: 64).offset(x: -305, y: 18)
        }
        .allowsHitTesting(false)
    }
}

struct HeaderIconButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(GT.creamBright)
            .frame(width: 34, height: 34)
            .background(
                Circle().fill(configuration.isPressed ? GT.orange : GT.darkCard)
            )
            .overlay(Circle().strokeBorder(GT.darkBorder))
            .contentShape(Circle())
    }
}

/// Botão de ação principal: laranja da casa.
struct BrandPrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(GT.font(13, .medium))
            .lineLimit(1)
            .fixedSize()          // o rótulo nunca quebra ("Controlar" inteiro)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(isEnabled ? (configuration.isPressed ? GT.terra : GT.orange) : GT.muted.opacity(0.45))
            )
            .contentShape(Capsule())
    }
}

/// Botão verde: trazer de volta a janela já aberta de um Mac.
struct BrandOpenButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(GT.font(13, .medium))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Capsule().fill(configuration.isPressed ? GT.greenDark : GT.green))
            .contentShape(Capsule())
    }
}

/// Sobrancelha da casa: rótulo em laranja e o traço até a margem.
struct Eyebrow: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Text(text.uppercased())
                .font(GT.font(11, .bold))
                .tracking(1.8)
                .foregroundStyle(GT.orange)
            Rectangle().fill(GT.rule).frame(height: 1)
        }
    }
}
