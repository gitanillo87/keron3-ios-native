import SwiftUI
import AVKit
import VLCKitSPM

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
    @State private var didAutoPlay = false

    var body: some View {
        NavigationStack {
            Group {
                if loading { ProgressView("Buscando fuentes...").padding() }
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
        let all = await SourceService.shared.getSources(kind: context.kind, tmdbId: context.tmdbId, season: context.season, episode: context.episode, title: context.title, settings: store.settings)
        sources = filterSources(all)
        loading = false
        if store.settings.autoPlaySource, !didAutoPlay, let first = sources.first {
            didAutoPlay = true
            await play(first)
        }
    }

    func play(_ s: SourceItem) async {
        resolving = true; error = nil
        do { playerURL = try await DebridService.shared.resolve(s, settings: store.settings) }
        catch { self.error = error.localizedDescription }
        resolving = false
    }

    private func filterSources(_ items: [SourceItem]) -> [SourceItem] {
        let excluded = Set(store.settings.excludedQualities
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty })
        guard !excluded.isEmpty else { return items }
        return items.filter { item in
            let hay = "\(item.title) \(item.quality)".lowercased()
            for ex in excluded {
                switch ex {
                case "cam":
                    if hay.contains("cam") || hay.contains("screener") || hay.contains("telesync") || hay.contains(" ts ") || hay.contains("hdts") { return false }
                case "480p", "sd":
                    if hay.contains("480p") || hay.contains("sd") || hay.contains("dvdrip") { return false }
                case "720p":
                    if hay.contains("720p") { return false }
                case "1080p":
                    if hay.contains("1080p") { return false }
                case "2160p", "4k":
                    if hay.contains("2160p") || hay.contains("4k") { return false }
                default:
                    if hay.contains(ex) { return false }
                }
            }
            return true
        }
    }
}


struct PlayerView: View {
    let url: URL
    @Environment(\.dismiss) var dismiss
    @StateObject private var model = VLCPlayerModel()
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCPlayerSurface(player: model.player)
                .ignoresSafeArea()
                .onTapGesture { toggleControls() }

            if showControls {
                VStack {
                    HStack {
                        Button { model.stop(); dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.headline)
                                .padding(10)
                                .background(.black.opacity(0.6))
                                .clipShape(Circle())
                        }
                        Spacer()
                        Text(model.statusText)
                            .font(.caption)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.black.opacity(0.5)).clipShape(Capsule())
                    }
                    Spacer()

                    // center controls
                    HStack(spacing: 40) {
                        Button { model.seek(by: -10); bumpControls() } label: {
                            Image(systemName: "gobackward.10").font(.system(size: 34))
                        }
                        Button { model.togglePlayPause(); bumpControls() } label: {
                            Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 64))
                        }
                        Button { model.seek(by: 10); bumpControls() } label: {
                            Image(systemName: "goforward.10").font(.system(size: 34))
                        }
                    }
                    .foregroundStyle(.white)
                    .shadow(radius: 6)

                    Spacer()

                    VStack(spacing: 10) {
                        // progress
                        VStack(spacing: 4) {
                            Slider(value: Binding(
                                get: { model.position },
                                set: { model.setPosition($0); bumpControls() }
                            ), in: 0...1)
                            .tint(.white)
                            HStack {
                                Text(model.timeText).font(.caption2.monospacedDigit())
                                Spacer()
                                Text(model.remainingText).font(.caption2.monospacedDigit())
                            }
                            .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 12) {
                            Button("Abrir en VLC") { openInVLC() }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(.orange.opacity(0.85)).clipShape(Capsule())
                            Button("Infuse") { openInInfuse() }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(.purple.opacity(0.85)).clipShape(Capsule())
                            Button("Copiar enlace") {
                                UIPasteboard.general.string = url.absoluteString
                                appLog("Player: enlace copiado")
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(.white.opacity(0.2)).clipShape(Capsule())
                        }
                        .font(.subheadline.bold())
                    }
                    .padding(.bottom, 20)
                }
                .padding()
                .background(
                    LinearGradient(colors: [.black.opacity(0.55), .clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                )
            }
        }
        .onAppear { model.start(url: url); scheduleHide() }
        .onDisappear { hideTask?.cancel(); model.stop() }
        .statusBarHidden(true)
    }

    private func toggleControls() {
        showControls.toggle()
        if showControls { scheduleHide() } else { hideTask?.cancel() }
    }

    private func bumpControls() {
        showControls = true
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { if model.isPlaying { withAnimation { showControls = false } } }
        }
    }

    private func openInVLC() {
        let encoded = url.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? url.absoluteString
        if let vlc = URL(string: "vlc-x-callback://x-callback-url/stream?url=\(encoded)") {
            appLog("Player: abriendo en VLC externo")
            UIApplication.shared.open(vlc)
        }
    }

    private func openInInfuse() {
        let encoded = url.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? url.absoluteString
        if let infuse = URL(string: "infuse://x-callback-url/play?url=\(encoded)") {
            appLog("Player: abriendo en Infuse")
            UIApplication.shared.open(infuse)
        }
    }
}

