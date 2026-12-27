import AVFoundation
import SwiftUI
import UltronCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            NightList {
                Section {
                    link("Inteligência artificial", "Quem responde: computador, nuvem ou este iPhone", "sparkles") { BrainView() }
                    link("Voz", "Como ele fala, ouve e é interrompido", "waveform") { VoiceView() }
                    link("Computador", model.pcState.title, "desktopcomputer") { ComputerView() }
                    link("Memória", "Ver, editar e apagar o que ele sabe", "brain.head.profile") { MemoryView() }.accessibilityIdentifier("memoria")
                    link("Permissões", "O que ele pode usar no iPhone", "hand.raised") { PermissionsView() }
                    link("Registro de ações", "Tudo o que já foi feito", "list.bullet.rectangle") { LogView() }
                }
                Section("Sobre você") {
                    TextField("Como quer ser chamado", text: $model.prefs.persona.callMe)
                    TextField("Sua cidade (para o clima)", text: $model.prefs.persona.homeCity)
                    Picker("Respostas", selection: $model.prefs.persona.length) { ForEach(Persona.Length.allCases) { Text($0.title).tag($0) } }
                }
                Section {
                    Toggle("Pedir Face ID para abrir", isOn: $model.prefs.lock)
                    Explain("Protege suas conversas e memórias se alguém pegar o iPhone desbloqueado.")
                }
                Section {
                    link("O que o iPhone não permite", "Limites do iOS e como contornar de forma correta", "iphone.slash") { LimitsView() }
                    Button("Rever a apresentação") { dismiss(); model.prefs.onboarded = false }
                }
                Section {
                    Explain("ULTRON para iPhone \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · Baseado no OpenUltron, de codeWithNitish01, sob a licença Apache 2.0.")
                }
            }
            .navigationTitle("Ajustes").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Pronto") { dismiss() }.accessibilityIdentifier("pronto") } }
        }
    }

    private func link<V: View>(_ title: String, _ sub: String, _ icon: String, @ViewBuilder _ to: @escaping () -> V) -> some View {
        NavigationLink(destination: to) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(sub).font(.caption).foregroundStyle(Color.soft)
                }
            } icon: { Image(systemName: icon).foregroundStyle(Color.ultron) }
        }
    }
}

// MARK: - IA

struct BrainView: View {
    @Environment(AppModel.self) private var model
    @State private var deviceProblem: String?
    @State private var checked = false

    var body: some View {
        @Bindable var model = model
        NightList {
            Section("Quem responde") {
                Picker("Modo", selection: $model.prefs.brain.mode) { ForEach(BrainSettings.Mode.allCases) { Text($0.title).tag($0) } }.pickerStyle(.inline).labelsHidden()
                Explain(model.prefs.brain.mode.explanation)
            }
            Section("Gratuitos") { rows(Provider.allCases.filter { !$0.isPaid }) }
            Section {
                rows(Provider.allCases.filter(\.isPaid))
                Explain("Só são usados depois que você colocar a chave e ligar. O custo vai direto para a sua conta no provedor.")
            } header: { Text("Pagos") }
            Section("Neste iPhone, sem internet") {
                Label(!checked ? "Verificando" : deviceProblem ?? "Pronto para responder sem internet.", systemImage: checked && deviceProblem == nil ? "checkmark.circle.fill" : "iphone")
                Explain("Horas, alarmes, lembretes, agenda, lanterna e abrir aplicativos funcionam sem internet em qualquer iPhone.")
            }
        }
        .navigationTitle("Inteligência artificial").navigationBarTitleDisplayMode(.inline)
        .task {
            deviceProblem = await model.local?.unavailableReason()
            checked = true
        }
    }

    private func rows(_ list: [Provider]) -> some View {
        ForEach(list) { p in
            NavigationLink { ProviderView(provider: p) } label: {
                HStack {
                    Text(p.name)
                    Spacer()
                    Text(state(p)).font(.footnote).foregroundStyle(state(p) == "Em uso" ? .green : Color.soft)
                }
            }
            .accessibilityIdentifier("ia-\(p.rawValue)")
        }
    }
    private func state(_ p: Provider) -> String {
        !model.savedKeys.contains(p) ? "Sem chave" : model.prefs.brain.isUsable(p, key: "x") ? "Em uso" : "Desligado"
    }
}

struct ProviderView: View {
    let provider: Provider
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var testing = false
    @State private var result: (ok: Bool, text: String)?

