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
            detailContent
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $sourceContext) { ctx in
            SourcesSheet(context: ctx)
                .environmentObject(store)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if let d = detail {
            detailHeader(d)
            detailBody(d)
        } else if loading {
            ProgressView("Cargando...").padding()
        }
    }

    @ViewBuilder
    private func detailHeader(_ d: TMDBDetail) -> some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: TMDBService.shared.image(d.backdropPath, size: "w1280")) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                Color.gray.opacity(0.2)
            }
            .frame(height: 360)
            .clipped()

            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)

            VStack(alignment: .leading, spacing: 8) {
                Text(d.displayTitle).font(.largeTitle.bold())
                detailMetaLine(d)
                detailGenresLine(d)
            }
            .padding()
        }
    }

    @ViewBuilder
    private func detailMetaLine(_ d: TMDBDetail) -> some View {
        HStack {
            if !d.year.isEmpty { Text(d.year) }
            if let r = d.runtime, r > 0 { Text("\(r) min") }
            if let v = d.voteAverage { Text(String(format: "? %.1f", v)) }
        }
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func detailGenresLine(_ d: TMDBDetail) -> some View {
        let genres = d.genres ?? []
        if !genres.isEmpty {
            Text(genres.map { $0.name }.joined(separator: " ? "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func detailBody(_ d: TMDBDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(d.overview ?? "Sin sinopsis").foregroundStyle(.secondary)
            actionButtons(d)
            castSection(d)
            seasonsSection(d)
            similarSection(d)
        }
        .padding()
    }

    @ViewBuilder
    private func actionButtons(_ d: TMDBDetail) -> some View {
        HStack(spacing: 12) {
            Button {
                sourceContext = SourceContext(kind: kind, tmdbId: id, season: nil, episode: nil, title: d.displayTitle)
                showSources = true
            } label: {
                Label(kind == "movie" ? "Ver" : "Ver fuentes", systemImage: "play.fill")
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(.white)
                    .foregroundStyle(.black)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            Button {
                store.toggleFavorite(FavoriteItem(kind: kind, tmdbId: id, title: d.displayTitle, posterPath: d.posterPath ?? "", year: d.year))
            } label: {
                Label(store.isFavorite(kind: kind, id: id) ? "En Mi lista" : "Mi lista", systemImage: store.isFavorite(kind: kind, id: id) ? "heart.fill" : "plus")
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(.white.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    @ViewBuilder
    private func castSection(_ d: TMDBDetail) -> some View {
        let cast = d.credits?.cast ?? []
        if !cast.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Reparto").font(.title3.bold())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(cast.prefix(20))) { person in
                            if let pid = person.id {
                                NavigationLink(destination: ActorView(personId: pid, name: person.name ?? "Actor")) {
                                    CastCard(person: person)
                                }.buttonStyle(.plain)
                            } else {
                                CastCard(person: person)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func seasonsSection(_ d: TMDBDetail) -> some View {
        if kind == "tv" {
            let seasons = (d.seasons ?? []).filter { $0.seasonNumber >= 0 }
            if !seasons.isEmpty {
                Text("Temporadas").font(.title3.bold())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(seasons) { s in
                            Button(s.name ?? "T\(s.seasonNumber)") {
                                seasonNumber = s.seasonNumber
                                Task { await loadSeason() }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(seasonNumber == s.seasonNumber ? Color.white.opacity(0.18) : Color.white.opacity(0.08))
                            .clipShape(Capsule())
                        }
                    }
                }
                ForEach(episodes) { ep in
                    Button {
                        sourceContext = SourceContext(kind: "tv", tmdbId: id, season: ep.seasonNumber, episode: ep.episodeNumber, title: d.displayTitle)
                        showSources = true
                    } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: TMDBService.shared.image(ep.stillPath, size: "w300")) { img in
                                img.resizable().scaledToFill()
                            } placeholder: {
                                Color.gray.opacity(0.2)
                            }
                            .frame(width: 140, height: 80)
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                            VStack(alignment: .leading) {
                                Text("\(ep.seasonNumber)x\(String(format: "%02d", ep.episodeNumber)) ? \(ep.name ?? "Episodio")")
                                    .font(.subheadline.bold())
                                    .lineLimit(2)
                                Text(ep.overview ?? "")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Image(systemName: "play.circle.fill")
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func similarSection(_ d: TMDBDetail) -> some View {
        let recs = d.recommendations?.results ?? []
        let sim = d.similar?.results ?? []
        let similarItems = recs.isEmpty ? sim : recs
        if !similarItems.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Contenido similar").font(.title3.bold())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(similarItems) { item in
                            NavigationLink(destination: DetailView(kind: item.kind, id: item.id, title: item.displayTitle)) {
                                PosterCard(item: item)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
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

struct CastCard: View {
    let person: TMDBPerson
    var body: some View {
        VStack(spacing: 6) {
            AsyncImage(url: TMDBService.shared.image(person.profilePath, size: "w185")) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                ZStack { Color.gray.opacity(0.2); Image(systemName: "person.fill").foregroundStyle(.secondary) }
            }
            .frame(width: 90, height: 120)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(person.name ?? "?").font(.caption.bold()).lineLimit(2).multilineTextAlignment(.center).frame(width: 90)
            Text(person.character ?? person.job ?? "").font(.caption2).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center).frame(width: 90)
        }
    }
}

struct ActorView: View {
    @EnvironmentObject var store: AppStore
    let personId: Int
    let name: String
    @State private var detail: TMDBPersonDetail? = nil
    @State private var credits: [TMDBPersonCredit] = []
    @State private var loading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    AsyncImage(url: TMDBService.shared.image(detail?.profilePath, size: "w342")) { img in
                        img.resizable().scaledToFill()
                    } placeholder: {
                        ZStack { Color.gray.opacity(0.2); Image(systemName: "person.fill").font(.largeTitle).foregroundStyle(.secondary) }
                    }
                    .frame(width: 120, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 8) {
                        Text(detail?.name ?? name).font(.title2.bold())
                        if let dept = detail?.knownForDepartment, !dept.isEmpty {
                            Text(dept).font(.subheadline).foregroundStyle(.secondary)
                        }
                        if let bday = detail?.birthday, !bday.isEmpty {
                            Text("Nacimiento: \(bday)").font(.caption).foregroundStyle(.secondary)
                        }
                        if let place = detail?.placeOfBirth, !place.isEmpty {
                            Text(place).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    Spacer()
                }

                if let bio = detail?.biography, !bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(bio).font(.subheadline).foregroundStyle(.secondary).lineLimit(8)
                }

                if !credits.isEmpty {
                    Text("Contenido disponible").font(.title3.bold())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                        ForEach(credits) { credit in
                            let item = credit.asItem()
                            NavigationLink(destination: DetailView(kind: item.kind, id: item.id, title: item.displayTitle)) {
                                PosterCard(item: item)
                            }.buttonStyle(.plain)
                        }
                    }
                } else if !loading {
                    Text("No hay contenido disponible para este actor.").foregroundStyle(.secondary)
                }

                if loading { ProgressView("Cargando...").frame(maxWidth: .infinity).padding() }
            }
            .padding()
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        loading = true
        async let d = TMDBService.shared.person(id: personId, settings: store.settings)
        async let c = TMDBService.shared.personCredits(id: personId, settings: store.settings)
        detail = try? await d
        let creds = (try? await c)
        let all = (creds?.cast ?? []) + (creds?.crew ?? [])
        var seen = Set<String>()
        let filtered = all
            .filter { $0.mediaType == "movie" || $0.mediaType == "tv" }
            .sorted { ($0.popularity ?? 0) > ($1.popularity ?? 0) }
            .filter { item in
                let k = "\(item.kind):\(item.id)"
                if seen.contains(k) { return false }
                seen.insert(k)
                return true
            }
        credits = Array(filtered.prefix(60))
        loading = false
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
                                HStack {
                                    Text(s.addon)
                                    if !s.quality.isEmpty { Text(s.quality) }
                                    if s.spanish { Text("ESP") }
                                    if s.sizeGB > 0 { Text(String(format: "%.2f GB", s.sizeGB)) }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Fuentes")
            .toolbar { ToolbarItem(placement:.cancellationAction) { if resolving { ProgressView() } } }
            .task { await load() }
            .fullScreenCover(item: Binding(get: { playerURL.map { PlayerItem(url: $0, context: context) } }, set: { _ in playerURL = nil })) { item in
                PlayerView(url: item.url, context: item.context)
            }
        }
    }

    struct PlayerItem: Identifiable { let id = UUID(); let url: URL; let context: DetailView.SourceContext }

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
    var context: DetailView.SourceContext? = nil
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = VLCPlayerModel()
    @State private var showControls = true
    @State private var hideTask: DispatchWorkItem?
    @State private var didScrobbleStart = false
    @State private var didScrobbleStop = false
    @State private var lastScrobbleProgress: Double = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCPlayerSurface(player: model.player)
                .ignoresSafeArea()

            // Tap catcher: siempre activo para mostrar/ocultar controles
            Color.clear
                .contentShape(Rectangle())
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
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.black.opacity(0.5)).clipShape(Capsule())
                        Spacer()
                        Button { model.cycleAspectRatio(); bumpControls() } label: {
                            VStack(spacing: 2) {
                                Image(systemName: "rectangle.arrowtriangle.2.inward")
                                Text(model.aspectMode).font(.caption2)
                            }
                            .foregroundStyle(.white)
                            .padding(8)
                            .background(.black.opacity(0.5))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                    Spacer()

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
                            .foregroundStyle(.white.opacity(0.85))
                        }

                        HStack(spacing: 12) {
                            Menu {
                                Button("Desactivados") { model.selectSubtitle(-1); bumpControls() }
                                ForEach(model.subtitleTracks, id: \.id) { track in
                                    Button {
                                        model.selectSubtitle(track.id); bumpControls()
                                    } label: {
                                        if model.currentSubtitle == track.id {
                                            Label(track.name, systemImage: "checkmark")
                                        } else {
                                            Text(track.name)
                                        }
                                    }
                                }
                            } label: {
                                Label("Subt?tulos", systemImage: "captions.bubble").font(.caption.bold())
                            }

                            Menu {
                                ForEach(model.audioTracks, id: \.id) { track in
                                    Button {
                                        model.selectAudioTrack(track.id); bumpControls()
                                    } label: {
                                        if model.currentAudio == track.id {
                                            Label(track.name, systemImage: "checkmark")
                                        } else {
                                            Text(track.name)
                                        }
                                    }
                                }
                                if model.audioTracks.isEmpty {
                                    Text("Sin pistas")
                                }
                            } label: {
                                Label("Audio", systemImage: "waveform").font(.caption.bold())
                            }

                            Spacer()

                            Button("VLC") { openInVLC() }.font(.caption.bold())
                            Button("Infuse") { openInInfuse() }.font(.caption.bold())
                            Button("Copiar") {
                                UIPasteboard.general.string = url.absoluteString
                                appLog("Player: enlace copiado")
                            }.font(.caption.bold())
                        }
                        .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                    .background(
                        LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea(edges: .bottom)
                    )
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            model.start(url: url)
            scheduleAutoHide()
            Task { await scrobble("start", force: true) }
        }
        .onDisappear {
            Task { await scrobble("stop", force: true) }
            model.stop()
        }
        .onChange(of: model.isPlaying) { playing in
            Task { await scrobble(playing ? "start" : "pause") }
        }
        .onChange(of: model.position) { _ in
            Task { await maybeScrobbleProgress() }
        }
        .statusBarHidden(true)
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
        if showControls { scheduleAutoHide() }
    }

    private func bumpControls() {
        showControls = true
        scheduleAutoHide()
    }

    private func scheduleAutoHide() {
        hideTask?.cancel()
        let task = DispatchWorkItem {
            withAnimation(.easeInOut(duration: 0.2)) { showControls = false }
        }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: task)
    }

    private func scrobble(_ action: String, force: Bool = false) async {
        guard let context, store.isTraktLinked() else { return }
        let progress = currentProgress()
        if action == "start" {
            if didScrobbleStart && !force { return }
            didScrobbleStart = true
        }
        if action == "stop" {
            if didScrobbleStop && !force { return }
            didScrobbleStop = true
        }
        if action == "pause" && !didScrobbleStart { return }
        lastScrobbleProgress = progress
        await TraktService.shared.scrobble(action: action, context: context, progress: progress, settings: store.settings)
    }

    private func maybeScrobbleProgress() async {
        guard store.isTraktLinked(), model.isPlaying else { return }
        let progress = currentProgress()
        if abs(progress - lastScrobbleProgress) >= 10 {
            lastScrobbleProgress = progress
            await scrobble("start", force: true)
        }
    }

    private func currentProgress() -> Double {
        Double(max(0, min(1, model.position))) * 100.0
    }

    private func openInVLC() {
        let scheme = url.scheme?.lowercased() == "https" ? "vlc-x-callback" : "vlc"
        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = "x-callback-url"
        comps.path = "/stream"
        comps.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        if let vlcURL = comps.url {
            appLog("Player: abriendo en VLC app")
            UIApplication.shared.open(vlcURL)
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
    @Published var subtitleTracks: [(id: Int32, name: String)] = []
    @Published var audioTracks: [(id: Int32, name: String)] = []
    @Published var currentSubtitle: Int32 = -1
    @Published var currentAudio: Int32 = -1
    @Published var aspectMode: String = "Original"
    private let aspectModes = ["Original", "16:9", "4:3", "1:1", "16:10", "21:9", "Fill"]
    private var aspectIndex = 0
    private var timer: Timer?
    private var userScrubbing = false
    private var aspectCString: UnsafeMutablePointer<Int8>?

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
        appLog("VLC: stop")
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
        timeText = player.time.stringValue
        remainingText = player.remainingTime?.stringValue ?? "--:--"
        isPlaying = player.isPlaying
        refreshTracks()
    }

    func refreshTracks() {
        if let names = player.videoSubTitlesNames as? [String],
           let indexes = player.videoSubTitlesIndexes as? [NSNumber] {
            let pairs = zip(indexes, names).map { (id: $0.0.int32Value, name: $0.1) }
            if pairs.map({$0.id}) != subtitleTracks.map({$0.id}) { subtitleTracks = pairs }
        }
        if let names = player.audioTrackNames as? [String],
           let indexes = player.audioTrackIndexes as? [NSNumber] {
            let pairs = zip(indexes, names).map { (id: $0.0.int32Value, name: $0.1) }
            if pairs.map({$0.id}) != audioTracks.map({$0.id}) { audioTracks = pairs }
        }
        currentSubtitle = player.currentVideoSubTitleIndex
        currentAudio = player.currentAudioTrackIndex
    }

    func selectSubtitle(_ id: Int32) {
        player.currentVideoSubTitleIndex = id
        currentSubtitle = id
        appLog("VLC: subtitle track=\(id)")
    }

    func selectAudioTrack(_ id: Int32) {
        player.currentAudioTrackIndex = id
        currentAudio = id
        appLog("VLC: audio track=\(id)")
    }

    func cycleAspectRatio() {
        aspectIndex = (aspectIndex + 1) % aspectModes.count
        aspectMode = aspectModes[aspectIndex]
        applyAspectMode()
        appLog("VLC: aspect=\(aspectMode)")
    }

    private func applyAspectMode() {
        switch aspectMode {
        case "Original", "Fill":
            player.videoCropGeometry = nil
            player.videoAspectRatio = nil
        case "16:9": setAspect("16:9")
        case "4:3": setAspect("4:3")
        case "1:1": setAspect("1:1")
        case "16:10": setAspect("16:10")
        case "21:9": setAspect("21:9")
        default:
            player.videoCropGeometry = nil
            player.videoAspectRatio = nil
        }
    }

    private func setAspect(_ ratio: String) {
        if let old = aspectCString { free(old); aspectCString = nil }
        let p = strdup(ratio)
        aspectCString = p
        player.videoAspectRatio = p
    }

    deinit {
        if let old = aspectCString { free(old) }
    }

    // MARK: VLCMediaPlayerDelegate
    func mediaPlayerStateChanged(_ aNotification: Notification) {
        let s = player.state
        DispatchQueue.main.async {
            self.isPlaying = self.player.isPlaying
            switch s {
            case .opening: self.statusText = "Abriendo..."
            case .buffering: self.statusText = "Buffering..."
            case .playing: self.statusText = "Reproduciendo"
            case .paused: self.statusText = "Pausado"
            case .stopped: self.statusText = "Detenido"
            case .ended: self.statusText = "Finalizado"
            case .error: self.statusText = "Error de reproducci?n"
            case .esAdded: self.statusText = "Cargando pista..."
            @unknown default: self.statusText = "Estado: \(s.rawValue)"
            }
            appLog("VLC: state=\(self.statusText)")
        }
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { self.syncTime() }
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
                    Text("Automática (primera vinculada)").tag("auto")
                    Text("AllDebrid").tag("alldebrid")
                    Text("Real-Debrid").tag("realdebrid")
                    Text("TorBox").tag("torbox")
                    Text("Ninguna").tag("none")
                }
            }

            Section("Menús") {
                NavigationLink {
                    MenuEditorView(scope: .home)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Inicio")
                        Text("Ordena, oculta, añade o renombra filas y categorías")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                NavigationLink {
                    MenuEditorView(scope: .movies)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Películas")
                        Text("Ordena, oculta, añade o renombra filas y categorías")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                NavigationLink {
                    MenuEditorView(scope: .series)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Series")
                        Text("Ordena, oculta, añade o renombra filas y categorías")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Catálogo") {
                TextField("API key TMDB", text: $store.settings.tmdbKey)
                TextField("Idioma (es-ES)", text: $store.settings.language)
                TextField("Región (ES)", text: $store.settings.region)
            }
            Section("Fuentes") {
                Toggle("Torrentio", isOn: $store.settings.torrentio)
                TextField("Torrentio providers", text: $store.settings.torrentioProviders)
                Toggle("Peerflix", isOn: $store.settings.peerflix)
                TextField("Manifest extra", text: $store.settings.extraManifest)
                TextField("PeLis manifest URL (opcional)", text: $store.settings.pelisManifest)
                Toggle("Priorizar fuentes en español", isOn: $store.settings.onlySpanish)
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
                Text("Port iOS (SwiftUI) basado en la app Android de Ker0n3. Este producto usa la API de TMDB pero no está avalado ni certificado por TMDB.")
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






