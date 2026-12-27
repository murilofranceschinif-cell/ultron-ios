import AppIntents
import UIKit

/// “E aí Siri, perguntar ao ULTRON”. Responde sem abrir o app; o que precisar de confirmação não é feito por aqui.
struct AskIntent: AppIntent {
    static let title: LocalizedStringResource = "Perguntar ao ULTRON"
    static let description = IntentDescription("Faz uma pergunta ou um pedido e devolve a resposta. Use em Atalhos, no botão Ação ou com a Siri.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Pergunta", requestValueDialog: "O que você quer perguntar?")
    var question: String

    static var parameterSummary: some ParameterSummary { Summary("Perguntar ao ULTRON: \(\.$question)") }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let reply = await AppModel.shared.answerShortcut(question)
        return .result(value: reply, dialog: IntentDialog(stringLiteral: reply))
    }
}

/// Abre o app já ouvindo: para o botão Ação, o toque atrás do iPhone ou um widget de Atalhos.
struct TalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Falar com o ULTRON"
    static let description = IntentDescription("Abre o ULTRON já ouvindo você.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        // Espera a tela aparecer: o iPhone só libera o microfone com o app visível.
        for _ in 0..<20 where UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .milliseconds(100)) }
        let model = AppModel.shared
        if model.prefs.onboarded, !model.locked { model.startListening() }
        return .result()
    }
}

struct UltronShortcuts: AppShortcutsProvider {
    static let shortcutTileColor: ShortcutTileColor = .red

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TalkIntent(), phrases: ["Falar com o \(.applicationName)", "Abrir o \(.applicationName) ouvindo", "Chamar o \(.applicationName)"],
                    shortTitle: "Falar", systemImageName: "mic.fill")
        AppShortcut(intent: AskIntent(), phrases: ["Perguntar ao \(.applicationName)", "Pergunte ao \(.applicationName)", "Pedir ao \(.applicationName)"],
                    shortTitle: "Perguntar", systemImageName: "bubble.left.fill")
    }
}