    private var saved: Bool { model.savedKeys.contains(provider) }

    var body: some View {
        @Bindable var model = model
        NightList {
            Section {
                Explain(provider.note)
                if let page = provider.keyPage { Link("Criar a chave no site oficial", destination: page) }
            }
            if provider == .custom {
                Section("Endereço") {
                    TextField("https://exemplo.com/v1", text: $model.prefs.brain.customBase).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Nome do modelo", text: $model.prefs.brain.customModel).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
            }
            Section("Chave") {
                SecureField(saved ? "Chave guardada. Cole outra para trocar" : "Cole a chave aqui", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("chave")
                Button(testing ? "Testando" : key.isEmpty ? "Testar a chave guardada" : "Salvar e testar") { save() }
                    .disabled(testing || (key.isEmpty && !saved))
                    .accessibilityIdentifier("salvarChave")
                if let result { Label(result.text, systemImage: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").font(.callout).foregroundStyle(result.ok ? .green : .yellow).accessibilityIdentifier("resultadoChave") }
                Explain("A chave fica no cofre do iPhone (Keychain), só neste aparelho, e só é enviada para \(provider == .custom ? "o endereço acima" : provider.name).")
            }
            if saved {
                Section {
                    if provider.isPaid {
                        Toggle("Autorizar uso pago", isOn: member($model.prefs.brain.paidEnabled))
                        Explain("Com isto ligado, cada resposta pode ser cobrada na sua conta.")
                    } else { Toggle("Usar este provedor", isOn: member($model.prefs.brain.disabled, inverted: true)) }
                    Toggle("Tentar primeiro", isOn: Binding(get: { model.prefs.brain.preferred == provider }, set: { model.prefs.brain.preferred = $0 ? provider : nil }))
                    if provider != .custom {
                        TextField("Modelo (padrão: \(provider.models.first ?? ""))", text: Binding(get: { model.prefs.brain.modelOverride[provider] ?? "" }, set: { model.prefs.brain.modelOverride[provider] = $0.isEmpty ? nil : $0 }))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Explain("Deixe em branco para usar o padrão. Alguns modelos do OpenRouter sem “:free” no nome são cobrados.")
                    }
                    Button("Apagar a chave deste iPhone", role: .destructive) {
                        do {
                            try model.setKey(provider, nil)
                            model.prefs.brain.paidEnabled.remove(provider)
                            result = nil
                        } catch { result = (false, error.localizedDescription) }
                    }
                }
            }
        }
        .navigationTitle(provider.name).navigationBarTitleDisplayMode(.inline)
    }

    private func member(_ set: Binding<Set<Provider>>, inverted: Bool = false) -> Binding<Bool> {
        Binding(get: { set.wrappedValue.contains(provider) != inverted },
                set: { on in if on != inverted { set.wrappedValue.insert(provider) } else { set.wrappedValue.remove(provider) } })
    }

    private func save() {
        result = nil
        if !key.isEmpty {
            // Uma chave colada na tela errada iria para o serviço errado.
            if provider != .custom, let owner = Provider.owner(of: key), owner != provider {
                result = (false, "Esta chave parece ser de \(owner.name). Ela não foi salva aqui.")
                return
            }
            do { try model.setKey(provider, key) } catch {
                result = (false, error.localizedDescription)
                return
            }
            key = ""
        }
        testing = true
        Task {
            let problem = await model.test(provider)
            testing = false
            result = problem.map { (false, $0) } ?? (true, "Funcionou.")
        }
    }
}

// MARK: - Voz

struct VoiceView: View {
    @Environment(AppModel.self) private var model
    @State private var sample = Speaker()

    var body: some View {
        @Bindable var model = model
        NightList {
            Section("Resposta falada") {
                Picker("Falar em voz alta", selection: $model.prefs.voice.speaks) { ForEach(VoicePreferences.Speaks.allCases) { Text($0.title).tag($0) } }
                VStack(alignment: .leading) {
                    Text("Velocidade: \(model.prefs.voice.speed, format: .number.precision(.fractionLength(1)))x")
                    Slider(value: $model.prefs.voice.speed, in: 0.6...1.8, step: 0.1) { Text("Velocidade da voz") }
                }
                Picker("Voz", selection: $model.prefs.voice.voiceID) {
                    Text("A melhor instalada").tag(String?.none)
                    ForEach(Speaker.brazilian, id: \.identifier) { Text(name($0)).tag(String?.some($0.identifier)) }
                }
                Button("Ouvir um exemplo") {
                    sample.hush()
                    sample.speed = model.prefs.voice.speed
                    sample.voiceID = model.prefs.voice.voiceID
                    sample.say("Olá. Eu sou o ULTRON. É assim que a minha voz soa.")
                }
                Explain("Para uma voz bem mais natural, baixe uma versão Premium ou Aprimorada: Ajustes do iPhone › Acessibilidade › Ler e Falar (ou Conteúdo Falado) › Vozes › Português (Brasil). As vozes da Siri não são liberadas para outros aplicativos.")
                Toggle("Usar a voz do computador", isOn: $model.prefs.voice.fromPC)
                Explain("Quando ele estiver conectado, a voz é gerada lá. Começa a falar um pouco mais tarde. Desconectado, volta para a voz do iPhone.")
            }
            Section("Conversa") {
                Toggle("Interromper falando por cima", isOn: $model.prefs.voice.flow.bargeIn)
                Explain("O microfone fica ligado enquanto ele responde. Diga “para” ou comece outro pedido.")
                Toggle("Continuar ouvindo depois da resposta", isOn: $model.prefs.voice.flow.continuous)
                Explain("Espera 7 segundos por uma nova fala e então desliga o microfone.")
            }
            Section("Ativação por voz") {
                Toggle("Acordar com “Ultron”", isOn: $model.prefs.voice.flow.wakeWord).disabled(!model.listener.worksOffline)
                Explain(model.listener.worksOffline
                    ? "Funciona só com o ULTRON aberto na tela: o iPhone não deixa um aplicativo escutar o tempo todo em segundo plano. O som é analisado no próprio aparelho. Gasta mais bateria. Com o app fechado, diga “E aí Siri, falar com o Ultron”."
                    : "Este iPhone ainda não reconhece português sem internet, então esta opção fica desligada para não enviar o som do ambiente. Baixe o ditado em português em Ajustes › Geral › Teclado, ou use “E aí Siri, falar com o Ultron”.")
            }
            Section("Reconhecimento da fala") {
                Toggle("Reconhecer no próprio iPhone", isOn: $model.prefs.voice.onDevice)
                Explain("Mais privado e funciona sem internet. Desligado, ou se o iPhone não souber português, a Apple recebe o áudio para transcrever.")
            }
        }
        .navigationTitle("Voz").navigationBarTitleDisplayMode(.inline)
        .onAppear { model.stop() }
        .onDisappear { sample.hush() }
    }

    private func name(_ v: AVSpeechSynthesisVoice) -> String {
        v.name + (v.quality == .premium ? " · Premium" : v.quality == .enhanced ? " · Aprimorada" : "")
    }
}

// MARK: - Limites

struct LimitsView: View {
    private let items: [(String, String)] = [
        ("Ler ou tocar na tela de outros aplicativos", "O iPhone isola cada aplicativo, e nenhum app da App Store ou instalado por você pode fazer o que o Pilot do Android faz. No lugar: abro aplicativos, deixo mensagens escritas para você enviar e rodo Atalhos que você criar."),
        ("Enviar WhatsApp ou SMS sozinho", "Eu escrevo a mensagem e abro a conversa certa. Quem toca em enviar é você."),
        ("Escutar com a tela apagada ou o app fechado", "Use “E aí Siri, falar com o Ultron”, o botão Ação ou o toque atrás do iPhone. Os dois últimos se configuram nos Ajustes do iPhone com o Atalho “Falar com o ULTRON”."),
        ("Mudar Wi-Fi, Bluetooth, volume e modos de foco", "O app Atalhos pode. Crie um Atalho com a ação e me peça para rodá-lo pelo nome."),
        ("Ver os alarmes do app Relógio", "Eu só vejo e cancelo os que eu mesmo criei."),
        ("Ler suas mensagens e notificações", "O iPhone não entrega isso a nenhum aplicativo. Copie o texto e diga “leia o que eu copiei”."),
    ]
    var body: some View {
        List(items, id: \.0) { item in
            VStack(alignment: .leading, spacing: 6) {
                Text(item.0).font(.headline)
                Text(item.1).font(.callout).foregroundStyle(Color.soft)
            }
            .listRowBackground(Color.panel)
        }
        .nightList().navigationTitle("Limites do iPhone").navigationBarTitleDisplayMode(.inline)
    }
}
