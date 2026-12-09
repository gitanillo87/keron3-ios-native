import SwiftUI
import AVKit

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @State private var rows: [String: [TMDBItem]] = [:]
    @State private var hero: TMDBItem? = nil
    @State private var selectedHero: TMDBItem? = nil
    @State private var loading = true

    private var visibleRows: [HomeRowConfig] { store.visibleHomeRows() }
    private var featured: TMDBItem? { selectedHero ?? hero }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let featured {
                    NavigationLink(destination: DetailView(kind: featured.kind, id: featured.id, title: featured.displayTitle)) {
                        HeroCard(item: featured)
                    }.buttonStyle(.plain)
                }

                ForEach(visibleRows) { row in
                    if let items = rows[row.key], !items.isEmpty {
                        let def = row.toCatalogDef()
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(row.label).font(.title3.bold())
                                    Text(row.kind == "movie" ? "Pel?culas" : "Series")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                NavigationLink(destination: CatalogGridView(def: def)) {
                                    Text("Ver todo")
                                }
                                .font(.subheadline)
                            }.padding(.horizontal)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: row.key.contains("top10") ? 8 : 12) {
                                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                        Button {
                                            withAnimation(.easeInOut(duration: 0.2)) { selectedHero = item }
                                        } label: {
                                            if row.key.contains("top10") {
                                                RankedPosterCard(item: item, rank: index + 1, selected: featured?.id == item.id)
                                            } else {
                                                PosterCard(item: item, selected: featured?.id == item.id)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .contextMenu {
                                            NavigationLink(destination: DetailView(kind: item.kind, id: item.id, title: item.displayTitle)) {
                                                Label("Ver ficha", systemImage: "info.circle")
                                            }
                                            Button {
                                                store.toggleFavorite(FavoriteItem(kind: item.kind, tmdbId: item.id, title: item.displayTitle, posterPath: item.posterPath ?? "", year: item.year))
                                            } label: {
                                                Label(store.isFavorite(kind: item.kind, id: item.id) ? "Quitar de Mi lista" : "A?adir a Mi lista", systemImage: "heart")
                                            }
                                        }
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

                if loading { ProgressView("Cargando.").frame(maxWidth: .infinity).padding() }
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
        var next: [String: [TMDBItem]] = [:]
        await refreshTraktIfNeeded()
        for row in visibleRows {
            let def = row.toCatalogDef()
            if def.ep.hasPrefix("local://") {
                next[row.key] = await localItems(for: def)
                if hero == nil { hero = next[row.key]?.first }
            } else if let res = try? await TMDBService.shared.catalog(def: def, page: 1, settings: store.settings) {
                next[row.key] = Array(res.results.prefix(14))
                if hero == nil { hero = res.results.first(where: { !($0.backdropPath ?? "").isEmpty }) ?? res.results.first }
            }
        }
        rows = next
        if hero == nil {
            hero = next.values.first?.first
        }
        if selectedHero == nil { selectedHero = hero }
        loading = false
    }

    private func refreshTraktIfNeeded() async {
        guard store.isTraktLinked() else { return }
        var s = store.settings
        await TraktService.shared.refreshTokenIfNeeded(settings: &s)
        if s.traktAccessToken != store.settings.traktAccessToken || s.traktExpiresAt != store.settings.traktExpiresAt {
            store.settings = s
        }
    }

    private func localItems(for def: CatalogDef) async -> [TMDBItem] {
        switch def.ep {
        case "local://continue-movies":
            if store.isTraktLinked() {
                let items = await TraktService.shared.playbackMovies(settings: store.settings)
                if !items.isEmpty { return await enrichTraktItems(items) }
            }
            return uniqueHistory(kind: "movie")
        case "local://continue-series":
            if store.isTraktLinked() {
                let items = await TraktService.shared.playbackEpisodes(settings: store.settings)
                if !items.isEmpty { return await enrichTraktItems(items) }
            }
            return uniqueHistory(kind: "tv")
        default:
            return []
        }
    }

    private func enrichTraktItems(_ items: [TraktService.PlaybackItem]) async -> [TMDBItem] {
        var out: [TMDBItem] = []
        for item in items.prefix(20) {
            // Try to fetch poster from TMDB detail; fallback to minimal item
            if let d = try? await TMDBService.shared.detail(kind: item.kind, id: item.tmdbId, settings: store.settings) {
                let poster = d.posterPath
                let backdrop = d.backdropPath
                let year = String((d.releaseDate ?? d.firstAirDate ?? item.year).prefix(4))
                out.append(TMDBItem(
                    id: item.tmdbId,
                    title: item.kind == "movie" ? (d.title ?? item.title) : nil,
                    name: item.kind == "tv" ? (d.name ?? item.title) : nil,
                    overview: d.overview,
                    posterPath: poster,
                    backdropPath: backdrop,
                    releaseDate: item.kind == "movie" ? year : nil,
                    firstAirDate: item.kind == "tv" ? year : nil,
                    voteAverage: d.voteAverage,
                    mediaType: item.kind,
                    genreIds: nil
                ))
            } else {
                out.append(TMDBItem(
                    id: item.tmdbId,
                    title: item.kind == "movie" ? item.title : nil,
                    name: item.kind == "tv" ? item.title : nil,
                    overview: nil,
                    posterPath: nil,
                    backdropPath: nil,
                    releaseDate: item.kind == "movie" ? item.year : nil,
                    firstAirDate: item.kind == "tv" ? item.year : nil,
                    voteAverage: nil,
                    mediaType: item.kind,
                    genreIds: nil
                ))
            }
        }
        return out
    }

    private func uniqueHistory(kind: String) -> [TMDBItem] {
        var seen = Set<Int>()
        let items = store.history.filter { $0.kind == kind }.compactMap { h -> TMDBItem? in
            guard !seen.contains(h.tmdbId) else { return nil }
            seen.insert(h.tmdbId)
            return TMDBItem(
                id: h.tmdbId,
                title: kind == "movie" ? h.title : nil,
                name: kind == "tv" ? h.title : nil,
                overview: nil,
                posterPath: h.posterPath.isEmpty ? nil : h.posterPath,
                backdropPath: nil,
                releaseDate: kind == "movie" ? h.year : nil,
                firstAirDate: kind == "tv" ? h.year : nil,
                voteAverage: nil,
                mediaType: kind,
                genreIds: nil
            )
        }
        return Array(items.prefix(20))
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
    var selected: Bool = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AsyncImage(url: TMDBService.shared.image(item.posterPath, size: "w342")) { img in
                img.resizable().scaledToFill()
            } placeholder: { Color.gray.opacity(0.2) }
            .frame(width: 140, height: 210)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Color.white : Color.clear, lineWidth: 2)
            )
            Text(item.displayTitle).font(.caption.bold()).lineLimit(2).frame(width: 140, alignment: .leading)
            Text(item.year).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct RankedPosterCard: View {
    let item: TMDBItem
    let rank: Int
    var selected: Bool = false
    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Text("\(rank)")
                .font(.system(size: 72, weight: .black))
                .foregroundStyle(.white.opacity(0.18))
                .frame(width: 44, alignment: .trailing)
                .offset(x: 8, y: 10)
            VStack(alignment: .leading, spacing: 6) {
                AsyncImage(url: TMDBService.shared.image(item.posterPath, size: "w342")) { img in
                    img.resizable().scaledToFill()
                } placeholder: { Color.gray.opacity(0.2) }
                .frame(width: 120, height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(selected ? Color.white : Color.clear, lineWidth: 2)
                )
                Text(item.displayTitle).font(.caption.bold()).lineLimit(2).frame(width: 120, alignment: .leading)
                Text(item.year).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

struct CatalogListView: View {
    @EnvironmentObject var store: AppStore
    let kind: String

    private var scope: MenuScope { kind == "movie" ? .movies : .series }

    private var defs: [CatalogDef] {
        store.enabledDefs(for: scope)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(defs, id: \.key) { def in
                    CatalogRowView(def: def)
                }
            }
            .padding(.vertical)
        }
        .navigationTitle(scope.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(destination: MenuEditorView(scope: scope)) { Image(systemName: "slider.horizontal.3") }
            }
        }
    }
}

