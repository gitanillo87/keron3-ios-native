import SwiftUI
import AVKit

struct DetailView: View {
    @EnvironmentObject var store: AppStore
    let kind: String
    let id: Int
    let title: String
    @State private var detail: TMDBDetail? = nil
    @State private var loading = true
    @State private var seasonNumber: Int = 1
    @State private var episodes: [TMDBEpisode] = []
    @State private var showSources = false
    @State private var sourceContext: SourceContext? = nil

    struct SourceContext: Identifiable { let id = UUID(); let kind: String; let tmdbId: Int; let season: Int?; let episode: Int?; let title: String }

    var body: some View {
        ScrollView {
            if let d = detail {
                ZStack(alignment: .bottomLeading) {
                    AsyncImage(url: TMDBService.shared.image(d.backdropPath, size: "w1280")) { img in img.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                        .frame(height: 360).clipped()
                    LinearGradient(colors:[.clear,.black.opacity(0.85)], startPoint:.top, endPoint:.bottom)
                    VStack(alignment:.leading, spacing:8) {
                        Text(d.displayTitle).font(.largeTitle.bold())
                        HStack { if !d.year.isEmpty { Text(d.year) }; if let r=d.runtime, r>0 { Text("\(r) min") }; if let v=d.voteAverage { Text(String(format:"â˜… %.1f", v)) } }.foregroundStyle(.secondary)
                        if let gs = d.genres, !gs.isEmpty { Text(gs.map{$0.name}.joined(separator:" Â· ")).font(.subheadline).foregroundStyle(.secondary) }
                    }.padding()
                }
                VStack(alignment:.leading, spacing:14) {
                    Text(d.overview ?? "Sin sinopsis").foregroundStyle(.secondary)
                    HStack(spacing:12) {
                        Button { sourceContext = SourceContext(kind: kind, tmdbId: id, season: nil, episode: nil, title: d.displayTitle); showSources = true } label: {
                            Label(kind=="movie" ? "Ver" : "Ver fuentes", systemImage: "play.fill").padding(.horizontal,18).padding(.vertical,10).background(.white).foregroundStyle(.black).clipShape(RoundedRectangle(cornerRadius:10))
                        }
                        Button {
                            store.toggleFavorite(FavoriteItem(kind: kind, tmdbId: id, title: d.displayTitle, posterPath: d.posterPath ?? "", year: d.year))
                        } label: {
                            Label(store.isFavorite(kind: kind, id: id) ? "En Mi lista" : "Mi lista", systemImage: store.isFavorite(kind: kind, id: id) ? "heart.fill" : "plus").padding(.horizontal,18).padding(.vertical,10).background(.white.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius:10))
                        }
                    }
                    if kind == "tv", let seasons = d.seasons?.filter({$0.seasonNumber >= 0}) {
                        Text("Temporadas").font(.title3.bold())
                        ScrollView(.horizontal, showsIndicators:false) { HStack { ForEach(seasons) { s in
                            Button(s.name ?? "T\(s.seasonNumber)") { seasonNumber = s.seasonNumber; Task { await loadSeason() } }
                                .padding(.horizontal,14).padding(.vertical,8)
                                .background(seasonNumber == s.seasonNumber ? Color.white.opacity(0.18) : Color.white.opacity(0.08))
                                .clipShape(Capsule())
                        } } }
                        ForEach(episodes) { ep in
                            Button { sourceContext = SourceContext(kind:"tv", tmdbId:id, season:ep.seasonNumber, episode:ep.episodeNumber, title:d.displayTitle); showSources = true } label: {
                                HStack(spacing:12) {
                                    AsyncImage(url: TMDBService.shared.image(ep.stillPath, size:"w300")) { img in img.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                                        .frame(width:140,height:80).clipShape(RoundedRectangle(cornerRadius:8))
                                    VStack(alignment:.leading) { Text("\(ep.seasonNumber)x\(String(format:"%02d", ep.episodeNumber)) Â· \(ep.name ?? "Episodio")").font(.subheadline.bold()).lineLimit(2)
                                        Text(ep.overview ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                    Spacer(); Image(systemName:"play.circle.fill")
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding()
            } else if loading { ProgressView("Cargandoâ€¦").padding() }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $sourceContext) { ctx in
            SourcesSheet(context: ctx)
                .environmentObject(store)
        }
    }

    func load() async {
        loading = true
        detail = try? await TMDBService.shared.detail(kind: kind, id: id, settings: store.settings)
        if kind == "tv" {
            seasonNumber = detail?.seasons?.first(where: {$0.seasonNumber > 0})?.seasonNumber ?? 1
            await loadSeason()
        }
        loading = false
    }
    func loadSeason() async {
        let res = try? await TMDBService.shared.season(tvId: id, season: seasonNumber, settings: store.settings)
        episodes = res?.episodes ?? []
    }
}

struct SourcesSheet: View {
    @EnvironmentObject var store: AppStore
    let context: DetailView.SourceContext
    @State private var sources: [SourceItem] = []
    @State private var loading = true
    @State private var resolving = false
    @State private var playerURL: URL? = nil
    @State private var error: String? = nil

    var body: some View {
        NavigationStack {
            Group {
                if loading { ProgressView("Buscando fuentesâ€¦").padding() }
                else if let error { Text(error).foregroundStyle(.red).padding() }
                else if sources.isEmpty { Text("No hay fuentes disponibles.").foregroundStyle(.secondary).padding() }
                else {
                    List(sources) { s in
                        Button { Task { await play(s) } } label: {
                            VStack(alignment:.leading, spacing:4) {
                                Text(s.title.isEmpty ? s.addon : s.title).font(.subheadline).lineLimit(2)
                                HStack { Text(s.addon); if !s.quality.isEmpty { Text(s.quality) }; if s.spanish { Text("ESP") }; if s.sizeGB>0 { Text(String(format:"%.2f GB", s.sizeGB)) } }.font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Fuentes")
            .toolbar { ToolbarItem(placement:.cancellationAction) { if resolving { ProgressView() } } }
            .task { await load() }
            .fullScreenCover(item: Binding(get: { playerURL.map { PlayerItem(url: $0) } }, set: { _ in playerURL = nil })) { item in
                PlayerView(url: item.url)
            }
        }
    }

    struct PlayerItem: Identifiable { let id = UUID(); let url: URL }

    func load() async {
        loading = true
        sources = await SourceService.shared.getSources(kind: context.kind, tmdbId: context.tmdbId, season: context.season, episode: context.episode, title: context.title, settings: store.settings)
        loading = false
    }
    func play(_ s: SourceItem) async {
        resolving = true; error = nil
        do { playerURL = try await DebridService.shared.resolve(s, settings: store.settings) }
        catch { self.error = error.localizedDescription }
        resolving = false
    }
}

struct PlayerView: View {
    let url: URL
    @Environment(\.dismiss) var dismiss
    var body: some View {
        ZStack(alignment:.topLeading) {
            VideoPlayer(player: AVPlayer(url: url)).ignoresSafeArea()
            Button("Cerrar") { dismiss() }.padding().background(.black.opacity(0.5)).clipShape(Capsule()).padding()
        }
    }
}

struct FavoritesView: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        List {
            if store.favorites.isEmpty { Text("No has aÃ±adido nada a Mi lista.").foregroundStyle(.secondary) }
            ForEach(store.favorites) { fav in
                NavigationLink(destination: DetailView(kind: fav.kind, id: fav.tmdbId, title: fav.title)) {
                    HStack {
                        AsyncImage(url: TMDBService.shared.image(fav.posterPath, size:"w185")) { img in img.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                            .frame(width:50,height:75).clipShape(RoundedRectangle(cornerRadius:6))
                        VStack(alignment:.leading) { Text(fav.title).bold(); Text(fav.kind == "movie" ? "PelÃ­cula" : "Serie").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }.onDelete { idx in store.favorites.remove(atOffsets: idx) }
        }.navigationTitle("Mi lista")
    }
}

struct SearchView: View {
    @EnvironmentObject var store: AppStore
    @State private var query = ""
    @State private var results: [TMDBItem] = []
    @State private var loading = false

    var body: some View {
        List {
            if loading { ProgressView("Buscandoâ€¦") }
            ForEach(results) { item in
                NavigationLink(destination: DetailView(kind: item.kind, id: item.id, title: item.displayTitle)) {
                    HStack(spacing:12) {
                        AsyncImage(url: TMDBService.shared.image(item.posterPath, size:"w185")) { img in img.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                            .frame(width:55, height:82).clipShape(RoundedRectangle(cornerRadius:8))
                        VStack(alignment:.leading, spacing:4) {
                            Text(item.displayTitle).bold()
                            Text((item.kind == "movie" ? "PelÃ­cula" : "Serie") + (item.year.isEmpty ? "" : " Â· \(item.year)")).font(.caption).foregroundStyle(.secondary)
                            Text(item.overview ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
            }
        }
        .navigationTitle("Buscar")
        .searchable(text: $query, prompt: "Busca pelÃ­culas y series")
        .onSubmit(of: .search) { Task { await runSearch() } }
    }

    func runSearch() async {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        loading = true
        results = (try? await TMDBService.shared.search(query, settings: store.settings)) ?? []
        loading = false
    }
}

struct HistoryView: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        List {
            if store.history.isEmpty { Text("TodavÃ­a no hay historial.").foregroundStyle(.secondary) }
            ForEach(store.history) { h in
                NavigationLink(destination: DetailView(kind: h.kind, id: h.tmdbId, title: h.title)) {
                    HStack {
                        AsyncImage(url: TMDBService.shared.image(h.posterPath, size:"w185")) { img in img.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                            .frame(width:50,height:75).clipShape(RoundedRectangle(cornerRadius:6))
                        VStack(alignment:.leading) { Text(h.title).bold(); Text(h.kind == "movie" ? "PelÃ­cula" : "Serie").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }.navigationTitle("Seguir viendo")
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        Form {
            Section("Cuentas") {
                NavigationLink {
                    AccountsView()
                } label: {
                    HStack {
                        Text("Gestionar cuentas")
                        Spacer()
                        Text(accountSummary).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Picker("Cuenta para reproducir", selection: $store.settings.provider) {
                    Text("AutomÃ¡tica (primera vinculada)").tag("auto")
                    Text("AllDebrid").tag("alldebrid")
                    Text("Real-Debrid").tag("realdebrid")
                    Text("TorBox").tag("torbox")
                    Text("Ninguna").tag("none")
                }
            }

            Section("Inicio") {
                NavigationLink {
                    MenuEditorView()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Editar filas")
                        Text("Ordena, oculta, aÃ±ade o renombra las filas del Inicio")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("CatÃ¡logo") {
                TextField("API key TMDB", text: $store.settings.tmdbKey)
                TextField("Idioma (es-ES)", text: $store.settings.language)
                TextField("RegiÃ³n (ES)", text: $store.settings.region)
            }
            Section("Fuentes") {
                Toggle("Torrentio", isOn: $store.settings.torrentio)
                TextField("Torrentio providers", text: $store.settings.torrentioProviders)
                Toggle("Peerflix", isOn: $store.settings.peerflix)
                TextField("Manifest extra", text: $store.settings.extraManifest)
                TextField("PeLis manifest URL (opcional)", text: $store.settings.pelisManifest)
                Toggle("Priorizar fuentes en espaÃ±ol", isOn: $store.settings.onlySpanish)
            }
            Section("Reproductor") {
                Toggle("TrÃ¡iler automÃ¡tico", isOn: $store.settings.autoTrailer)
                Toggle("Sonido en trÃ¡iler", isOn: $store.settings.trailerSound)
                HStack { Text("TamaÃ±o subtÃ­tulos"); Spacer(); Text("\(Int(store.settings.subtitleSize))") }
                Slider(value: $store.settings.subtitleSize, in: 14...40, step: 1)
            }
            Section("Diagnóstico") {
                NavigationLink {
                    LogView()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Ver log")
                        Text("Ver/copiar eventos para diagnosticar errores")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Acerca de") {
                Text("Ker0n3 Media").font(.headline)
                Text("Port iOS (SwiftUI) basado en la app Android de Ker0n3. Este producto usa la API de TMDB pero no estÃ¡ avalado ni certificado por TMDB.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("Ajustes")
    }

    private var accountSummary: String {
        let linked = PlayProvider.allCases.filter { store.isLinked($0) }
        if linked.isEmpty { return "Sin cuentas" }
        return linked.map(\.label).joined(separator: ", ")
    }
}


