import SwiftUI
import UltronCore

struct HomeView: View {
    enum Sheet: String, Identifiable {
        case settings, history
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var model
    @State private var sheet: Sheet?
    @State private var chatting = false
    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            bar
            if chatting {
                orb(maxWidth: 150).padding(.top, -14).padding(.bottom, -22)
                ChatView()
            } else {
                Spacer(minLength: 0)
                hero
                Spacer(minLength: 0)
            }
            if let r = model.confirm.pending { ConfirmCard(request: r).transition(.move(edge: .bottom).combined(with: .opacity)) }
            if let n = model.notice { Notice(text: n) }
            controls
        }
        .animation(.spring(duration: 0.45), value: chatting)
        .animation(.spring(duration: 0.35), value: model.confirm.pending)
        .sheet(item: $sheet) { s in
            switch s {
            case .settings: SettingsView()
            case .history: HistoryView { chatting = true }
            }
        }
    }

    // MARK: -

    private var bar: some View {
        HStack {
            Button("Conversas", systemImage: "clock.arrow.circlepath") { sheet = .history }.accessibilityIdentifier("conversas")
            Spacer()
            if model.pcHost != nil {
                HStack(spacing: 6) {
                    Circle().fill(model.pcState.color).frame(width: 7, height: 7)
                    Text(model.pcState.isOnline ? "PC" : model.pcState.title).font(.caption2.weight(.medium)).foregroundStyle(Color.soft)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(model.pcState.title)
            } else if !model.online {
                Label("Sem internet", systemImage: "wifi.slash").font(.caption2).foregroundStyle(Color.soft).labelStyle(.titleAndIcon)
            }
            Spacer()
            if chatting && !model.turns.isEmpty { Button("Nova conversa", systemImage: "square.and.pencil") { model.newConversation() } }
            Button("Ajustes", systemImage: "slider.horizontal.3") { sheet = .settings }.accessibilityIdentifier("ajustes")
        }
        .labelStyle(.iconOnly).font(.title3).foregroundStyle(.white.opacity(0.8)).buttonStyle(BarButton())
        .padding(.horizontal, 14)
    }

    private func orb(maxWidth: CGFloat) -> some View {
        // O desenho ocupa pouco menos da metade do quadro; o resto é brilho, que pode sair da tela.
        Color.clear.frame(maxWidth: maxWidth).aspectRatio(1, contentMode: .fit)
            .overlay { OrbView(paused: sheet != nil) { AppModel.shared.orb() }.scaleEffect(1.75).allowsHitTesting(false) }
            .contentShape(Circle())
            .onTapGesture { model.tapMic() }
            .accessibilityElement().accessibilityLabel("ULTRON").accessibilityAddTraits(.isButton)
            .accessibilityHint("Toque para falar")
            .accessibilityIdentifier("esfera")
    }

    private var hero: some View {
        VStack(spacing: 12) {
            orb(maxWidth: 340).padding(.horizontal, 30)
            Text("ULTRON").font(.system(size: 34, weight: .semibold)).fontWidth(.expanded).tracking(9).padding(.leading, 9)
                .foregroundStyle(.white).shadow(color: .ultron.opacity(0.9), radius: 14)
            Text("Seu assistente pessoal.").font(.subheadline).foregroundStyle(Color.soft)
            Doing().frame(height: 96, alignment: .top).padding(.horizontal, 26).padding(.top, 10)
        }
    }

    private var controls: some View {
        HStack(alignment: .bottom, spacing: 12) {
            if chatting {
                TextField("Escreva para o ULTRON", text: $draft, axis: .vertical).lineLimit(1...5).focused($typing)
                    .padding(.horizontal, 16).padding(.vertical, 12).panel(24)
                    .accessibilityIdentifier("mensagem")
                    .onSubmit(send)
                if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    RoundButton(icon: "arrow.up", label: "Enviar", size: 48, filled: true, action: send).accessibilityIdentifier("enviar")
                } else if model.phase == .thinking || model.phase == .speaking {
                    RoundButton(icon: "stop.fill", label: "Parar", size: 48, filled: true) { model.stop() }.accessibilityIdentifier("parar")
                } else {
                    RoundButton(icon: "waveform", label: "Voltar para a voz", size: 48, filled: false) {
                        typing = false
                        chatting = false
                    }.accessibilityIdentifier("voz")
                }
            } else {
                RoundButton(icon: "keyboard", label: "Escrever", size: 52, filled: false) {
                    chatting = true
                    if model.phase == .idle || model.phase == .waiting { typing = true }
                }.accessibilityIdentifier("escrever")
                Spacer()
                MicButton()
                Spacer()
                RoundButton(icon: "stop.fill", label: "Parar tudo", size: 52, filled: false) { model.stop() }
                    .opacity(active ? 1 : 0.25).disabled(!active).accessibilityIdentifier("parar")
            }
        }
        .padding(.horizontal, chatting ? 14 : 30).padding(.top, 10).padding(.bottom, chatting ? 8 : 18)
    }

    private var active: Bool { model.phase != .idle && model.phase != .waiting }

    private func send() {
        let text = draft
        draft = ""
        model.send(text)
    }
}

private struct BarButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.frame(width: 44, height: 44).contentShape(Rectangle()).opacity(c.isPressed ? 0.4 : 1)
    }
}