struct CatalogRowView: View {
    @EnvironmentObject var store: AppStore
    let def: CatalogDef
    @State private var items: [TMDBItem] = []
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(def.label).font(.title3.bold())
                Spacer()
                NavigationLink(destination: CatalogGridView(def: def)) {
                    Text("Ver todo")
                }
                .font(.subheadline)
            }.padding(.horizontal)

            if items.isEmpty && !loaded {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(0..<6, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color.gray.opacity(0.2))
                                .frame(width: 140, height: 210)
                        }
                    }.padding(.horizontal)
                }
            } else if !items.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: def.key.contains("top10") ? 8 : 12) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            NavigationLink(destination: DetailView(kind: item.kind, id: item.id, title: item.displayTitle)) {
                                if def.key.contains("top10") {
                                    RankedPosterCard(item: item, rank: index + 1)
                                } else {
                                    PosterCard(item: item)
                                }
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal)
                }
            }
        }
        .task { await load() }
    }

    func load() async {
        guard !loaded else { return }
        if def.ep.hasPrefix("local://") {
            items = await localItems()
        } else if let res = try? await TMDBService.shared.catalog(def: def, page: 1, settings: store.settings) {
            items = Array(res.results.prefix(14))
        }
        loaded = true
    }

    private func localItems() async -> [TMDBItem] {
        let kind = def.kind
        // Trakt playback when linked
        if store.isTraktLinked() {
            await refreshTraktIfNeeded()
            if def.ep == "local://continue-movies" {
                let pb = await TraktService.shared.playbackMovies(settings: store.settings)
                if !pb.isEmpty { return await enrichTraktItems(pb) }
            } else if def.ep == "local://continue-series" {
                let pb = await TraktService.shared.playbackEpisodes(settings: store.settings)
                if !pb.isEmpty { return await enrichTraktItems(pb) }
            }
        }
        var seen = Set<Int>()
        let source = store.history.filter { $0.kind == kind }
        let mapped = source.compactMap { h -> TMDBItem? in
            guard !seen.contains(h.tmdbId) else { return nil }
            seen.insert(h.tmdbId)
            return TMDBItem(
                id: h.tmdbId,
                title: kind == "movie" ? h.title : nil,
                name: kind == "tv" ? h.title : nil,
                overview: nil,
                posterPath: h.posterPath.isEmpty ? nil : h.posterPath,
                backdropPath: nil,
                releaseDate: kind == "movie" ? h.year : nil,
                firstAirDate: kind == "tv" ? h.year : nil,
                voteAverage: nil,
                mediaType: kind,
                genreIds: nil
            )
        }
        return Array(mapped.prefix(20))
    }

    private func refreshTraktIfNeeded() async {
        guard store.isTraktLinked() else { return }
        var s = store.settings
        await TraktService.shared.refreshTokenIfNeeded(settings: &s)
        if s.traktAccessToken != store.settings.traktAccessToken || s.traktExpiresAt != store.settings.traktExpiresAt {
            store.settings = s
        }
    }

    private func enrichTraktItems(_ items: [TraktService.PlaybackItem]) async -> [TMDBItem] {
        var out: [TMDBItem] = []
        for item in items.prefix(20) {
            if let d = try? await TMDBService.shared.detail(kind: item.kind, id: item.tmdbId, settings: store.settings) {
                let year = String((d.releaseDate ?? d.firstAirDate ?? item.year).prefix(4))
                out.append(TMDBItem(
                    id: item.tmdbId,
                    title: item.kind == "movie" ? (d.title ?? item.title) : nil,
                    name: item.kind == "tv" ? (d.name ?? item.title) : nil,
                    overview: d.overview,
                    posterPath: d.posterPath,
                    backdropPath: d.backdropPath,
                    releaseDate: item.kind == "movie" ? year : nil,
                    firstAirDate: item.kind == "tv" ? year : nil,
                    voteAverage: d.voteAverage,
                    mediaType: item.kind,
                    genreIds: nil
                ))
            } else {
                out.append(TMDBItem(
                    id: item.tmdbId,
                    title: item.kind == "movie" ? item.title : nil,
                    name: item.kind == "tv" ? item.title : nil,
                    overview: nil,
                    posterPath: nil,
                    backdropPath: nil,
                    releaseDate: item.kind == "movie" ? item.year : nil,
                    firstAirDate: item.kind == "tv" ? item.year : nil,
                    voteAverage: nil,
                    mediaType: item.kind,
                    genreIds: nil
                ))
            }
        }
        return out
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

struct FavoritesView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        Group {
            if store.favorites.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "heart").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text("Tu lista está vacía").font(.headline)
                    Text("Guarda películas y series desde su ficha.").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                        ForEach(store.favorites) { fav in
                            NavigationLink(destination: DetailView(kind: fav.kind, id: fav.tmdbId, title: fav.title)) {
                                VStack(alignment: .leading, spacing: 6) {
                                    AsyncImage(url: TMDBService.shared.image(fav.posterPath, size: "w342")) { img in
                                        img.resizable().scaledToFill()
                                    } placeholder: { Color.gray.opacity(0.2) }
                                    .frame(width: 140, height: 210).clipShape(RoundedRectangle(cornerRadius: 10))
                                    Text(fav.title).font(.caption.bold()).lineLimit(2).frame(width: 140, alignment: .leading)
                                    Text(fav.year).font(.caption2).foregroundStyle(.secondary)
                                }
                            }.buttonStyle(.plain)
                        }
                    }.padding()
                }
            }
        }
        .navigationTitle("Mi lista")
    }
}