final class VLCPlayerModel: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let player = VLCMediaPlayer()
    @Published var isPlaying: Bool = false
    @Published var statusText: String = "Cargando..."
    @Published var position: Float = 0
    @Published var timeText: String = "--:--"
    @Published var remainingText: String = "--:--"
    private var timer: Timer?
    private var userScrubbing = false

    override init() {
        super.init()
        player.delegate = self
    }

    func start(url: URL) {
        let media = VLCMedia(url: url)
        media.addOptions(["network-caching": 3000])
        player.media = media
        player.play()
        appLog("VLC: start \(url.absoluteString.prefix(140))")
        startTimer()
    }

    func togglePlayPause() {
        if player.isPlaying { player.pause() } else { player.play() }
    }

    func seek(by seconds: Int32) {
        if seconds > 0 { player.jumpForward(seconds) } else { player.jumpBackward(-seconds) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.syncTime() }
    }

    func setPosition(_ pos: Float) {
        player.position = pos
        syncTime()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if player.isPlaying || player.state == .buffering || player.state == .opening {
            player.stop()
        }
        isPlaying = false
        appLog("VLC: stop")
    }

    func mediaPlayerStateChanged(_ aNotification: Notification?) {
        let state = player.state
        DispatchQueue.main.async {
            self.isPlaying = self.player.isPlaying
            switch state {
            case .opening: self.statusText = "Abriendo..."
            case .buffering: self.statusText = "Buffering..."
            case .playing: self.statusText = "Reproduciendo"
            case .paused: self.statusText = "Pausado"
            case .stopped: self.statusText = "Detenido"
            case .stopping: self.statusText = "Deteniendo..."
            case .ended: self.statusText = "Finalizado"
            case .error: self.statusText = "Error"
            case .esAdded: self.statusText = "Cargando pistas..."
            @unknown default: self.statusText = "Estado \(state.rawValue)"
            }
            self.syncTime()
        }
        appLog("VLC: state=\(state.rawValue) playing=\(player.isPlaying)")
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification?) {
        DispatchQueue.main.async { self.syncTime() }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.syncTime()
        }
    }

    private func syncTime() {
        let pos = player.position
        if pos.isFinite { position = pos }
        let t = player.time
        let remaining = player.remainingTime
        timeText = t.stringValue
        remainingText = remaining.stringValue
        isPlaying = player.isPlaying
    }
}


struct QualityFilterToggle: View {
    let label: String
    let key: String
    @ObservedObject var store: AppStore

    private var isOn: Binding<Bool> {
        Binding(
            get: {
                let parts = store.settings.excludedQualities.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                return parts.contains(key.lowercased())
            },
            set: { newValue in
                var parts = store.settings.excludedQualities.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
                if newValue {
                    if !parts.contains(key.lowercased()) { parts.append(key.lowercased()) }
                } else {
                    parts.removeAll { $0 == key.lowercased() }
                }
                store.settings.excludedQualities = parts.joined(separator: ",")
            }
        )
    }

    var body: some View {
        Toggle(label, isOn: isOn)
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
                Toggle("Reproducir mejor fuente automáticamente", isOn: $store.settings.autoPlaySource)
                Toggle("Tráiler automático", isOn: $store.settings.autoTrailer)
                Toggle("Sonido en tráiler", isOn: $store.settings.trailerSound)
                HStack { Text("Tamaño subtítulos"); Spacer(); Text("\(Int(store.settings.subtitleSize))") }
                Slider(value: $store.settings.subtitleSize, in: 14...40, step: 1)
            }
            Section("Calidad / filtros de fuentes") {
                Text("Descartar resoluciones").font(.subheadline)
                QualityFilterToggle(label: "CAM / Screener / TS", key: "cam", store: store)
                QualityFilterToggle(label: "SD / 480p", key: "480p", store: store)
                QualityFilterToggle(label: "720p", key: "720p", store: store)
                QualityFilterToggle(label: "1080p", key: "1080p", store: store)
                QualityFilterToggle(label: "4K / 2160p", key: "2160p", store: store)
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







