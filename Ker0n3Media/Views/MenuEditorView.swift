import SwiftUI

struct MenuEditorView: View {
    @EnvironmentObject var store: AppStore
    let scope: MenuScope
    @State private var showAddSheet = false
    @State private var editingRow: HomeRowConfig? = nil
    @State private var showResetConfirm = false

    init(scope: MenuScope = .home) {
        self.scope = scope
    }

    private var config: HomeMenuConfig { store.menuConfig(for: scope) }

    var body: some View {
        List {
            Section {
                Text("Ordena, oculta, renombra o añade filas para \(scope.title). Las categorías/géneros también se pueden añadir.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Filas de \(scope.title)") {
                if config.rows.isEmpty {
                    Text("No hay filas. Añade alguna o restablece.")
                        .foregroundStyle(.secondary)
                }
                ForEach(config.rows) { row in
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
                                if row.label != row.originalLabel { Text("· renombrada") }
                                if row.isCustom { Text("· añadida") }
                                if !row.enabled { Text("· oculta") }
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button {
                            editingRow = row
                        } label: {
                            Image(systemName: "pencil")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .onMove { from, to in
                    store.moveRows(scope: scope, from: from, to: to)
                }
                .onDelete { offsets in
                    let remaining = config.rows.enumerated().filter { !offsets.contains($0.offset) }
                    let visibleCount = remaining.filter { $0.element.enabled }.count
                    if visibleCount == 0 && !remaining.isEmpty { return }
                    store.removeRows(scope: scope, at: offsets)
                }
            }

            Section {
                Button {
                    showAddSheet = true
                } label: {
                    Label("Añadir fila / categoría", systemImage: "plus.circle")
                }
                .disabled(config.rows.count >= HomeMenuConfig.maxRows)

                Button(role: .destructive) {
                    showResetConfirm = true
                } label: {
                    Label("Restablecer menú", systemImage: "arrow.counterclockwise")
                }
            } footer: {
                Text("Máximo \(HomeMenuConfig.maxRows) filas. Puedes arrastrar para cambiar el orden.")
            }
        }
        .navigationTitle("Editar \(scope.title)")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
        }
        .sheet(isPresented: $showAddSheet) {
            NavigationStack { AddMenuRowView(scope: scope) }
        }
        .sheet(item: $editingRow) { row in
            NavigationStack {
                RenameRowView(name: row.label, original: row.originalLabel) { newValue in
                    var cfg = store.menuConfig(for: scope)
                    if let idx = cfg.rows.firstIndex(where: { $0.key == row.key }) {
                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        cfg.rows[idx].label = trimmed.isEmpty ? cfg.rows[idx].originalLabel : trimmed
                        store.setMenuConfig(cfg, for: scope)
                    }
                }
            }
            .presentationDetents([.height(260)])
        }
        .alert("Restablecer menú", isPresented: $showResetConfirm) {
            Button("Restablecer", role: .destructive) { store.resetMenu(scope: scope) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se volverá al menú por defecto de \(scope.title). Se perderán orden, nombres y filas ocultas/eliminadas.")
        }
    }

    private func toggle(_ row: HomeRowConfig) {
        var cfg = store.menuConfig(for: scope)
        guard let idx = cfg.rows.firstIndex(where: { $0.key == row.key }) else { return }
        let willDisable = cfg.rows[idx].enabled
        if willDisable {
            let visibleOthers = cfg.rows.filter { $0.enabled && $0.key != row.key }.count
            if visibleOthers == 0 { return }
        }
        cfg.rows[idx].enabled.toggle()
        store.setMenuConfig(cfg, for: scope)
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
    let scope: MenuScope
    @State private var catalog: CatalogFile = CatalogFile(lists: [], groups: [])
    @State private var query: String = ""
    @State private var filter: String = "all" // all / movie / tv

    private var available: [CatalogDef] {
        let existing = Set(store.menuConfig(for: scope).rows.map { $0.key })
        let base = catalog.lists.filter { def in
            guard HomeMenuStore.isSupported(ep: def.ep) else { return false }
            guard !existing.contains(def.key) else { return false }
            // Para Inicio permitimos todo; para Películas/Series mostramos el tipo correspondiente por defecto,
            // pero también permitimos el otro tipo/categorías si el filtro está en "all".
            switch filter {
            case "movie": return def.kind == "movie"
            case "tv": return def.kind == "tv"
            default:
                if scope == .movies { return def.kind == "movie" }
                if scope == .series { return def.kind == "tv" }
                return true
            }
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return base }
        return base.filter { $0.label.lowercased().contains(q) || $0.key.lowercased().contains(q) }
    }

    var body: some View {
        List {
            if store.menuConfig(for: scope).rows.count >= HomeMenuConfig.maxRows {
                Section { Text("Máximo \(HomeMenuConfig.maxRows) filas. Quita u oculta alguna antes.").foregroundStyle(.orange) }
            }
            Section {
                Picker("Mostrar", selection: $filter) {
                    Text("Recomendadas").tag("all")
                    Text("Películas").tag("movie")
                    Text("Series").tag("tv")
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Puedes añadir también categorías/géneros de películas y series.")
            }

            Section("Listas disponibles") {
                if available.isEmpty {
                    Text("No hay más listas para añadir.")
                        .foregroundStyle(.secondary)
                }
                ForEach(available, id: \.key) { def in
                    Button {
                        store.addRow(scope: scope, def: def)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(def.label)
                                Text(def.kind == "movie" ? "Películas / categoría" : "Series / categoría")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "plus.circle.fill").foregroundStyle(.blue)
                        }
                    }
                    .disabled(store.menuConfig(for: scope).rows.count >= HomeMenuConfig.maxRows)
                }
            }
        }
        .navigationTitle("Añadir a \(scope.title)")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Buscar lista o categoría")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
        }
        .onAppear { catalog = AppStore.loadCatalog() }
    }
}
