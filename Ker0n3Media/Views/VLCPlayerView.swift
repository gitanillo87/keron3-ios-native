import SwiftUI
#if canImport(VLCKitSPM)
import VLCKitSPM
#elseif canImport(MobileVLCKit)
import MobileVLCKit
#endif

#if canImport(VLCKitSPM) || canImport(MobileVLCKit)
struct VLCPlayerView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = VLCPlayerModel()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCPlayerRepresentable(player: model.player)
                .ignoresSafeArea()

            VStack {
                HStack {
                    Button { model.stop(); dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white)
                    }
                    Spacer()
                    Text(model.title).foregroundStyle(.white).lineLimit(1).font(.caption)
                    Spacer()
                }
                .padding()

                Spacer()

                VStack(spacing: 10) {
                    if model.duration > 0 {
                        Slider(value: Binding(get: { model.position }, set: { model.seek(to: $0) }), in: 0...1)
                            .tint(.white)
                        HStack {
                            Text(model.timeText).font(.caption2).foregroundStyle(.white.opacity(0.8))
                            Spacer()
                            Text(model.remainingText).font(.caption2).foregroundStyle(.white.opacity(0.8))
                        }
                    }

                    HStack(spacing: 30) {
                        Button { model.seek(by: -10) } label: { Image(systemName: "gobackward.10").font(.title2) }
                        Button { model.togglePlay() } label: {
                            Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 52))
                        }
                        Button { model.seek(by: 10) } label: { Image(systemName: "goforward.10").font(.title2) }
                    }
                    .foregroundStyle(.white)
                }
                .padding()
                .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
            }
        }
        .onAppear { model.start(url: url) }
        .onDisappear { model.stop() }
    }
}

@MainActor
final class VLCPlayerModel: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let player = VLCMediaPlayer()
    @Published var isPlaying = false
    @Published var position: Float = 0
    @Published var timeText: String = "00:00"
    @Published var remainingText: String = "00:00"
    @Published var duration: Double = 0
    @Published var title: String = ""

    func start(url: URL) {
        player.delegate = self
        let media = VLCMedia(url: url)
        player.media = media
        title = url.lastPathComponent
        player.play()
    }

    func stop() {
        player.stop()
    }

    func togglePlay() {
        if player.isPlaying { player.pause() } else { player.play() }
    }

    func seek(by seconds: Double) {
        let cur = Double(player.time.intValue) / 1000.0
        let target = max(0, min(duration, cur + seconds))
        if duration > 0 { player.position = Float(target / duration) }
    }

    func seek(to pos: Float) {
        player.position = pos
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification!) {
        Task { @MainActor in
            let p = player
            isPlaying = p.isPlaying
            position = p.position
            let t = Double(p.time.intValue) / 1000.0
            let d = Double(p.media?.length.intValue ?? 0) / 1000.0
            duration = d > 0 ? d : 0
            timeText = fmt(t)
            remainingText = "-" + fmt(max(0, d - t))
        }
    }

    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification!) {
        Task { @MainActor in
            isPlaying = player.isPlaying
        }
    }

    private func fmt(_ s: Double) -> String {
        guard s.isFinite && s > 0 else { return "00:00" }
        let total = Int(s)
        let h = total / 3600
        let m = (total % 3600) / 60
        let sec = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        return String(format: "%02d:%02d", m, sec)
    }
}

struct VLCPlayerRepresentable: UIViewRepresentable {
    let player: VLCMediaPlayer

    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.backgroundColor = .black
        player.drawable = v
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        if player.drawable as? UIView !== uiView { player.drawable = uiView }
    }
}
#endif
