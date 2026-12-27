import SwiftUI
import UltronCore

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var all: [Conversation] = []
    @State private var query = ""
    @State private var clearing = false
    @State private var renaming: Conversation?
    @State private var title = ""
    let opened: () -> Void

    private var shown: [Conversation] {
        query.isEmpty ? all : all.filter { c in c.title.folded.contains(query.folded) || c.turns.contains { $0.text.folded.contains(query.folded) } }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(shown) { c in
                    Button {
                        model.open(c)
                        opened()
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(c.title).lineLimit(1).foregroundStyle(.white)
                            Text(c.updated.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(Color.soft)
                        }
                    }
                    .swipeActions {
                        Button("Apagar", role: .destructive) { Task { await model.forget(c.id); await load() } }
                        Button("Renomear") { title = c.title; renaming = c }.tint(.gray)
                    }
                    .listRowBackground(Color.panel)
                }
                if !all.isEmpty {
                    Section { Button("Apagar todas as conversas", role: .destructive) { clearing = true } }.listRowBackground(Color.panel)
                }
            }
            .nightList()
            .overlay {
                if all.isEmpty { ContentUnavailableView("Nenhuma conversa ainda", systemImage: "bubble.left.and.bubble.right", description: Text("O que você falar com o ULTRON aparece aqui e fica só neste iPhone e, se conectado, no seu computador.")) } else if shown.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .searchable(text: $query, prompt: "Buscar nas conversas")
            .navigationTitle("Conversas").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Nova", systemImage: "square.and.pencil") {
                        model.newConversation()
                        opened()
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Apagar todas as conversas deste iPhone?", isPresented: $clearing, titleVisibility: .visible) {
                Button("Apagar tudo", role: .destructive) { Task { await model.history.clear(); model.newConversation(); await load() } }
            } message: { Text("Isto não pode ser desfeito. O histórico guardado no computador continua lá.") }
            .alert("Renomear conversa", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Nome", text: $title)
                Button("Salvar") { if let c = renaming { Task { await model.history.rename(c.id, title); await load() } } }
                Button("Cancelar", role: .cancel) {}
            }
        }
        .task { await load() }
    }

    private func load() async { all = await model.history.all() }
}
