import AVFoundation

/// Anota as fases da conversa durante os testes de voz. No app instalado não faz nada.
enum Probe {
    #if DEBUG && targetEnvironment(simulator)
    static let folder = ProcessInfo.processInfo.environment["ULTRON_FALAS"].map { URL(fileURLWithPath: $0) }
    private static let queue = DispatchQueue(label: "registro")
    static func log(_ what: @autoclosure () -> String) {
        guard let folder else { return }
        let line = String(format: "%.2f ", ProcessInfo.processInfo.systemUptime) + what() + "\n"
        queue.async {
            let file = folder.appending(path: "registro.txt")
            guard let h = try? FileHandle(forWritingTo: file) else { return }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: Data(line.utf8))
            try? h.close()
        }
    }
    #else
    @inline(__always) static func log(_ what: @autoclosure () -> String) {}
    #endif
}

#if DEBUG && targetEnvironment(simulator)
/// O simulador não tem microfone nem reconhecimento de fala em português. No lugar deles, as palavras da gravação
/// que o teste pedir chegam no ritmo da fala, junto com o volume; a conversa e a voz são as de verdade.
final class TestMic: @unchecked Sendable {
    private let queue = DispatchQueue(label: "microfone-de-teste")
    private var timer: DispatchSourceTimer?
    private var samples: [Float] = []
    private var total = 0, words: [String] = [], given = 0
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!

    func start(_ give: @escaping (AVAudioPCMBuffer) -> Void, word: @escaping @Sendable (String) -> Void) {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: .milliseconds(64), leeway: .milliseconds(2))
        t.setEventHandler { [self] in
            load()
            guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024), let out = b.floatChannelData?[0] else { return }
            b.frameLength = 1024
            let n = min(1024, samples.count)
            for i in 0..<1024 { out[i] = (i < n ? samples[i] : 0) + Float.random(in: -0.0005...0.0005) }
            samples.removeFirst(n)
            give(b)
            while given < words.count, (total - samples.count) * words.count >= (given + 1) * total {
                word(words[given])
                given += 1
            }
        }
        timer = t
        t.resume()
    }

    func stop() { timer?.cancel(); timer = nil }

    private func load() {
        guard let order = Probe.folder?.appending(path: "tocar.txt"), let name = try? String(contentsOf: order, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: order)
        guard let f = try? AVAudioFile(forReading: Probe.folder!.appending(path: name + ".wav")), f.processingFormat.sampleRate == 16000,
              let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil,
              let data = b.floatChannelData?[0] else { return Probe.log("gravação ruim: \(name)") }
        samples = Array(UnsafeBufferPointer(start: data, count: Int(b.frameLength)))
        total = samples.count
        given = 0
        words = ((try? String(contentsOf: Probe.folder!.appending(path: name + ".txt"), encoding: .utf8)) ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        Probe.log("toca \(name)")
    }
}
#endif
