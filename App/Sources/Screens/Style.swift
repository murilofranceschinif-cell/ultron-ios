import SwiftUI
import UltronCore

extension Color {
    static let night = Color(red: 0.012, green: 0.006, blue: 0.01)
    static let ultron = Color(red: 1, green: 0.165, blue: 0.122)
    static let panel = Color(red: 0.075, green: 0.035, blue: 0.042)
    static let soft = Color.white.opacity(0.62)
}

extension View {
    /// Fundo preto em todas as listas.
    func nightList() -> some View {
        scrollContentBackground(.hidden).background(Color.night.ignoresSafeArea())
    }
    func panel(_ radius: CGFloat = 22) -> some View {
        background(Color.panel, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.ultron.opacity(0.28), lineWidth: 1))
    }
}

struct NightList<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { List { Group(content: content).listRowBackground(Color.panel) }.nightList() }
}

struct SolidButton: ButtonStyle {
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.ultron.opacity(on ? (c.isPressed ? 0.6 : 0.88) : 0.25), in: Capsule())
    }
}

struct QuietButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.headline).foregroundStyle(.white.opacity(c.isPressed ? 0.5 : 0.9)).frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.white.opacity(0.09), in: Capsule())
    }
}

/// Texto que explica uma configuração, logo abaixo dela.
struct Explain: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.footnote).foregroundStyle(Color.soft) }
}

extension PCState {
    var title: String {
        switch self {
        case .unlinked: "Nenhum computador"
        case .checking: "Procurando o computador"
        case .online: "Computador conectado"
        case .offline: "Computador fora do ar"
        case .unpaired: "Computador recusou este iPhone"
        }
    }
    var color: Color {
        switch self {
        case .online: .green
        case .unpaired: .ultron
        case .checking: .yellow
        default: .gray
        }
    }
}
