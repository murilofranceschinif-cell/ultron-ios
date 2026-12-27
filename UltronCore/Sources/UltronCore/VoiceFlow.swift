import Foundation

/// A conversa por voz, sem áudio e sem tela: quem está falando, quando enviar, quando parar.
/// O app avisa o que aconteceu e executa os efeitos; assim tudo aqui é testável.
public struct VoiceFlow: Sendable {
    public enum Phase: String, Sendable, Equatable {
        case idle
        /// Só esperando ouvir “Ultron”, com o app aberto.
        case waiting
        case listening, thinking, speaking
    }

    public enum Effect: Equatable, Sendable {
        /// Começar um reconhecimento novo, sem o texto anterior.
        case fresh
        case send(String)
        /// Cancelar a resposta e calar a voz.
        case stopAnswer
        case confirm(Bool)
        case woke
        /// Ninguém falou nada.
        case gaveUp
    }

    public struct Options: Codable, Equatable, Sendable {
        /// Falar por cima do ULTRON interrompe.
        public var bargeIn = true
        /// Depois de responder, volta a ouvir por alguns segundos.
        public var continuous = true
        /// Acordar ao ouvir “Ultron” com o app aberto na tela.
        public var wakeWord = false
        public init() {}
    }

    static let patience: TimeInterval = 7
    static let longest: TimeInterval = 55

    public var options: Options
    public private(set) var phase: Phase = .idle
    /// O que você disse até agora, para mostrar na tela.
    public private(set) var transcript = ""
    /// O pedido atual veio pela voz.
    public private(set) var byVoice = false
    public private(set) var confirming = false

    private var began: TimeInterval = 0
    private var changed: TimeInterval = 0
    /// Trechos já fechados pelo reconhecedor nesta mesma fala.
    private var carried = ""
    private var afterWake = false
    private var yesAt: TimeInterval?

    public init(options: Options = Options()) { self.options = options }

    public var wantsMic: Bool {
        switch phase {
        case .idle: false
        case .waiting, .listening: true
        case .thinking, .speaking: byVoice && (options.bargeIn || confirming)
        }
    }

    // MARK: - O que o usuário faz

    /// O botão do microfone (ou a esfera).
    public mutating func tap(_ now: TimeInterval) -> [Effect] {
        switch phase {
        case .idle, .waiting: return listen(now)
        case .listening:
            let text = transcript
            if text.isEmpty { return rest(now) }
            return submit(text)
        case .thinking, .speaking: return [.stopAnswer] + listen(now)
        }
    }

    /// O botão de parar: cala, cancela e descansa.
    public mutating func stop(_ now: TimeInterval) -> [Effect] {
        let busy = phase == .thinking || phase == .speaking
        return (busy ? [.stopAnswer] : []) + rest(now)
    }

    /// Mensagem digitada.
    public mutating func typed() -> [Effect] {
        let busy = phase == .thinking || phase == .speaking
        byVoice = false
        confirming = false
        transcript = ""
        phase = .thinking
        return busy ? [.stopAnswer] : []
    }

    /// Liga ou desliga a espera por “Ultron” conforme a opção e o app estar visível.
    public mutating func setVisible(_ visible: Bool, _ now: TimeInterval) -> [Effect] {
        if visible, phase == .idle { return rest(now) }
        if !visible, phase == .waiting { phase = .idle }
        return []
    }

    // MARK: - O que o reconhecedor ouve