struct RoundButton: View {
    let icon: String, label: String, size: CGFloat, filled: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size * 0.36, weight: .semibold)).foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(filled ? Color.ultron.opacity(0.88) : Color.white.opacity(0.09), in: Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

private struct MicButton: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let on = model.phase == .listening
        Button { model.tapMic() } label: {
            Image(systemName: on ? "arrow.up" : "mic.fill").font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 84, height: 84)
                .background(RadialGradient(colors: [.ultron, Color(red: 0.55, green: 0.02, blue: 0.04)], center: .top, startRadius: 4, endRadius: 80), in: Circle())
                .overlay(Circle().stroke(.white.opacity(on ? 0.9 : 0.18), lineWidth: on ? 2 : 1))
                .shadow(color: .ultron.opacity(on ? 0.95 : 0.5), radius: on ? 26 : 14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Enviar o que eu disse" : "Falar com o ULTRON")
        .accessibilityIdentifier("microfone")
    }
}

/// A área discreta que diz o que ele está fazendo.
private struct Doing: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).fontWidth(.expanded).foregroundStyle(Color.ultron).accessibilityIdentifier("estado")
            if !detail.isEmpty {
                Text(detail).font(.callout).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center).lineLimit(3).truncationMode(.head)
                    .accessibilityIdentifier("fala")
            }
        }
        .frame(maxWidth: .infinity).animation(.easeOut(duration: 0.2), value: title)
    }

    private var title: String {
        if let s = model.status, model.phase != .listening { return s }
        switch model.phase {
        case .idle: return "Toque para falar"
        case .waiting: return "Diga “Ultron”"
        case .listening: return "Ouvindo"
        case .thinking: return "Pensando"
        case .speaking: return "Falando"
        }
    }

    private var detail: String {
        switch model.phase {
        case .listening: model.transcript
        case .thinking where model.live.isEmpty: model.turns.last { $0.speaker == .user }?.text ?? ""
        default: model.live.isEmpty ? (model.turns.last?.text ?? "") : model.live
        }
    }
}

struct Notice: View {
    @Environment(AppModel.self) private var model
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(text).font(.footnote).foregroundStyle(.white.opacity(0.9)).frame(maxWidth: .infinity, alignment: .leading)
            Button("Fechar", systemImage: "xmark") { model.notice = nil }.labelStyle(.iconOnly).foregroundStyle(Color.soft)
        }
        .padding(14).panel(18).padding(.horizontal, 16).padding(.top, 8)
    }
}

struct ConfirmCard: View {
    @Environment(AppModel.self) private var model
    let request: ActionRequest
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Posso fazer isto?").font(.headline)
            ScrollView { Text(request.summary).font(.body).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }.frame(maxHeight: 150).fixedSize(horizontal: false, vertical: true)
            if let w = request.warning { Label(w, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.yellow) }
            HStack(spacing: 12) {
                Button("Cancelar") { model.confirm.answer(false, to: request.id) }.buttonStyle(QuietButton()).accessibilityIdentifier("cancelar")
                Button("Confirmar") { model.confirm.answer(true, to: request.id) }.buttonStyle(SolidButton()).accessibilityIdentifier("confirmar")
            }
        }
        .padding(18).panel(26).padding(.horizontal, 14).padding(.top, 8)
    }
}

struct ChatView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(model.turns) { TurnRow(turn: $0) }
                    if !model.live.isEmpty { TurnRow(turn: Turn(id: "agora", speaker: .ultron, text: model.live)) }
                    if model.phase == .thinking, model.live.isEmpty || model.status != nil {
                        Label(model.status ?? "Pensando", systemImage: "circle.hexagongrid.fill").font(.footnote).foregroundStyle(Color.ultron)
                            .symbolEffect(.pulse)
                    } else if let who = model.answeredBy, model.live.isEmpty {
                        Text("Respondido por \(who)").font(.caption2).foregroundStyle(Color.soft.opacity(0.7))
                    }
                    Color.clear.frame(height: 1).id("fim")
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .onChange(of: model.turns.count) { withAnimation { proxy.scrollTo("fim", anchor: .bottom) } }
            .onChange(of: model.live.count / 40) { proxy.scrollTo("fim", anchor: .bottom) }
        }
        .overlay {
            if model.turns.isEmpty && model.live.isEmpty {
                VStack(spacing: 10) {
                    Text("Experimente").font(.headline)
                    ForEach(["Que horas são?", "O que tenho na agenda amanhã?", "Me lembre de pagar a luz sexta às 9h"], id: \.self) { s in
                        Button(s) { model.send(s) }.font(.callout).padding(.horizontal, 16).padding(.vertical, 10).panel(18).buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct TurnRow: View {
    let turn: Turn
    var body: some View {
        switch turn.speaker {
        case .user:
            Text(turn.text).padding(.horizontal, 15).padding(.vertical, 10)
                .background(Color.ultron.opacity(0.24), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 44).textSelection(.enabled)
        case .ultron:
            Text(turn.text).foregroundStyle(.white.opacity(0.94)).frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 24).textSelection(.enabled)
                .accessibilityIdentifier("resposta")
        case .note:
            Label(turn.text, systemImage: "info.circle").font(.footnote).foregroundStyle(Color.soft).accessibilityIdentifier("aviso")
        }
    }
}
