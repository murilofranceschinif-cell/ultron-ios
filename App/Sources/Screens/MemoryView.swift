import SwiftUI
import UltronCore

struct MemoryView: View {
    @Environment(AppModel.self) private var model
    @State private var items: [MemoryItem] = []
    @State private var editing: Draft?
    @State private var query = ""
    @State private var clearing = false

    struct Draft: Identifiable {
        var id = UUID()
        var existing: UUID?
        var text = "", kind = MemoryItem.Kind.fact
    }

    var body: some View {
        @Bindable var model = model
        NightList {
            Section {
                Toggle("Usar a memória", isOn: $model.prefs.memory)
                Explain("Com ela ligada, você pode dizer “lembra que eu sou vegetariano”. O ULTRON só guarda o que você pedir ou contar como preferência. Senhas, PINs, cartões e dados bancários são recusados.")
            }
            Section("O que eu sei sobre você") {
                ForEach(items.filter { query.isEmpty || $0.text.folded.contains(query.folded) }) { m in
                    Button { editing = Draft(existing: m.id, text: m.text, kind: m.kind) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(m.text).foregroundStyle(.white)
                            Text("\(m.kind.title) · \(m.updated.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(Color.soft)
                        }
                    }
                    .swipeActions { Button("Apagar", role: .destructive) { Task { await model.memory.delete(m.id); await load() } } }
                }
                if items.isEmpty { Text("Nada guardado ainda.").foregroundStyle(Color.soft) }
                Button("Adicionar memória", systemImage: "plus") { editing = Draft() }.accessibilityIdentifier("adicionarMemoria")
            }
            if !items.isEmpty { Section { Button("Apagar todas as memórias", role: .destructive) { clearing = true } } }
        }
        .searchable(text: $query, prompt: "Buscar na memória")
        .navigationTitle("Memória").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing, onDismiss: { Task { await load() } }) { MemoryEditor(draft: $0) }
        .confirmationDialog("Apagar todas as memórias?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Apagar tudo", role: .destructive) { Task { await model.memory.clear(); await load() } }
        } message: { Text("Isto não pode ser desfeito.") }
        .task { await load() }
    }

    private func load() async { items = await model.memory.all() }
}

private struct MemoryEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var draft: MemoryView.Draft
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            NightList {
                Section {
                    TextField("Ex.: Meu time é o Santos", text: $draft.text, axis: .vertical).lineLimit(2...6).accessibilityIdentifier("textoMemoria")
                    Picker("Tipo", selection: $draft.kind) { ForEach(MemoryItem.Kind.allCases) { Text($0.title).tag($0) } }
                }
                if let problem { Text(problem).foregroundStyle(Color.ultron).accessibilityIdentifier("erroMemoria") }
                if let id = draft.existing {
                    Button("Apagar esta memória", role: .destructive) { Task { await model.memory.delete(id); dismiss() } }
                }
            }
            .navigationTitle(draft.existing == nil ? "Nova memória" : "Editar memória").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar") { save() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        Task {
            do {
                if let id = draft.existing { try await model.memory.update(id, text: draft.text, kind: draft.kind) } else { try await model.memory.add(draft.text, kind: draft.kind) }
                dismiss()
            } catch MemoryStore.Failure.secret {
                problem = "Isso parece uma senha, um PIN ou um dado bancário. Eu não guardo esse tipo de coisa."
            } catch MemoryStore.Failure.full {
                problem = "A memória está cheia. Apague algo antigo primeiro."
            } catch { problem = "Escreva alguma coisa para guardar." }
        }
    }
}

struct LogView: View {
    @Environment(AppModel.self) private var model
    @State private var entries: [ActionEntry] = []

    var body: some View {
        NightList {
            Section { Explain("Tudo o que o ULTRON fez, tentou fazer ou que você recusou. Fica só neste iPhone, com senhas e chaves escondidas.") }
            Section {
                ForEach(entries) { e in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: icon(e.outcome)).foregroundStyle(e.outcome == .done ? .green : e.outcome == .failed ? .yellow : .gray)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(e.summary)
                            Text(e.result).font(.footnote).foregroundStyle(Color.soft).lineLimit(4)
                            Text(e.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(Color.soft.opacity(0.7))
                        }
                    }
                }
                if entries.isEmpty { Text("Nenhuma ação ainda.").foregroundStyle(Color.soft) }
            }
            if !entries.isEmpty { Section { Button("Limpar o registro", role: .destructive) { Task { await model.log.clear(); await load() } } } }
        }
        .navigationTitle("Registro de ações").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async { entries = await model.log.recent() }
    private func icon(_ o: ActionEntry.Outcome) -> String {
        switch o {
        case .done: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .refused: "hand.raised.fill"
        case .stopped: "stop.circle.fill"
        }
    }
}
