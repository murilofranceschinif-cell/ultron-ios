import LocalAuthentication
import SwiftUI
import UltronCore

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var page = 0
    private let last = 5

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0...last, id: \.self) { i in Capsule().fill(i <= page ? Color.ultron : .white.opacity(0.14)).frame(height: 3) }
            }
            .padding(.horizontal, 24).padding(.top, 8)
            .accessibilityElement().accessibilityLabel("Passo \(page + 1) de \(last + 1)").accessibilityIdentifier("passo-\(page)")
            content.frame(maxHeight: .infinity)
            HStack(spacing: 12) {
                if page > 0 { Button("Voltar") { page -= 1 }.buttonStyle(QuietButton()) }
                Button(page == last ? "Começar" : "Continuar") {
                    if page == last { model.prefs.onboarded = true } else { page += 1 }
                }.buttonStyle(SolidButton()).accessibilityIdentifier("continuar")
            }
            .padding(.horizontal, 24).padding(.bottom, 14)
        }
        .animation(.easeInOut(duration: 0.3), value: page)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case 0:
            VStack(spacing: 14) {
                Spacer()
                Color.clear.frame(maxWidth: 300).aspectRatio(1, contentMode: .fit)
                    .overlay { OrbView { OrbInput(state: .idle) }.scaleEffect(1.75).allowsHitTesting(false) }
                Text("ULTRON").font(.system(size: 36, weight: .semibold)).fontWidth(.expanded).tracking(9).shadow(color: .ultron, radius: 14)
                Text("Seu assistente pessoal.").foregroundStyle(Color.soft)
                Spacer()
                Text("Em cinco passos rápidos ele fica do seu jeito. Tudo pode ser mudado depois.").font(.callout).foregroundStyle(Color.soft).multilineTextAlignment(.center).padding(.horizontal, 36).padding(.bottom, 24)
            }
        case 1: step("Conecte uma inteligência", "Para conversar, o ULTRON usa um modelo de IA. Basta um: uma chave gratuita ou o seu computador, no próximo passo.") { FreeKeySection() }
        case 2: step("Conecte seu computador", "Opcional. Se você usa o OpenUltron no computador, ele pode ser o cérebro do iPhone, com o mesmo histórico.") { PairingSection() }
        case 3: step("Fale com ele", "Toque na esfera e fale. Ele para de ouvir quando você termina, responde em voz alta e pode ser interrompido.") { Section { PermissionRow(permission: .voice) } }
        case 4: step("O que ele pode usar", "Libere só o que quiser. Antes de apagar algo ou ligar para alguém, ele sempre pede sua confirmação.") {
                Section { ForEach([Permission.calendar, .reminders, .contacts, .notifications]) { PermissionRow(permission: $0) } }
            }
        default: MemoryStep()
        }
    }

    private func step<C: View>(_ title: String, _ sub: String, @ViewBuilder _ c: () -> C) -> some View { StepPage(title: title, sub: sub, content: c) }
}

private struct StepPage<C: View>: View {
    let title: String, sub: String
    @ViewBuilder let content: () -> C
    init(title: String, sub: String, @ViewBuilder content: () -> C) {
        self.title = title
        self.sub = sub
        let c = content()
        self.content = { c }
    }
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title).font(.largeTitle.bold()).fixedSize(horizontal: false, vertical: true)
                    Text(sub).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 20, leading: 14, bottom: 14, trailing: 14))
            }
            content().listRowBackground(Color.panel)
        }
        .nightList()
    }
}

private struct MemoryStep: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        StepPage(title: "O que ele lembra", sub: "O ULTRON guarda só o que você pedir ou contar como preferência. Você vê, edita e apaga tudo em Ajustes › Memória.") {
            Section {
                TextField("Como quer ser chamado", text: $model.prefs.persona.callMe)
                TextField("Sua cidade (para o clima)", text: $model.prefs.persona.homeCity)
                Toggle("Usar a memória", isOn: $model.prefs.memory)
                Explain("Fica neste iPhone. Só as memórias ligadas ao assunto acompanham a pergunta enviada à IA que você escolheu. Senhas e dados bancários nunca são guardados.")
            }
        }
    }
}

private struct FreeKeySection: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var busy = false
    @State private var result: (ok: Bool, text: String)?

    var body: some View {
        Section("Chave gratuita do Google") {
            Explain("1. Abra o Google AI Studio e entre com sua conta.\n2. Toque em “Create API key” e copie.\n3. Cole aqui. \(Provider.google.note)")
            if let page = Provider.google.keyPage { Link("Abrir o Google AI Studio", destination: page) }
            SecureField(model.savedKeys.contains(.google) ? "Chave guardada" : "Cole a chave aqui", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(busy ? "Testando" : "Salvar e testar") { save() }.disabled(busy || key.isEmpty)
            if let result { Label(result.text, systemImage: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(result.ok ? .green : .yellow).font(.callout) }
            Explain("Já tem chave do OpenRouter, da NVIDIA, do Claude ou da OpenAI? Cole aqui também: eu reconheço de quem é. Fica guardada só no cofre deste iPhone.")
        }
    }

    private func save() {
        let p = Provider.owner(of: key) ?? .google
        do { try model.setKey(p, key) } catch {
            result = (false, error.localizedDescription)
            return
        }
        key = ""
        busy = true
        Task {
            let problem = await model.test(p)
            busy = false
            if let problem { result = (false, problem) } else {
                result = (true, p.isPaid ? "\(p.name) funcionou. Para usar, autorize o uso pago em Ajustes › Inteligência artificial." : "\(p.name) funcionou.")
            }
        }
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scene
    @State private var problem: String?
    @State private var asked = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(Color.ultron)
            Text("ULTRON").font(.title.weight(.semibold)).fontWidth(.expanded).tracking(6)
            if let problem { Text(problem).font(.callout).foregroundStyle(Color.soft).multilineTextAlignment(.center).padding(.horizontal, 40) }
            Spacer()
            Button("Desbloquear") { Task { await unlock() } }.buttonStyle(SolidButton()).padding(24)
        }
        // O próprio Face ID tira o app do primeiro plano: pergunta uma vez por abertura, não em círculo.
        .onChange(of: scene, initial: true) { _, now in
            if now == .background { asked = false }
            guard now == .active, !asked else { return }
            asked = true
            Task { await unlock() }
        }
    }

    private func unlock() async {
        let c = LAContext()
        var e: NSError?
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: &e) else {
            // Sem código no iPhone não há como conferir quem é: trancar só prenderia o dono do lado de fora.
            model.prefs.lock = false
            model.unlocked()
            model.notice = "Este iPhone está sem código de bloqueio, então desliguei a proteção por Face ID."
            return
        }
        do { if try await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Abrir suas conversas e memórias") { model.unlocked() } } catch { problem = "Não desbloqueado." }
    }
}
