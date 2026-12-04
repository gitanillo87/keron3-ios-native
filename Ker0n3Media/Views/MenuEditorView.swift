import SwiftUI

struct MenuEditorView: View {
    @EnvironmentObject var store: AppStore
    @State private var showAddSheet = false
    @State private var editingRow: HomeRowConfig? = nil
    @State private var newName: String = ""
    @State private var showResetConfirm = false

    var body: some View {
        List {
            Section {
                Text("Ordena, oculta o quita filas del Inicio. Las listas de TMDB se cargan al abrir la app.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Filas del Inicio") {
                if store.homeMenu.rows.isEmpty {
                    Text("No hay filas. Añade alguna o restablece.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.homeMenu.rows) { row in
                    HStack(spacing: 12) {
                        Button {
                            toggle(row)
                        } label: {
                            Image(systemName: row.enabled ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(row.enabled ? Color.green : Color.secondary)
                                .font(.title3)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.label)
                                .foregroundStyle(row.enabled ? .primary : .secondary)
                            HStack(spacing: 6) {
                                Text(row.kind == "movie" ? "Películas" : "Series")
                                if row.label != row.originalLabel {
                                    Text("· era «\(row.originalLabel)»")
                                }
                                if row.isCustom {
                                    Text("· añadida")
                                }
                                if !row.enabled {
                                    Text("· oculta")
                                }
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button {
                            editingRow = row
                            newName = row.label
                        } label: {
                            Image(systemName: "pencil")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .onMove { from, to in
                    store.moveHomeRows(from: from, to: to)
                }
                .onDelete { offsets in
                    // Evitar dejar el inicio sin filas visibles? Permitimos pero avisamos con comportamiento simple.
                    // Como Android: no dejar 0 visibles. Aquí comprobamos.
                    let remaining = store.homeMenu.rows.enumerated().filter { !offsets.contains($0.offset) }
                    let visibleCount = remaining.filter { $0.element.enabled }.count
                    if visibleCount == 0 && !remaining.isEmpty {
                        // no borrar la última visible: solo ocultar/borrar manteniendo una
                        return
                    }
                    store.removeHomeRow(at: offsets)
                }
            }

            Section {
                Button {
                    showAddSheet = true
                } label: {
                    Label("Añadir fila", systemImage: "plus.circle")
                }
                .disabled(store.homeMenu.rows.count >= HomeMenuConfig.maxRows)

                Button(role: .destructive) {
                    showResetConfirm = true
                } label: {
                    Label("Restablecer menú", systemImage: "arrow.counterclockwise")
                }
            } footer: {
                Text("Máximo \(HomeMenuConfig.maxRows) filas. Puedes arrastrar para cambiar el orden.")
            }
        }
        .navigationTitle("Editar filas")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
        }
        .sheet(isPresented: $showAddSheet) {
            NavigationStack { AddMenuRowView() }
        }
        .sheet(item: $editingRow) { row in
            NavigationStack {
                RenameRowView(name: row.label, original: row.originalLabel) { newValue in
                    if let idx = store.homeMenu.rows.firstIndex(where: { $0.key == row.key }) {
                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.homeMenu.rows[idx].label = trimmed.isEmpty ? store.homeMenu.rows[idx].originalLabel : trimmed
                    }
                }
            }
            .presentationDetents([.height(260)])
        }
        .alert("Restablecer menú", isPresented: $showResetConfirm) {
            Button("Restablecer", role: .destructive) { store.resetHomeMenu() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se volverá al menú por defecto. Se perderán el orden, nombres y filas ocultas/eliminadas.")
        }
    }

    private func toggle(_ row: HomeRowConfig) {
        guard let idx = store.homeMenu.rows.firstIndex(where: { $0.key == row.key }) else { return }
        let willDisable = store.homeMenu.rows[idx].enabled
        if willDisable {
            let visibleOthers = store.homeMenu.rows.filter { $0.enabled && $0.key != row.key }.count
            if visibleOthers == 0 { return } // no dejar 0 visibles (como Android)
        }
        store.homeMenu.rows[idx].enabled.toggle()
    }
}

struct RenameRowView: View {
    @Environment(\.dismiss) private var dismiss
    @State var name: String
    let original: String
    let onSave: (String) -> Void

    var body: some View {
        Form {
            Section("Nombre de la fila") {
                TextField("Nombre", text: $name)
            }
            Section {
                Button("Guardar") { onSave(name); dismiss() }
                if name != original {
                    Button("Restaurar nombre original") { name = original }
                }
            }
        }
        .navigationTitle("Cambiar nombre")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
        }
    }
}

struct AddMenuRowView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var catalog: CatalogFile = CatalogFile(lists: [], groups: [])
    @State private var query: String = ""

    var available: [CatalogDef] {
        let existing = Set(store.homeMenu.rows.map { $0.key })
        let base = catalog.lists.filter { def in
            HomeMenuStore.isSupported(ep: def.ep) && !existing.contains(def.key)
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return base }
        return base.filter { $0.label.lowercased().contains(q) || $0.key.lowercased().contains(q) }
    }

    var body: some View {
        List {
            if store.homeMenu.rows.count >= HomeMenuConfig.maxRows {
                Section { Text("Máximo \(HomeMenuConfig.maxRows) filas. Quita u oculta alguna antes.").foregroundStyle(.orange) }
            }
            Section("Listas disponibles") {
                if available.isEmpty {
                    Text("No hay más listas para añadir.")
                        .foregroundStyle(.secondary)
                }
                ForEach(available, id: \.key) { def in
                    Button {
                        store.addHomeRow(def: def)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(def.label)
                                Text(def.kind == "movie" ? "Películas" : "Series")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "plus.circle.fill").foregroundStyle(.blue)
                        }
                    }
                    .disabled(store.homeMenu.rows.count >= HomeMenuConfig.maxRows)
                }
            }
        }
        .navigationTitle("Añadir fila")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Buscar lista")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
        }
        .onAppear { catalog = AppStore.loadCatalog() }
    }
}