struct HistoryView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        Group {
            if store.history.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text("Sin historial").font(.headline)
                    Text("Lo que reproduzcas aparecerá aquí.").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.history) { item in
                        NavigationLink(destination: DetailView(kind: item.kind, id: item.tmdbId, title: item.title)) {
                            HStack(spacing: 12) {
                                AsyncImage(url: TMDBService.shared.image(item.posterPath, size: "w185")) { img in
                                    img.resizable().scaledToFill()
                                } placeholder: { Color.gray.opacity(0.2) }
                                .frame(width: 60, height: 90).clipShape(RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).font(.headline).lineLimit(2)
                                    Text(item.kind == "movie" ? "Película" : "Serie").font(.caption).foregroundStyle(.secondary)
                                    Text(item.year).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .onDelete { idx in store.history.remove(atOffsets: idx) }
                }
            }
        }
        .navigationTitle("Historial")
        .toolbar {
            if !store.history.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Borrar") { store.history.removeAll() }
                }
            }
        }
    }
}

struct SearchView: View {
    @EnvironmentObject var store: AppStore
    @State private var query = ""
    @State private var results: [TMDBItem] = []
    @State private var loading = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        List {
            if loading {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            }
            ForEach(results) { item in
                NavigationLink(destination: DetailView(kind: item.kind, id: item.id, title: item.displayTitle)) {
                    HStack(spacing: 12) {
                        AsyncImage(url: TMDBService.shared.image(item.posterPath, size: "w185")) { img in
                            img.resizable().scaledToFill()
                        } placeholder: { Color.gray.opacity(0.2) }
                        .frame(width: 60, height: 90).clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.displayTitle).font(.headline).lineLimit(2)
                            HStack(spacing: 6) {
                                Text(item.kind == "movie" ? "Película" : "Serie")
                                if !item.year.isEmpty { Text("·"); Text(item.year) }
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Buscar")
        .searchable(text: $query, prompt: "Película o serie")
        .onChange(of: query) { newValue in
            task?.cancel()
            let q = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { results = []; loading = false; return }
            task = Task {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run { loading = true }
                let r = (try? await TMDBService.shared.search(q, settings: store.settings)) ?? []
                guard !Task.isCancelled else { return }
                await MainActor.run { results = r; loading = false }
            }
        }
        .overlay {
            if !loading && results.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Busca una película o serie" : "Sin resultados")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}
