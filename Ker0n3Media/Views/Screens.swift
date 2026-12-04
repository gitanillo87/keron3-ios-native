import SwiftUI
import AVKit

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @State private var rows: [String: [TMDBItem]] = [:]
    @State private var hero: TMDBItem? = nil
    @State private var loading = true

    private var visibleRows: [HomeRowConfig] { store.visibleHomeRows() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let hero {
                    NavigationLink(destination: DetailView(kind: hero.kind, id: hero.id, title: hero.displayTitle)) {
                        HeroCard(item: hero)
                    }.buttonStyle(.plain)
                }

                ForEach(visibleRows) { row in
                    if let items = rows[row.key], !items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(row.label).font(.title3.bold())
                                    Text(row.kind == "movie" ? "Películas" : "Series")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                NavigationLink("Ver todo") { CatalogGridView(def: row.toCatalogDef()) }.font(.subheadline)
                            }.padding(.horizontal)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(items) { item in
                                        NavigationLink(destination: DetailView(kind: item.kind, id: item.id, title: item.displayTitle)) {
                                            PosterCard(item: item)
                                        }.buttonStyle(.plain)
                                    }
                                }.padding(.horizontal)
                            }
                        }
                    }
                }

                if !loading && visibleRows.isEmpty {
                    VStack(spacing: 10) {
                        Text("No hay filas visibles").font(.headline)
                        Text("Ve a Ajustes > Editar filas para activar o añadir filas.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }

                if loading { ProgressView("Cargando…").frame(maxWidth: .infinity).padding() }
            }.padding(.bottom, 24)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Ker0n3 Media")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { NavigationLink(destination: SearchView()) { Image(systemName: "magnifyingglass") } }
            ToolbarItem(placement: .topBarLeading) { NavigationLink(destination: HistoryView()) { Image(systemName: "clock.arrow.circlepath") } }
        }
        .task(id: visibleRows.map(\.key).joined(separator: "|")) { await load() }
    }

    func load() async {
        loading = true
        // keep existing rows for smoothness, but reload configured ones
        var next: [String: [TMDBItem]] = [:]
        for row in visibleRows {
            let def = row.toCatalogDef()
            if let res = try? await TMDBService.shared.catalog(def: def, page: 1, settings: store.settings) {
                next[row.key] = Array(res.results.prefix(14))
                if hero == nil { hero = res.results.first(where: { !($0.backdropPath ?? "").isEmpty }) ?? res.results.first }
            }
        }
        rows = next
        if hero == nil {
            hero = next.values.first?.first
        }
        loading = false
    }
}

struct HeroCard: View {
    let item: TMDBItem
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: TMDBService.shared.image(item.backdropPath ?? item.posterPath, size: "w1280")) { img in
                img.resizable().scaledToFill()
            } placeholder: { Color.gray.opacity(0.2) }
            .frame(height: 420).clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.2), .black.opacity(0.92)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 8) {
                Text(item.kind == "movie" ? "PELÍCULA DESTACADA" : "SERIE DESTACADA").font(.caption.bold()).foregroundStyle(.secondary)
                Text(item.displayTitle).font(.system(size: 34, weight: .bold))
                Text(item.overview ?? "").font(.subheadline).lineLimit(3).foregroundStyle(.secondary).frame(maxWidth: 500, alignment: .leading)
                HStack { Label("Ver", systemImage: "play.fill").padding(.horizontal,16).padding(.vertical,10).background(.white).foregroundStyle(.black).clipShape(RoundedRectangle(cornerRadius: 10))
                    Text("+ Mi lista").padding(.horizontal,16).padding(.vertical,10).background(.white.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 10)) }
            }.padding(20)
        }.clipShape(RoundedRectangle(cornerRadius: 0))
    }
}

struct PosterCard: View {
    let item: TMDBItem
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AsyncImage(url: TMDBService.shared.image(item.posterPath, size: "w342")) { img in img.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                .frame(width: 140, height: 210).clipShape(RoundedRectangle(cornerRadius: 10))
            Text(item.displayTitle).font(.caption.bold()).lineLimit(2).frame(width: 140, alignment: .leading)
            Text(item.year).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct CatalogListView: View {
    @EnvironmentObject var store: AppStore
    let kind: String
    @State private var defs: [CatalogDef] = []

    var body: some View {
        List {
            ForEach(defs, id: \.key) { def in
                NavigationLink(def.label) { CatalogGridView(def: def) }
            }
        }
        .navigationTitle(kind == "movie" ? "Películas" : "Series")
        .task { await load() }
    }
    func load() async {
        guard let url = Bundle.main.url(forResource: "listas", withExtension: "json"), let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(CatalogFile.self, from: data) else { return }
        defs = file.lists.filter { $0.kind == kind && $0.ep.range(of: "^(trending|movie|tv|discover|search)/", options: .regularExpression) != nil }
    }
}

struct CatalogGridView: View {
    @EnvironmentObject var store: AppStore
    let def: CatalogDef
    @State private var items: [TMDBItem] = []
    @State private var page = 1
    @State private var loading = false

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                ForEach(items) { item in
                    NavigationLink(destination: DetailView(kind: item.kind, id: item.id, title: item.displayTitle)) { PosterCard(item: item) }.buttonStyle(.plain)
                }
            }.padding()
            if loading { ProgressView().padding() }
            if !loading && !items.isEmpty { Button("Cargar más") { Task { await load(more: true) } }.padding() }
        }
        .navigationTitle(def.label)
        .task { await load(more: false) }
    }
    func load(more: Bool) async {
        guard !loading else { return }
        loading = true; if more { page += 1 } else { page = 1 }
        if let res = try? await TMDBService.shared.catalog(def: def, page: page, settings: store.settings) {
            if more { items.append(contentsOf: res.results) } else { items = res.results }
        }
        loading = false
    }
}