    /// `text` é tudo o que foi ouvido desde o último `fresh`; `said` são as falas recentes do ULTRON.
    public mutating func heard(_ text: String, final: Bool, said: [String], _ now: TimeInterval) -> [Effect] {
        let clean = said.isEmpty ? text : Speech.withoutEcho(text, said: said)
        if confirming {
            switch Speech.yesOrNo(clean) {
            case false?:
                confirming = false
                yesAt = nil
                return [.confirm(false), .fresh]
            case true?: if yesAt == nil { yesAt = now }
            case nil: yesAt = nil
            }
            return final && yesAt == nil ? [.fresh] : []
        }
        switch phase {
        case .idle: return []
        case .waiting:
            guard let rest = Speech.afterWakeWord(clean) else { return final ? [.fresh] : [] }
            _ = listen(now)
            afterWake = true
            transcript = rest
            return [.woke] + (final ? close() : [])
        case .listening:
            var t = clean
            if afterWake { t = Speech.afterWakeWord(t) ?? t }
            let full = [carried, t].filter { !$0.isEmpty }.joined(separator: " ")
            if full != transcript {
                transcript = full
                changed = now
            }
            return final ? close() : []
        case .thinking:
            if Speech.isStop(clean) { return stop(now) }
            return final ? [.fresh] : []
        case .speaking:
            if Speech.isStop(clean) { return stop(now) }
            guard options.bargeIn, Speech.isBargeIn(clean, speaking: said.joined(separator: " "), strict: clean != text) else { return final ? [.fresh] : [] }
            _ = listen(now)
            transcript = clean
            return [.stopAnswer] + (final ? close() : [])
        }
    }

    /// O tempo passando; o app chama algumas vezes por segundo.
    public mutating func tick(_ now: TimeInterval) -> [Effect] {
        if confirming {
            // Meio segundo sem mudar de ideia: “sim… não, espera” não vale como sim.
            guard let yesAt, now - yesAt >= 0.6 else { return [] }
            confirming = false
            self.yesAt = nil
            return [.confirm(true), .fresh]
        }
        switch phase {
        case .waiting:
            guard now - began > Self.longest else { return [] }
            began = now
            return [.fresh]
        case .listening:
            if transcript.isEmpty { return now - began > Self.patience ? [.gaveUp] + rest(now) : [] }
            let pause = Speech.soundsFinished(transcript) ? 1.0 : 1.9
            guard now - changed > pause || now - began > Self.longest else { return [] }
            if Speech.isStop(transcript) { return rest(now) }
            return submit(transcript)
        default: return []
        }
    }

    /// O reconhecedor caiu ou o microfone foi tomado: não perde o que já foi dito.
    public mutating func micLost(_ now: TimeInterval) -> [Effect] {
        switch phase {
        case .listening: return transcript.isEmpty ? quiet() : submit(transcript)
        case .waiting: return quiet()
        default:
            byVoice = false
            return []
        }
    }

    // MARK: - O que o assistente faz

    public mutating func startedSpeaking() { if phase == .thinking { phase = .speaking } }

    /// A resposta acabou e não há mais nada para falar.
    public mutating func finished(_ now: TimeInterval) -> [Effect] {
        guard phase == .thinking || phase == .speaking else { return [] }
        return byVoice && options.continuous ? listen(now) : rest(now)
    }

    public mutating func askConfirmation() {
        confirming = true
        yesAt = nil
    }

    /// Respondida por toque, ou o pedido foi cancelado.
    public mutating func confirmationClosed() {
        confirming = false
        yesAt = nil
    }

    // MARK: -

    private mutating func listen(_ now: TimeInterval) -> [Effect] {
        phase = .listening
        byVoice = true
        confirming = false
        transcript = ""
        carried = ""
        afterWake = false
        began = now
        changed = now
        return [.fresh]
    }

    private mutating func submit(_ text: String) -> [Effect] {
        phase = .thinking
        return [.send(text), .fresh]
    }

    private mutating func close() -> [Effect] {
        carried = transcript
        return [.fresh]
    }

    private mutating func rest(_ now: TimeInterval) -> [Effect] {
        _ = quiet()
        guard options.wakeWord else { return [] }
        phase = .waiting
        began = now
        return [.fresh]
    }

    private mutating func quiet() -> [Effect] {
        phase = .idle
        byVoice = false
        confirming = false
        transcript = ""
        carried = ""
        return []
    }
}
