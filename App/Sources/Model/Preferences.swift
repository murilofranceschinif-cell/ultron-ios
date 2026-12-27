import Foundation
import UltronCore

struct VoicePreferences: Codable, Equatable {
    enum Speaks: String, Codable, CaseIterable, Identifiable {
        case whenSpoken, always, never
        var id: String { rawValue }
        var title: String {
            switch self {
            case .whenSpoken: "Quando eu falar"
            case .always: "Sempre"
            case .never: "Nunca"
            }
        }
    }
    var speaks: Speaks = .whenSpoken
    /// 1 = normal.
    var speed = 1.0
    /// nil = a melhor voz brasileira instalada.
    var voiceID: String?
    var fromPC = false
    /// Reconhecer a fala no próprio iPhone quando ele souber.
    var onDevice = true
    var flow = VoiceFlow.Options()
}

/// Escolhas sem segredos, em UserDefaults. Cada grupo em sua chave: uma mudança futura em um não apaga os outros.
struct Preferences: Equatable {
    var brain = BrainSettings()
    var persona = Persona()
    var voice = VoicePreferences()
    var memory = true
    var lock = false
    var onboarded = false

    private static func load<T: Decodable>(_ key: String, _ fallback: T) -> T {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } ?? fallback
    }
    private static func save<T: Encodable>(_ key: String, _ value: T) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    static func load() -> Preferences {
        let d = Preferences()
        return Preferences(brain: load("brain", d.brain), persona: load("persona", d.persona), voice: load("voice", d.voice),
                           memory: load("memory", d.memory), lock: load("lock", d.lock), onboarded: load("onboarded", d.onboarded))
    }

    func save(changedFrom old: Preferences) {
        if brain != old.brain { Self.save("brain", brain) }
        if persona != old.persona { Self.save("persona", persona) }
        if voice != old.voice { Self.save("voice", voice) }
        if memory != old.memory { Self.save("memory", memory) }
        if lock != old.lock { Self.save("lock", lock) }
        if onboarded != old.onboarded { Self.save("onboarded", onboarded) }
    }
}
