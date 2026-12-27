import AVFoundation
import Speech

/// Passa cada gravação pelo reconhecimento de fala da Apple, no Mac, e mostra o que ele entendeu.
@main struct Ouvir {
    static func main() async {
        setvbuf(stdout, nil, _IONBF, 0)
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
        print("OUVIU SFSpeech pt-BR no Mac: disponível \(SFSpeechRecognizer(locale: Locale(identifier: "pt-BR"))?.isAvailable ?? false)")
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "pt-BR")) else { return print("OUVIU sem português") }
        do {
            _ = try await AssetInventory.reserve(locale: locale)
            let probe = SpeechTranscriber(locale: locale, preset: .transcription)
            if let get = try await AssetInventory.assetInstallationRequest(supporting: [probe]) { try await get.downloadAndInstall() }
            for f in files {
                let t = SpeechTranscriber(locale: locale, preset: .transcription)
                let a = SpeechAnalyzer(modules: [t])
                let reading = Task { () -> String in
                    var out = ""
                    for try await r in t.results { out += String(r.text.characters) }
                    return out
                }
                let start = Date()
                if let last = try await a.analyzeSequence(from: AVAudioFile(forReading: f)) { try await a.finalizeAndFinish(through: last) } else { await a.cancelAndFinishNow() }
                let want = (try? String(contentsOf: f.deletingPathExtension().appendingPathExtension("txt"), encoding: .utf8)) ?? ""
                print("OUVIU \(f.lastPathComponent) [\(String(format: "%.1f", -start.timeIntervalSinceNow)) s]: “\(try await reading.value)” | esperado: \(want.trimmingCharacters(in: .newlines))")
            }
        } catch { print("OUVIU erro: \(error)") }
    }
}
