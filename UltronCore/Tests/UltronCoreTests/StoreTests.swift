import XCTest
@testable import UltronCore

final class StoreTests: XCTestCase {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("s-\(UUID()).json")

    func testMemoryPersistsSearchesAndEdits() async throws {
        let m = MemoryStore(url: url)
        try await m.add("eu estaciono no piso 3")
        try await m.add("Prefiro café sem açúcar", kind: .preference)
        try await m.add("eu estaciono no piso 3") // de novo: não duplica
        let again = MemoryStore(url: url)
        let all = await again.all()
        XCTAssertEqual(all.count, 2)
        let hit = await again.search("onde estacionei o carro?")
        XCTAssertEqual(hit.map(\.text), ["eu estaciono no piso 3"])
        let miss = await again.search("qual a capital da França")
        XCTAssertTrue(miss.isEmpty)
        try await again.update(hit[0].id, text: "eu estaciono no piso 5", kind: .routine)
        await again.delete(all.first { $0.kind == .preference }!.id)
        let end = await MemoryStore(url: url).all()
        XCTAssertEqual(end.map(\.text), ["eu estaciono no piso 5"])
    }

    func testDisabledMemoryStaysHome() async throws {
        let m = MemoryStore(url: nil)
        try await m.add("gosto de xadrez")
        await m.setEnabled(false)
        let r = await m.relevant(to: "xadrez")
        XCTAssertTrue(r.isEmpty)
    }

    func testRelevantIsBounded() async throws {
        let m = MemoryStore(url: nil)
        for i in 0..<100 { try await m.add("fato número \(i) sem graça") }
        try await m.add("meu dentista se chama Carlos")
        let r = await m.relevant(to: "quem é o meu dentista?")
        XCTAssertEqual(r.first?.text, "meu dentista se chama Carlos")
        XCTAssertLessThanOrEqual(r.count, 24)
    }

    func testBrokenFileIsKeptAside() async throws {
        try Data("{lixo".utf8).write(to: url)
        let m = MemoryStore(url: url)
        try await m.add("novo começo")
        let dir = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        XCTAssertTrue(dir.contains { $0.hasPrefix(url.lastPathComponent + ".ilegivel") })
    }

    func testHistory() async {
        let h = HistoryStore(url: url), id = UUID()
        await h.append([Turn(speaker: .user, text: "Qual o melhor vinho para lasanha?"), Turn(speaker: .ultron, text: "Um Chianti."), Turn(speaker: .note, text: "aviso")], to: id, queue: true)
        let again = HistoryStore(url: url)
        let c = await again.conversation(id)
        XCTAssertEqual(c?.title, "Qual o melhor vinho para lasanha?")
        let q = await again.unsent()
        XCTAssertEqual(q.count, 2)
        let found = await again.search("vinho lasanha")
        XCTAssertEqual(found.first?.turn.speaker, .user)
        await again.markSent(Set(q.map(\.id)))
        let new = await again.merge(fromPC: [Turn(id: "pc-1", speaker: .user, text: "do pc", from: "pc")] + q)
        XCTAssertEqual(new, 1)
        let twice = await again.merge(fromPC: [Turn(id: "pc-1", speaker: .user, text: "do pc", from: "pc")])
        XCTAssertEqual(twice, 0)
        await again.delete(id)
        let left = await HistoryStore(url: url).all()
        XCTAssertEqual(left.map(\.id), [HistoryStore.pcConversation])
    }
}
